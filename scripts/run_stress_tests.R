# Run the leveraged-portfolio stress tests -----------------------------------
#
# Usage (from the repository root):
#   Rscript scripts/run_stress_tests.R
#
# Writes scenario summaries, sensitivity tables, figures (PNG and SVG) and
# session information to results/.  All parameters are stylized assumptions
# documented in the README; results describe the model, not LTCM itself.

suppressPackageStartupMessages(library(jsonlite))

# Resolve the repository root whether run via Rscript or source().
args <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", args, value = TRUE)
repo_root <- if (length(file_arg) > 0) {
  dirname(dirname(normalizePath(sub("^--file=", "", file_arg[1]))))
} else {
  getwd()
}

for (f in c("spread_process.R", "portfolio.R", "risk_measures.R",
            "stress_scenarios.R")) {
  source(file.path(repo_root, "R", f))
}

results_dir <- file.path(repo_root, "results")
dir.create(results_dir, showWarnings = FALSE, recursive = TRUE)

set.seed(20261214)
n_paths <- 10000
horizon <- 60
leverages <- c(5, 10, 15, 20, 25, 30)

# --- Scenario grid -----------------------------------------------------------
grid <- run_scenario_grid(n_paths = n_paths, horizon = horizon,
                          leverages = leverages, seed = 20261214)
summary_table <- grid$summary
write.csv(summary_table,
          file.path(results_dir, "scenario_summary.csv"),
          row.names = FALSE)

# --- Sensitivity grid ---------------------------------------------------------
sensitivity <- run_sensitivity_grid(n_paths = n_paths, horizon = horizon,
                                    leverages = leverages, seed = 20261214)
write.csv(round(sensitivity$ruin_probability, 4),
          file.path(results_dir, "sensitivity_ruin_probability.csv"))
write.csv(round(sensitivity$median_terminal_equity, 2),
          file.path(results_dir, "sensitivity_median_equity.csv"))

# --- Machine-readable summary --------------------------------------------------
headline <- summary_table[summary_table$leverage %in% c(10, 25), ]
summary_json <- list(
  model = "LTCM-style leveraged convergence-trading stress test (stylized)",
  seed = 20261214,
  n_paths = n_paths,
  horizon_days = horizon,
  initial_equity = default_portfolio_params()$initial_equity,
  spread_params = default_spread_params(),
  portfolio_params = default_portfolio_params(),
  headline_results = headline,
  sensitivity_ruin_probability = sensitivity$ruin_probability
)
write_json(summary_json, file.path(results_dir, "summary.json"),
           pretty = TRUE, auto_unbox = TRUE, digits = 6)

writeLines(capture.output(sessionInfo()),
           file.path(results_dir, "session_info.txt"))

# --- Figures -------------------------------------------------------------------
save_figure <- function(name, plot_fn, width = 900, height = 600) {
  png(file.path(results_dir, paste0(name, ".png")),
      width = width, height = height, res = 130)
  plot_fn()
  dev.off()
  svg(file.path(results_dir, paste0(name, ".svg")),
      width = width / 130, height = height / 130)
  plot_fn()
  dev.off()
}

days <- 0:horizon
fan_quantiles <- function(paths) {
  apply(paths, 2, quantile, probs = c(0.05, 0.25, 0.5, 0.75, 0.95),
        names = FALSE)
}

save_figure("equity_depletion_paths", function() {
  base25 <- fan_quantiles(grid$equity_paths$base_25)
  base10_median <- apply(grid$equity_paths$base_10, 2, median)
  severe25_median <- apply(grid$equity_paths$severe_widening_25, 2, median)
  plot(days, base25[3, ], type = "n", ylim = c(0, 220),
       xlab = "Trading day", ylab = "Equity (stylized $m, initial = 100)",
       main = "Equity depletion under leverage (10,000 paths)")
  polygon(c(days, rev(days)), c(base25[1, ], rev(base25[5, ])),
          col = rgb(0.75, 0.2, 0.2, 0.15), border = NA)
  polygon(c(days, rev(days)), c(base25[2, ], rev(base25[4, ])),
          col = rgb(0.75, 0.2, 0.2, 0.30), border = NA)
  lines(days, base25[3, ], col = "darkred", lwd = 2)
  lines(days, base10_median, col = "steelblue", lwd = 2)
  lines(days, severe25_median, col = "black", lwd = 2, lty = 2)
  abline(h = 100, col = "gray60", lty = 3)
  legend("topright", bty = "n", lwd = 2,
         col = c("darkred", "steelblue", "black"),
         lty = c(1, 1, 2),
         legend = c("25x leverage, base (median, 5-95% band)",
                    "10x leverage, base (median)",
                    "25x leverage, severe widening (median)"))
})

