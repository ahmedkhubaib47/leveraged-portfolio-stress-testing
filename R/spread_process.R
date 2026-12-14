# Credit spread process -------------------------------------------------------
#
# The convergence trade is exposed to a credit/liquidity spread.  In calm
# markets the spread is modelled as a mean-reverting Ornstein-Uhlenbeck (OU)
# process.  Occasional positive jumps represent abrupt spread-widening
# episodes (flight to quality, dealer withdrawal, forced selling by other
# leveraged holders).  All parameters are stylized modelling assumptions,
# documented in the README; they are not estimated from LTCM data.

#' Default parameters for the spread process.
#'
#' @return A list of parameters.  Spreads are measured in basis points (bp).
default_spread_params <- function() {
  list(
    initial_spread_bp      = 100,   # starting spread level
    long_run_mean_bp       = 100,   # OU long-run mean (theta)
    kappa                  = 0.03,  # daily mean-reversion speed (half-life ~23 days)
    stationary_sd_bp       = 25,    # stationary standard deviation of the OU process
    jump_probability       = 0.005, # daily probability of a widening jump
    jump_mean_bp           = 30,    # mean jump size
    jump_sd_bp             = 15,    # jump size dispersion
    min_spread_bp          = 2      # numerical floor
  )
}

#' Theoretical stationary variance of the discretised OU process.
#'
#' The simulation uses the exact OU discretisation
#'   s[t+1] = theta + phi * (s[t] - theta) + sigma * sqrt(1 - phi^2) * z[t]
#' with phi = exp(-kappa), so the stationary variance is sigma^2 by
#' construction.  This helper exposes that quantity for testing.
ou_stationary_variance <- function(params = default_spread_params()) {
  params$stationary_sd_bp^2
}

#' Simulate credit spread paths.
#'
#' @param n_paths Number of Monte Carlo paths.
#' @param horizon Number of daily steps.
#' @param params Parameter list, see `default_spread_params()`.
#' @param seed Optional seed; supplying the same seed reproduces the same
#'   innovations, which is how common random numbers are shared across
#'   leverage levels and shock sizes.
#' @param shock_bp Deterministic spread-widening shock (bp) applied on
#'   `shock_day`.  After the shock the OU dynamics pull the spread back
#'   toward its long-run mean.
#' @param shock_day Day on which the deterministic shock lands (1-indexed
#'   step).  Ignored when `shock_bp` is zero.
#' @return A list with `spread` (n_paths x (horizon + 1) matrix, including
#'   the initial level in column 1) and `jump_regime` (n_paths x horizon
#'   logical matrix flagging days with a jump or deterministic shock, used
#'   to worsen liquidity haircuts).
simulate_spread_paths <- function(n_paths = 10000,
                                  horizon = 60,
                                  params = default_spread_params(),
                                  seed = NULL,
                                  shock_bp = 0,
                                  shock_day = 10) {
  if (!is.null(seed)) set.seed(seed)
  stopifnot(n_paths >= 1, horizon >= 1)
  if (shock_bp != 0) stopifnot(shock_day >= 1, shock_day <= horizon)

  phi <- exp(-params$kappa)
  innovation_sd <- params$stationary_sd_bp * sqrt(1 - phi^2)

  spread <- matrix(NA_real_, nrow = n_paths, ncol = horizon + 1)
  jump_regime <- matrix(FALSE, nrow = n_paths, ncol = horizon)
  spread[, 1] <- params$initial_spread_bp

  for (t in seq_len(horizon)) {
    z <- rnorm(n_paths)
    next_spread <- params$long_run_mean_bp +
      phi * (spread[, t] - params$long_run_mean_bp) +
      innovation_sd * z

    # Widening jumps: positive, truncated away from zero so that a "jump"
    # is always an economically meaningful widening.
    jump_today <- runif(n_paths) < params$jump_probability
    if (any(jump_today)) {
      jump_size <- pmax(rnorm(sum(jump_today),
                              mean = params$jump_mean_bp,
                              sd = params$jump_sd_bp), 5)
      next_spread[jump_today] <- next_spread[jump_today] + jump_size
      jump_regime[jump_today, t] <- TRUE
    }

    # Deterministic scenario shock.
    if (shock_bp != 0 && t == shock_day) {
      next_spread <- next_spread + shock_bp
      jump_regime[, t] <- TRUE
    }

    spread[, t + 1] <- pmax(next_spread, params$min_spread_bp)
  }

  list(spread = spread, jump_regime = jump_regime)
}
