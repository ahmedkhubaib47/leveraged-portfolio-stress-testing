# Historical episode replays --------------------------------------------------
#
# Runs the leveraged balance sheet through actual observed spread paths for
# three stress episodes.  Only the spread path is historical: spread
# duration, carry, funding, margin terms and liquidity haircuts remain the
# stylized assumptions of R/portfolio.R, so a replay answers "what would
# this balance sheet have done if its spread had followed the high-yield
# index through that episode?", not "what did any real fund lose?".
#
# Days on which the spread widened by more than the jump threshold are
# flagged as stress-regime days, so forced sales on those days pay the
# multiplied liquidity haircut, exactly as jump days do in simulation.

#' Historical episodes replayed in this project.
#'
#' Windows are chosen to start before the widening and end near its peak /
#' early retracement, so the replay is dominated by the widening leg.
episode_definitions <- function() {
  list(
    gfc_2008 = list(
      label = "2008 GFC widening",
      start = as.Date("2008-09-01"),
      end = as.Date("2009-03-31")
    ),
    covid_2020 = list(
      label = "2020 COVID widening",
      start = as.Date("2020-02-01"),
      end = as.Date("2020-03-31")
    ),
    tightening_2022 = list(
      label = "2022 tightening widening",
      start = as.Date("2022-01-01"),
      end = as.Date("2022-07-31")
    )
  )
}

#' Extract one episode's spread path from a loaded series.
#'
#' @param series Data frame from `load_spread_series()`.
#' @param episode One entry of `episode_definitions()`.
#' @return The rows of `series` inside the episode window, in date order.
#'   Stops if the window contains no observations (e.g. the data vintage
#'   does not reach back that far), rather than silently returning an
#'   empty replay.
extract_episode <- function(series, episode) {
  out <- series[series$date >= episode$start & series$date <= episode$end, ]
  if (nrow(out) < 2) {
    stop("episode '", episode$label, "' (", episode$start, " to ",
         episode$end, ") has fewer than 2 observations in the supplied ",
         "series (", min(series$date), " to ", max(series$date), ")")
  }
  rownames(out) <- NULL
  out
}

#' Maximum drawdown of an equity path, as a fraction of the running peak.
max_drawdown <- function(equity_path) {
  stopifnot(length(equity_path) >= 1, all(is.finite(equity_path)))
  peak <- cummax(equity_path)
  if (any(peak <= 0)) return(1)
  max(1 - equity_path / peak)
}

#' Replay one episode at several leverage levels.
#'
#' @param episode_series Output of `extract_episode()`.
#' @param leverages Target leverage grid.
#' @param params Portfolio parameters (stylized; see R/portfolio.R).
#' @param jump_threshold_bp Daily widening above which a day counts as a
#'   stress-regime day for liquidity haircuts.
#' @param spread_carry_sensitivity If TRUE, also replay with the net carry
#'   set to the episode-start spread level (annualized), approximating the
#'   carry of actually holding the high-yield index rather than a
#'   convergence trade.  Reported as a sensitivity column only.
#' @return List with `summary` (one row per leverage) and `equity_paths`
#'   (named list of equity vectors, initial equity first).
replay_episode <- function(episode_series,
                           leverages = c(5, 10, 15, 20, 25, 30),
                           params = default_portfolio_params(),
                           jump_threshold_bp = 25,
                           spread_carry_sensitivity = TRUE) {
  spread_path <- matrix(episode_series$spread_bp, nrow = 1)
  daily_change <- diff(episode_series$spread_bp)
  stress_days <- matrix(daily_change > jump_threshold_bp, nrow = 1)

  carry_params <- params
  carry_params$net_carry_annual <- episode_series$spread_bp[1] / 10000

  rows <- list()
  equity_paths <- list()
  for (leverage in leverages) {
    sim <- simulate_portfolio(spread_path, stress_days, leverage, params)
    equity <- drop(sim$equity_paths)
    equity_paths[[as.character(leverage)]] <- equity

    terminal_carry <- NA_real_
    if (spread_carry_sensitivity) {
      sim_carry <- simulate_portfolio(spread_path, stress_days, leverage,
                                      carry_params)
      terminal_carry <- sim_carry$terminal_equity
    }

    rows[[length(rows) + 1]] <- data.frame(
      leverage = leverage,
      terminal_equity = sim$terminal_equity,
      min_equity = min(equity),
      max_drawdown = max_drawdown(equity),
      ruined = sim$ruined,
      ruin_date = if (sim$ruined) {
        as.character(episode_series$date[sim$ruin_day + 1])
      } else {
        NA_character_
      },
      distressed = min(equity) < 0.5 * params$initial_equity,
      forced_sales = sim$forced_sales,
      haircut_losses = sim$haircut_losses,
      min_equity_ratio = sim$min_equity_ratio,
      terminal_equity_spread_carry = terminal_carry,
      stringsAsFactors = FALSE
    )
  }

  list(summary = do.call(rbind, rows), equity_paths = equity_paths)
}

#' Spread-path summary statistics for one episode.
episode_spread_summary <- function(episode_series) {
  spread <- episode_series$spread_bp
  peak_index <- which.max(spread)
  data.frame(
    start_date = as.character(episode_series$date[1]),
    end_date = as.character(tail(episode_series$date, 1)),
    n_observations = nrow(episode_series),
    start_spread_bp = spread[1],
    peak_spread_bp = spread[peak_index],
    peak_date = as.character(episode_series$date[peak_index]),
    end_spread_bp = tail(spread, 1),
    widening_to_peak_bp = spread[peak_index] - spread[1],
    max_daily_widening_bp = max(diff(spread)),
    n_stress_days_gt25bp = sum(diff(spread) > 25),
    stringsAsFactors = FALSE
  )
}
