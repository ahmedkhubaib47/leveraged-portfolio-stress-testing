# Deterministic tests for the stress-testing framework -----------------------
#
# Run from the repository root:
#   Rscript tests/test_stress_framework.R
#
# Plain assertions (no testthat dependency) so the suite runs anywhere R
# runs.  Exits non-zero on the first failure.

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

n_passed <- 0
check <- function(condition, label) {
  if (!isTRUE(condition)) stop("FAILED: ", label, call. = FALSE)
  n_passed <<- n_passed + 1
  cat("ok -", label, "\n")
}

# 1. OU stationary variance recovery -----------------------------------------
# A long jump-free path should have sample variance close to the theoretical
# stationary variance sigma^2.
params <- default_spread_params()
params$jump_probability <- 0
long_path <- simulate_spread_paths(n_paths = 1, horizon = 200000,
                                   params = params, seed = 42)$spread[1, ]
sample_var <- var(long_path)
theory_var <- ou_stationary_variance(params)
check(abs(sample_var / theory_var - 1) < 0.10,
      sprintf("OU stationary variance recovered (sample %.1f vs theory %.1f)",
              sample_var, theory_var))
check(abs(mean(long_path) - params$long_run_mean_bp) < 3,
      "OU long-run mean recovered")

# 2. Zero leverage / no shock: equity preservation ----------------------------
flat_spread <- matrix(100, nrow = 5, ncol = 61)
no_jumps <- matrix(FALSE, nrow = 5, ncol = 60)
sim_cash <- simulate_portfolio(flat_spread, no_jumps, target_leverage = 0)
check(all(sim_cash$terminal_equity == 100) && !any(sim_cash$ruined),
      "zero leverage preserves equity exactly")

zero_carry <- default_portfolio_params()
zero_carry$funding_rate_annual <- 0
zero_carry$net_carry_annual <- 0
sim_flat <- simulate_portfolio(flat_spread, no_jumps, target_leverage = 25,
                               params = zero_carry)
check(all(abs(sim_flat$terminal_equity - 100) < 1e-9),
      "constant spread with zero carry/funding preserves equity at 25x")

# 3. Deterministic shock arithmetic -------------------------------------------
# One path, spread jumps 100bp on day 1 and stays there.  Asset loss is
# duration * 1% = 3.5%; at 10x leverage equity should fall by ~35%
# (plus one day of carry/funding, no margin breach at 10x).
shock_spread <- matrix(c(100, rep(200, 60)), nrow = 1)
sim_shock <- simulate_portfolio(shock_spread, no_jumps[1, , drop = FALSE],
                                target_leverage = 10)
expected <- 100 * (1 - 10 * 3.5 * 0.01)  # ignoring small carry/funding drift
check(abs(sim_shock$terminal_equity - expected) < 3,
      sprintf("100bp shock at 10x costs ~35%% of equity (got %.1f)",
              sim_shock$terminal_equity))
check(!sim_shock$ruined, "100bp shock at 10x is survivable")

# Same shock at 30x wipes out equity: 30 * 3.5% = 105% > 100%.
sim_shock30 <- simulate_portfolio(shock_spread, no_jumps[1, , drop = FALSE],
                                  target_leverage = 30)
check(sim_shock30$ruined && sim_shock30$terminal_equity == 0,
      "100bp shock at 30x causes ruin")

# 4. Liquidity haircut mechanics ----------------------------------------------
p <- default_portfolio_params()
check(liquidity_haircut(0, p) == p$base_haircut,
      "haircut at zero sale size equals base haircut")
check(liquidity_haircut(2500, p) > liquidity_haircut(250, p),
      "haircut increases with sale size relative to market depth")
check(liquidity_haircut(2500, p, stress_multiplier = 6) >
        liquidity_haircut(2500, p, stress_multiplier = 1),
      "haircut worsens in stress regime")
check(liquidity_haircut(1e9, p, stress_multiplier = 6) == p$max_haircut,
      "haircut is capped")

# 5. Margin-call forced deleveraging ------------------------------------------
# A 60bp widening at 25x cuts equity by ~52% and breaches the 3% equity
# ratio, so forced sales and haircut losses must be recorded.
margin_spread <- matrix(c(100, rep(160, 60)), nrow = 1)
jump_day <- matrix(FALSE, nrow = 1, ncol = 60)
jump_day[1, 1] <- TRUE
sim_margin <- simulate_portfolio(margin_spread, jump_day,
                                 target_leverage = 25)
check(sim_margin$forced_sales >= 1,
      "margin breach triggers forced deleveraging")
check(sim_margin$haircut_losses > 0,
      "forced sales incur liquidity haircut losses")
check(!sim_margin$ruined && sim_margin$terminal_equity > 0,
      "fund survives 60bp shock at 25x after deleveraging")

# 6. Ruin probability monotonic in leverage (common random numbers) ----------
paths <- simulate_spread_paths(n_paths = 4000, horizon = 60,
                               params = default_spread_params(),
                               seed = 7, shock_bp = 75, shock_day = 10)
