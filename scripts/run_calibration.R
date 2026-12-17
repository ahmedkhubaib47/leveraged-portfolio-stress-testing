# Calibration, historical replays and calibrated-vs-stylized comparison -------
#
# Usage (from the repository root):
#   Rscript scripts/download_data.R     # once; writes data/raw/
#   Rscript scripts/run_calibration.R
#
# What this does:
#   1. Loads the ICE BofA US High Yield OAS (FRED BAMLH0A0HYM2) long history
#      and validates it against the current official FRED download.
#   2. Estimates OU parameters (AR(1) mapping of the exact discretization,
#      delta-method SEs) on the full sample, the post-2010 subsample and
#      the official trailing-three-year window.
#   3. Estimates widening-jump frequency/size from residuals above 25bp and
#      builds jump-adjusted simulation parameters by iterated re-estimation
#      excluding jump days (see R/calibration.R for why, and its bias).
#   4. Replays the 2008, 2020 and 2022 widening episodes through the
#      leveraged balance sheet at 5x-30x.
#   5. Reruns headline Monte Carlo scenarios under stylized vs calibrated
#      spread dynamics (common seeds) and tabulates ruin by leverage.
#
# Portfolio/financing parameters stay stylized throughout; only the spread
# dynamics are calibrated.  Tables and figures go to results/.

suppressPackageStartupMessages(library(jsonlite))

args <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", args, value = TRUE)
repo_root <- if (length(file_arg) > 0) {
  dirname(dirname(normalizePath(sub("^--file=", "", file_arg[1]))))
} else {
  getwd()
}
for (f in c("spread_process.R", "portfolio.R", "risk_measures.R",
            "stress_scenarios.R", "calibration.R", "historical_replay.R")) {
  source(file.path(repo_root, "R", f))
}

results_dir <- file.path(repo_root, "results")
raw_dir <- file.path(repo_root, "data", "raw")
dir.create(results_dir, showWarnings = FALSE, recursive = TRUE)

archive_path <- file.path(raw_dir, "hy_oas_archive_mirror.csv")
fred_path <- file.path(raw_dir, "BAMLH0A0HYM2_fred_current.csv")
if (!file.exists(archive_path) || !file.exists(fred_path)) {
  stop("raw data not found in data/raw/; run scripts/download_data.R first")
}

# --- 1. Load and validate -----------------------------------------------------
archive <- load_spread_series(archive_path)
fred_current <- load_spread_series(fred_path)
overlap <- validate_series_overlap(archive, fred_current)
cat(sprintf(
  "Archive: %d obs, %s to %s | Official FRED window: %d obs, %s to %s\n",
  nrow(archive), min(archive$date), max(archive$date),
  nrow(fred_current), min(fred_current$date), max(fred_current$date)))
cat(sprintf("Overlap validation: %d dates, %d exact matches, max diff %.4f bp\n",
            overlap$n_overlap, overlap$n_exact, overlap$max_abs_diff_bp))

jump_threshold_bp <- 25
samples <- list(
  full_archive = archive,
  post_2010 = archive[archive$date >= as.Date("2010-01-01"), ],
  official_fred_window = fred_current
)

# --- 2/3. OU estimation and jump calibration ----------------------------------
estimate_rows <- list()
jump_rows <- list()
calibrations <- list()