save_figure("ruin_probability_by_leverage", function() {
  scenarios <- scenario_definitions()
  colours <- c(base = "steelblue", moderate_widening = "darkorange",
               severe_widening = "darkred", extreme_widening = "purple",
               liquidity_freeze = "black")
  plot(NA, xlim = range(leverages), ylim = c(0, 1),
       xlab = "Target leverage (assets / equity)",
       ylab = "Ruin probability over 60 days",
       main = "Ruin probability rises steeply with leverage")
  for (name in names(scenarios)) {
    rows <- summary_table[summary_table$scenario == name, ]
    lines(rows$leverage, rows$ruin_probability,
          col = colours[[name]], lwd = 2, type = "b", pch = 16)
  }
  legend("topleft", bty = "n", lwd = 2, pch = 16,
         col = colours[names(scenarios)],
         legend = vapply(scenarios, `[[`, "", "label"))
})

save_figure("sensitivity_heatmap", function() {
  ruin <- sensitivity$ruin_probability
  palette <- colorRampPalette(c("#f7fbff", "#fdae61", "#d73027"))(64)
  image(x = as.numeric(colnames(ruin)), y = as.numeric(rownames(ruin)),
        z = t(ruin), col = palette, zlim = c(0, 1),
        xlab = "Deterministic spread-widening shock (bp, day 10)",
        ylab = "Target leverage (assets / equity)",
        main = "Ruin probability: leverage x shock size")
  for (i in seq_len(nrow(ruin))) {
    for (j in seq_len(ncol(ruin))) {
      text(as.numeric(colnames(ruin))[j], as.numeric(rownames(ruin))[i],
           sprintf("%.2f", ruin[i, j]), cex = 0.8,
           col = if (ruin[i, j] > 0.55) "white" else "black")
    }
  }
})

save_figure("terminal_equity_distribution", function() {
  base_returns <- grid$equity_paths$base_25[, horizon + 1] / 100 - 1
  severe_returns <- grid$equity_paths$severe_widening_25[, horizon + 1] / 100 - 1
  breaks <- seq(-1, 2, by = 0.1)
  hist(pmin(base_returns, 2), breaks = breaks, freq = FALSE,
       col = rgb(0.2, 0.4, 0.8, 0.45), border = NA,
       xlab = "Terminal equity return over 60 days (capped at +200%)",
       ylab = "Density",
       main = "Terminal equity returns at 25x leverage")
  hist(pmin(severe_returns, 2), breaks = breaks, freq = FALSE,
       col = rgb(0.8, 0.2, 0.2, 0.45), border = NA, add = TRUE)
  abline(v = -1, col = "black", lty = 2)
  legend("topright", bty = "n",
         fill = c(rgb(0.2, 0.4, 0.8, 0.45), rgb(0.8, 0.2, 0.2, 0.45)),
         legend = c("Base", "Severe widening (+100bp)"))
})

# --- Console summary -------------------------------------------------------------
cat("Scenario summary (ruin probability / median terminal equity):\n")
print(summary_table[, c("scenario", "leverage", "ruin_probability",
                        "median_terminal_equity", "var_95", "es_95",
                        "var_99", "es_99")],
      row.names = FALSE)
cat("\nSensitivity: ruin probability by leverage (rows) x shock bp (cols):\n")
print(round(sensitivity$ruin_probability, 3))
cat("\nResults written to", results_dir, "\n")