leverages <- c(5, 10, 15, 20, 25, 30)
ruin_probs <- vapply(leverages, function(lev) {
  mean(simulate_portfolio(paths$spread, paths$jump_regime, lev)$ruined)
}, numeric(1))
check(all(diff(ruin_probs) >= -0.005),
      sprintf("ruin probability non-decreasing in leverage (%s)",
              paste(sprintf("%.3f", ruin_probs), collapse = " -> ")))
check(ruin_probs[length(ruin_probs)] > ruin_probs[1],
      "30x leverage is strictly riskier than 5x under a 75bp shock")

# 7. Risk measures sanity -------------------------------------------------------
sim <- simulate_portfolio(paths$spread, paths$jump_regime, 25)
measures <- equity_risk_measures(sim)
check(measures$var_99 >= measures$var_95 &&
        measures$es_99 >= measures$var_99 &&
        measures$es_95 >= measures$var_95,
      "VaR/ES ordering holds (ES >= VaR, 99% >= 95%)")
check(measures$ruin_probability >= 0 && measures$ruin_probability <= 1,
      "ruin probability is a probability")

# 8. Reproducibility --------------------------------------------------------------
a <- simulate_spread_paths(100, 60, seed = 123)$spread
b <- simulate_spread_paths(100, 60, seed = 123)$spread
check(identical(a, b), "same seed reproduces identical spread paths")


# 9. OU estimation recovers known parameters ----------------------------------
# Simulate a long OU path with known parameters via the exact AR(1)
# discretization and check the estimator recovers them.
set.seed(20261215)
true_kappa <- 0.02; true_theta <- 400; true_stat_sd <- 60
true_phi <- exp(-true_kappa)
true_innov_sd <- true_stat_sd * sqrt(1 - true_phi^2)
n_sim <- 40000
innovations <- rnorm(n_sim, sd = true_innov_sd)
simulated_spread <- true_theta +
  as.numeric(stats::filter(innovations, true_phi, method = "recursive",
                           init = 0))
ou_hat <- estimate_ou_ar1(simulated_spread)
check(abs(ou_hat$kappa / true_kappa - 1) < 0.35,
      sprintf("OU kappa recovered (hat %.4f vs true %.4f)",
              ou_hat$kappa, true_kappa))
check(abs(ou_hat$theta_bp - true_theta) < 45,
      sprintf("OU theta recovered (hat %.0f vs true %.0f bp)",
              ou_hat$theta_bp, true_theta))
check(abs(ou_hat$stationary_sd_bp / true_stat_sd - 1) < 0.25,
      sprintf("OU stationary SD recovered (hat %.0f vs true %.0f bp)",
              ou_hat$stationary_sd_bp, true_stat_sd))
check(is.finite(ou_hat$kappa_se) && ou_hat$kappa_se > 0 &&
        is.finite(ou_hat$theta_se_bp) && ou_hat$theta_se_bp > 0,
      "OU standard errors are finite and positive")

# 10. Jump detection on planted jumps ------------------------------------------
planted <- c(rep(0, 100), 40, -50, 26, 25, 80)
flags <- detect_jumps(planted, threshold_bp = 25)
check(identical(which(flags), c(101L, 103L, 105L)),
      "jump detection flags exactly the planted widenings above 25bp")
planted_stats <- jump_statistics(planted, threshold_bp = 25)
check(planted_stats$n_jumps == 3 &&
        abs(planted_stats$jump_mean_bp - mean(c(40, 26, 80))) < 1e-9,
      "jump statistics match planted jump sizes")

# Jump-adjusted calibration on a simulated OU-plus-jump series should find
# jumps at roughly the planted frequency and size.
jump_params <- default_spread_params()
jump_params$initial_spread_bp <- 400
jump_params$long_run_mean_bp <- 400
jump_params$kappa <- 0.01
jump_params$stationary_sd_bp <- 60
jump_params$jump_probability <- 0.01
jump_params$jump_mean_bp <- 40
jump_params$jump_sd_bp <- 15
jump_series <- simulate_spread_paths(1, 20000, jump_params,
                                     seed = 99)$spread[1, ]
calibration_sim <- calibrate_jump_adjusted(jump_series, threshold_bp = 25)
check(calibration_sim$jumps$jump_probability > 0.003 &&
        calibration_sim$jumps$jump_probability < 0.03,
      sprintf("calibrated jump frequency near planted 1%% (got %.3f)",
              calibration_sim$jumps$jump_probability))
check(calibration_sim$jumps$jump_mean_bp > 25 &&
        calibration_sim$jumps$jump_mean_bp < 65,
      sprintf("calibrated jump size near planted 40bp (got %.0f)",
              calibration_sim$jumps$jump_mean_bp))

# 11. Spread-series loading and overlap validation ------------------------------
tmp_fred <- tempfile(fileext = ".csv")
writeLines(c("observation_date,BAMLH0A0HYM2", "2024-01-02,3.54",
             "2024-01-03,", "2024-01-04,3.69"), tmp_fred)