for (sample_name in names(samples)) {
  series <- samples[[sample_name]]
  raw_ou <- estimate_ou_ar1(series$spread_bp)
  calibration <- calibrate_jump_adjusted(series$spread_bp,
                                         threshold_bp = jump_threshold_bp)
  calibrations[[sample_name]] <- calibration

  estimate_rows[[length(estimate_rows) + 1]] <- cbind(
    data.frame(method = "ou_raw_all_days", stringsAsFactors = FALSE),
    ou_summary_row(raw_ou, sample_name, min(series$date), max(series$date)))
  estimate_rows[[length(estimate_rows) + 1]] <- cbind(
    data.frame(method = "ou_jump_adjusted", stringsAsFactors = FALSE),
    ou_summary_row(calibration$ou, sample_name,
                   min(series$date), max(series$date)))

  for (method in c("raw_residuals", "jump_adjusted_residuals")) {
    residuals_bp <- if (method == "raw_residuals") {
      raw_ou$residuals_bp
    } else {
      calibration$ou$residuals_bp
    }
    js <- jump_statistics(residuals_bp, jump_threshold_bp)
    jump_rows[[length(jump_rows) + 1]] <- data.frame(
      sample = sample_name, method = method,
      threshold_bp = js$threshold_bp,
      n_transitions = js$n_transitions, n_jumps = js$n_jumps,
      jump_probability = js$jump_probability,
      jump_mean_bp = js$jump_mean_bp, jump_sd_bp = js$jump_sd_bp,
      jump_median_bp = js$jump_median_bp, jump_q90_bp = js$jump_q90_bp,
      jump_max_bp = js$jump_max_bp, mean_excess_bp = js$mean_excess_bp,
      stringsAsFactors = FALSE)
  }
}

# Threshold sensitivity on the full sample (raw residuals).
full_raw_ou <- estimate_ou_ar1(archive$spread_bp)
threshold_rows <- do.call(rbind, lapply(c(15, 20, 25, 30, 40, 50), function(th) {
  js <- jump_statistics(full_raw_ou$residuals_bp, th)
  data.frame(sample = "full_archive", method = "raw_residuals",
             threshold_bp = th, n_transitions = js$n_transitions,
             n_jumps = js$n_jumps, jump_probability = js$jump_probability,
             jump_mean_bp = js$jump_mean_bp, jump_sd_bp = js$jump_sd_bp,
             jump_median_bp = js$jump_median_bp, jump_q90_bp = js$jump_q90_bp,
             jump_max_bp = js$jump_max_bp, mean_excess_bp = js$mean_excess_bp,
             stringsAsFactors = FALSE)
}))

estimates <- do.call(rbind, estimate_rows)
jumps_table <- rbind(do.call(rbind, jump_rows), threshold_rows)
write.csv(estimates, file.path(results_dir, "calibration_estimates.csv"),
          row.names = FALSE)
write.csv(jumps_table, file.path(results_dir, "jump_statistics.csv"),
          row.names = FALSE)

calibrated_full <- calibrated_spread_params(calibrations$full_archive)
calibrated_post2010 <- calibrated_spread_params(calibrations$post_2010)
save_calibrated_params(
  calibrated_full,
  file.path(results_dir, "calibrated_params.json"),
  metadata = list(
    description = paste("Jump-adjusted OU+jump calibration to ICE BofA US",
                        "High Yield OAS (FRED BAMLH0A0HYM2), full archived",
                        "history; see README for provenance and method"),
    jump_threshold_bp = jump_threshold_bp,
    sample_start = as.character(min(archive$date)),
    sample_end = as.character(max(archive$date)),
    n_observations = nrow(archive),
    post_2010_spread_params = calibrated_post2010,
    stylized_spread_params = default_spread_params()
  ))

print(estimates[, c("method", "sample", "kappa", "kappa_se", "half_life_days",
                    "theta_bp", "theta_se_bp", "stationary_sd_bp",
                    "innovation_sd_bp")], row.names = FALSE)
print(jumps_table[jumps_table$threshold_bp == jump_threshold_bp, ],
      row.names = FALSE)

# --- 4. Historical episode replays ---------------------------------------------
leverages <- c(5, 10, 15, 20, 25, 30)
episodes <- episode_definitions()
episode_rows <- list()
episode_paths <- list()
episode_series <- list()

for (episode_name in names(episodes)) {
  series <- extract_episode(archive, episodes[[episode_name]])
  episode_series[[episode_name]] <- series
  replay <- replay_episode(series, leverages = leverages)
  episode_paths[[episode_name]] <- replay$equity_paths
  episode_rows[[length(episode_rows) + 1]] <- cbind(
    data.frame(episode = episode_name, label = episodes[[episode_name]]$label,
               stringsAsFactors = FALSE),
    episode_spread_summary(series),
    replay$summary)
}
episode_table <- do.call(rbind, episode_rows)
write.csv(episode_table, file.path(results_dir, "episode_replay_summary.csv"),
          row.names = FALSE)
