# Stress scenarios ------------------------------------------------------------
#
# Scenarios combine a deterministic spread-widening shock with changes to
# jump intensity and liquidity conditions.  They are deliberately stylized:
# the point is to map how ruin risk scales with leverage and shock severity,
# not to recreate any specific historical episode tick by tick.

#' Scenario definitions.
#'
#' Each scenario overrides spread-process and/or portfolio parameters and
#' may impose a deterministic shock on day 10 of the 60-day horizon.
scenario_definitions <- function() {
  list(
    base = list(
      label = "Base",
      shock_bp = 0,
      spread = list(jump_probability = 0.005,
                    jump_mean_bp = 30, jump_sd_bp = 15),
      portfolio = list()
    ),
    moderate_widening = list(
      label = "Moderate widening (+50bp)",
      shock_bp = 50,
      spread = list(jump_probability = 0.01,
                    jump_mean_bp = 30, jump_sd_bp = 15),
      portfolio = list()
    ),
    severe_widening = list(
      label = "Severe widening (+100bp)",
      shock_bp = 100,
      spread = list(jump_probability = 0.015,
                    jump_mean_bp = 40, jump_sd_bp = 20),
      portfolio = list()
    ),
    extreme_widening = list(
      label = "Extreme widening (+150bp)",
      shock_bp = 150,
      spread = list(jump_probability = 0.02,
                    jump_mean_bp = 50, jump_sd_bp = 25),
      portfolio = list()
    ),
    liquidity_freeze = list(
      label = "Liquidity freeze (+75bp)",
      shock_bp = 75,
      spread = list(jump_probability = 0.015,
                    jump_mean_bp = 40, jump_sd_bp = 20),
      portfolio = list(stress_haircut_multiplier = 6,
                       market_depth = 1500,
                       maintenance_equity_ratio = 0.035)
    )
  )
}

#' Merge parameter overrides into a default parameter list.
apply_overrides <- function(params, overrides) {
  for (name in names(overrides)) params[[name]] <- overrides[[name]]
  params
}

#' Run every scenario across a leverage grid.
#'
#' Spread paths are simulated once per scenario and reused for all leverage
#' levels (common random numbers), so differences across leverage reflect
#' balance-sheet mechanics rather than sampling noise.
#'
#' @return A list with `summary` (one row per scenario x leverage) and
#'   `equity_paths` (named list of path matrices kept for plotting).
run_scenario_grid <- function(n_paths = 10000,
                              horizon = 60,
                              leverages = c(5, 10, 15, 20, 25, 30),
                              seed = 20261214) {
  scenarios <- scenario_definitions()
  rows <- list()
  kept_paths <- list()

  for (i in seq_along(scenarios)) {
    scenario_name <- names(scenarios)[i]
    scenario <- scenarios[[i]]
    spread_params <- apply_overrides(default_spread_params(),
                                     scenario$spread)
    portfolio_params <- apply_overrides(default_portfolio_params(),
                                        scenario$portfolio)
    paths <- simulate_spread_paths(n_paths, horizon, spread_params,
                                   seed = seed + i,
                                   shock_bp = scenario$shock_bp,
                                   shock_day = 10)
    for (leverage in leverages) {
      sim <- simulate_portfolio(paths$spread, paths$jump_regime,
                                leverage, portfolio_params)
      rows[[length(rows) + 1]] <- summarise_simulation(sim, scenario_name,
                                                       leverage)
      if ((scenario_name == "base" && leverage %in% c(10, 25)) ||
          (scenario_name == "severe_widening" && leverage == 25)) {
        kept_paths[[paste(scenario_name, leverage, sep = "_")]] <-
          sim$equity_paths
      }
    }
  }

  list(summary = do.call(rbind, rows), equity_paths = kept_paths)
}

#' Sensitivity of ruin risk to leverage and deterministic shock size.
#'
#' The same seed is used for every shock size, so the underlying OU
#' innovations and jumps are identical and only the shock differs.
#'
#' @return A list with ruin-probability and median-terminal-equity matrices
#'   (leverage in rows, shock size in columns).
run_sensitivity_grid <- function(n_paths = 10000,
                                 horizon = 60,
                                 leverages = c(5, 10, 15, 20, 25, 30),
                                 shocks_bp = c(0, 25, 50, 75, 100, 150, 200),
                                 seed = 20261214) {
  spread_params <- default_spread_params()
  portfolio_params <- default_portfolio_params()
  ruin <- matrix(NA_real_, nrow = length(leverages),
                 ncol = length(shocks_bp),
                 dimnames = list(leverage = leverages, shock_bp = shocks_bp))
  median_equity <- ruin

  for (j in seq_along(shocks_bp)) {
    paths <- simulate_spread_paths(n_paths, horizon, spread_params,
                                   seed = seed,
                                   shock_bp = shocks_bp[j],
                                   shock_day = 10)
    for (i in seq_along(leverages)) {
      sim <- simulate_portfolio(paths$spread, paths$jump_regime,
                                leverages[i], portfolio_params)
      ruin[i, j] <- mean(sim$ruined)
      median_equity[i, j] <- median(sim$terminal_equity)
    }
  }

  list(ruin_probability = ruin, median_terminal_equity = median_equity)
}