loaded_fred <- load_spread_series(tmp_fred)
check(nrow(loaded_fred) == 2 && loaded_fred$spread_bp[1] == 354,
      "official FRED layout loads, missing values dropped, percent to bp")
tmp_mirror <- tempfile(fileext = ".csv")
writeLines(c("date,value", "2024-01-02,3.54", "2024-01-04,3.69"), tmp_mirror)
loaded_mirror <- load_spread_series(tmp_mirror)
overlap_check <- validate_series_overlap(loaded_fred, loaded_mirror)
check(overlap_check$n_overlap == 2 && overlap_check$n_exact == 2 &&
        overlap_check$max_abs_diff_bp == 0,
      "overlap validation finds exact agreement on identical vintages")

# 12. Episode extraction and replay mechanics -----------------------------------
synthetic_series <- data.frame(
  date = seq(as.Date("2008-08-01"), as.Date("2009-05-01"), by = "day"),
  spread_bp = 500)
synthetic_series$spread_bp <- 500 +
  as.numeric(synthetic_series$date - as.Date("2008-08-01"))
gfc <- episode_definitions()$gfc_2008
extracted <- extract_episode(synthetic_series, gfc)
check(min(extracted$date) == gfc$start && max(extracted$date) == gfc$end &&
        nrow(extracted) == as.numeric(gfc$end - gfc$start) + 1,
      "episode extraction returns the exact requested date range")
empty_episode_error <- tryCatch({
  extract_episode(synthetic_series, episode_definitions()$covid_2020)
  FALSE
}, error = function(e) TRUE)
check(empty_episode_error,
      "episode extraction errors when the series does not cover the window")

# Zero leverage through a widening replay preserves equity exactly (cash,
# no spread exposure, absent any carry on cash in this model).
widening_episode <- data.frame(
  date = seq(as.Date("2020-02-01"), by = "day", length.out = 42),
  spread_bp = seq(400, 1100, length.out = 42))
replay_cash <- replay_episode(widening_episode, leverages = 0)
check(replay_cash$summary$terminal_equity == 100 &&
        !replay_cash$summary$ruined,
      "zero-leverage replay preserves equity through a widening episode")
replay_levered <- replay_episode(widening_episode, leverages = c(5, 25))
check(replay_levered$summary$terminal_equity[2] <
        replay_levered$summary$terminal_equity[1],
      "higher leverage loses more equity in the same widening replay")
check(abs(max_drawdown(c(100, 120, 60, 90)) - 0.5) < 1e-12,
      "max drawdown matches hand calculation")

# 13. Calibrated parameter conversion and file round-trip -----------------------
fake_calibration <- list(
  ou = list(kappa = 0.007, theta_bp = 410, stationary_sd_bp = 67),
  jumps = list(jump_probability = 0.017, jump_mean_bp = 42, jump_sd_bp = 21))
converted <- calibrated_spread_params(fake_calibration)
check(converted$initial_spread_bp == 410 &&
        converted$long_run_mean_bp == 410 && converted$kappa == 0.007 &&
        converted$jump_probability == 0.017,
      "calibration converts to simulator parameters starting at theta")
tmp_params <- tempfile(fileext = ".json")
save_calibrated_params(converted, tmp_params,
                       metadata = list(sample = "synthetic test"))
round_tripped <- load_calibrated_params(tmp_params)
check(identical(names(round_tripped), names(default_spread_params())) &&
        max(abs(unlist(round_tripped) - unlist(converted))) < 1e-8,
      "calibrated parameter file round-trips exactly")

# 14. Real-data checks (only when data/raw/ has been downloaded) ----------------
archive_file <- file.path(repo_root, "data", "raw",
                          "hy_oas_archive_mirror.csv")
fred_file <- file.path(repo_root, "data", "raw",
                       "BAMLH0A0HYM2_fred_current.csv")
if (file.exists(archive_file) && file.exists(fred_file)) {
  archive <- load_spread_series(archive_file)
  fred_current <- load_spread_series(fred_file)
  real_overlap <- validate_series_overlap(archive, fred_current)
  check(real_overlap$max_abs_diff_bp < 1e-9 && real_overlap$n_overlap > 500,
        sprintf("archived history matches official FRED on %d overlapping dates",
                real_overlap$n_overlap))
  for (episode_name in names(episode_definitions())) {
    episode <- episode_definitions()[[episode_name]]
    episode_data <- extract_episode(archive, episode)
    check(min(episode_data$date) >= episode$start &&
            max(episode_data$date) <= episode$end &&
            nrow(episode_data) >= 40,
          sprintf("%s episode extracted (%d obs, %s to %s)", episode_name,
                  nrow(episode_data), min(episode_data$date),
                  max(episode_data$date)))
  }
} else {
  cat("skip - real-data checks (run scripts/download_data.R first)\n")
}

cat(sprintf("\nAll %d tests passed.\n", n_passed))