print(episode_table[, c("episode", "leverage", "terminal_equity", "min_equity",
                        "max_drawdown", "ruined", "ruin_date",
                        "forced_sales", "haircut_losses",
                        "terminal_equity_spread_carry")], row.names = FALSE)

# --- 5. Calibrated vs stylized Monte Carlo --------------------------------------
# Same horizon, path count and portfolio mechanics as the stylized grid;
# only the spread dynamics differ.  The same seed is used for every
# parameter set within a shock size (common random numbers).
set.seed(20261215)
n_paths <- 10000
horizon <- 60
parameter_sets <- list(
  stylized = default_spread_params(),
  calibrated_full = calibrated_full,
  calibrated_post_2010 = calibrated_post2010
)
shock_scenarios <- list(
  base = 0,
  moderate_widening = 50,
  severe_widening = 100
)

comparison_rows <- list()
for (scenario_name in names(shock_scenarios)) {
  shock_bp <- shock_scenarios[[scenario_name]]
  for (set_name in names(parameter_sets)) {
    paths <- simulate_spread_paths(
      n_paths, horizon, parameter_sets[[set_name]],
      seed = 20261215 + shock_bp, shock_bp = shock_bp, shock_day = 10)
    for (leverage in leverages) {
      sim <- simulate_portfolio(paths$spread, paths$jump_regime, leverage)
      comparison_rows[[length(comparison_rows) + 1]] <- cbind(
        data.frame(parameter_set = set_name, scenario = scenario_name,
                   shock_bp = shock_bp, stringsAsFactors = FALSE),
        summarise_simulation(sim, scenario_name, leverage)[, -1])
    }
  }
}
comparison <- do.call(rbind, comparison_rows)
write.csv(comparison, file.path(results_dir, "calibrated_vs_stylized.csv"),
          row.names = FALSE)
print(comparison[, c("parameter_set", "scenario", "leverage",
                     "ruin_probability", "distress_probability",
                     "median_terminal_equity")], row.names = FALSE)

# --- Machine-readable summary and session info ----------------------------------
write_json(
  list(
    series_id = "BAMLH0A0HYM2",
    archive_n_observations = nrow(archive),
    archive_start = as.character(min(archive$date)),
    archive_end = as.character(max(archive$date)),
    official_fred_n_observations = nrow(fred_current),
    official_fred_start = as.character(min(fred_current$date)),
    official_fred_end = as.character(max(fred_current$date)),
    overlap_validation = list(
      n_overlap = overlap$n_overlap, n_exact = overlap$n_exact,
      max_abs_diff_bp = overlap$max_abs_diff_bp),
    jump_threshold_bp = jump_threshold_bp,
    estimates = estimates,
    calibrated_full_params = calibrated_full,
    calibrated_post_2010_params = calibrated_post2010,
    stylized_params = default_spread_params(),
    episode_replays = episode_table,
    monte_carlo = list(n_paths = n_paths, horizon_days = horizon,
                       seed_base = 20261215)
  ),
  file.path(results_dir, "calibration_summary.json"),
  pretty = TRUE, auto_unbox = TRUE, digits = 6)
writeLines(capture.output(sessionInfo()),
           file.path(results_dir, "session_info_calibration.txt"))

# --- Figures ---------------------------------------------------------------------
save_figure <- function(name, plot_fn, width = 1000, height = 620) {
  png(file.path(results_dir, paste0(name, ".png")),
      width = width, height = height, res = 130)
  plot_fn()
  dev.off()
  svg(file.path(results_dir, paste0(name, ".svg")),
      width = width / 130, height = height / 130)
  plot_fn()
  dev.off()
}

