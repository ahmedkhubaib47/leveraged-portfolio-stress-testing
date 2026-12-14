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
            "stress_scenarios.R")) {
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

cat(sprintf("\nAll %d tests passed.\n", n_passed))