save_figure("hy_oas_history", function() {
  # Weekly sampling keeps the SVG small; daily peaks are annotated from the
  # full series.
  weekly <- archive[seq(1, nrow(archive), by = 5), ]
  plot(weekly$date, weekly$spread_bp, type = "l", col = "steelblue",
       ylim = c(0, 2450),
       xlab = "Date", ylab = "ICE BofA US HY OAS (bp)",
       main = "High-yield option-adjusted spread, 1996-2026")
  for (episode in episodes) {
    rect(episode$start, par("usr")[3], episode$end, par("usr")[4],
         col = rgb(0.85, 0.2, 0.2, 0.12), border = NA)
  }
  peak <- archive[which.max(archive$spread_bp), ]
  points(peak$date, peak$spread_bp, pch = 16, col = "darkred")
  text(peak$date, peak$spread_bp,
       sprintf(" peak %.0f bp\n %s", peak$spread_bp, peak$date),
       pos = 4, cex = 0.85)
  legend("topleft", bty = "n", fill = rgb(0.85, 0.2, 0.2, 0.25),
         legend = "Replay episodes (2008, 2020, 2022)")
})

save_figure("jump_residuals", function() {
  residuals_bp <- pmax(pmin(full_raw_ou$residuals_bp, 160), -160)
  hist(residuals_bp, breaks = seq(-160, 160, by = 5), freq = FALSE,
       col = rgb(0.2, 0.4, 0.8, 0.5), border = NA,
       xlab = "One-step OU residual (bp, clipped at +/-160)",
       ylab = "Density",
       main = "Spread innovations are fat-tailed; jumps are the right tail")
  abline(v = jump_threshold_bp, col = "darkred", lwd = 2, lty = 2)
  legend("topright", bty = "n", lty = 2, lwd = 2, col = "darkred",
         legend = sprintf("Jump threshold (+%d bp)", jump_threshold_bp))
})

save_figure("episode_replays", function() {
  old_par <- par(mfrow = c(3, 2), mar = c(4, 4.2, 2.6, 1))
  on.exit(par(old_par))
  colours <- c("5" = "steelblue", "10" = "darkgreen", "15" = "darkorange",
               "20" = "darkred", "25" = "purple", "30" = "black")
  for (episode_name in names(episodes)) {
    series <- episode_series[[episode_name]]
    plot(series$date, series$spread_bp, type = "l", col = "steelblue",
         lwd = 1.6, xlab = "Date", ylab = "HY OAS (bp)",
         main = paste0(episodes[[episode_name]]$label, ": spread"))
    paths <- episode_paths[[episode_name]]
    plot(series$date, paths[["5"]], type = "n", ylim = c(0, 130),
         xlab = "Date", ylab = "Equity (initial = 100)",
         main = paste0(episodes[[episode_name]]$label, ": equity by leverage"))
    for (leverage in leverages) {
      lines(series$date, paths[[as.character(leverage)]],
            col = colours[[as.character(leverage)]], lwd = 1.6)
    }
    abline(h = c(50, 100), col = "gray70", lty = 3)
    legend("topright", bty = "n", lwd = 1.6, cex = 0.8,
           col = colours, legend = paste0(leverages, "x"))
  }
}, width = 1050, height = 950)

save_figure("calibrated_ruin_comparison", function() {
  old_par <- par(mfrow = c(1, 2), mar = c(4.5, 4.5, 3, 1))
  on.exit(par(old_par))
  colours <- c(stylized = "steelblue", calibrated_full = "darkred",
               calibrated_post_2010 = "darkorange")
  labels <- c(stylized = "Stylized", calibrated_full = "Calibrated (full)",
              calibrated_post_2010 = "Calibrated (post-2010)")
  for (scenario_name in c("base", "severe_widening")) {
    plot(NA, xlim = range(leverages), ylim = c(0, 1),
         xlab = "Target leverage (assets / equity)",
         ylab = "Ruin probability over 60 days",
         main = if (scenario_name == "base") {
           "Base (no imposed shock)"
         } else {
           "Severe widening (+100 bp, day 10)"
         })
    for (set_name in names(parameter_sets)) {
      rows <- comparison[comparison$parameter_set == set_name &
                           comparison$scenario == scenario_name, ]
      lines(rows$leverage, rows$ruin_probability, type = "b", pch = 16,
            lwd = 2, col = colours[[set_name]])
    }
    legend("topleft", bty = "n", lwd = 2, pch = 16,
           col = colours[names(parameter_sets)],
           legend = labels[names(parameter_sets)])
  }
}, width = 1050, height = 560)

cat("\nCalibration results written to", results_dir, "\n")
