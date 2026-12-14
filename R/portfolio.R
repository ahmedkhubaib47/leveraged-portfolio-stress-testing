# Leveraged portfolio simulation --------------------------------------------
#
# Balance-sheet mechanics of a leveraged convergence trade:
#
#   Assets A, debt B, equity E = A - B, leverage L = A / E.
#
# Each day the asset book earns carry (funding rate plus a net convergence
# premium) and loses `spread_duration * change in spread`.  Debt accrues at
# the funding rate.  Because equity is the residual, an asset move of x%
# moves equity by roughly L * x% -- the arithmetic at the heart of the
# LTCM failure.
#
# Two frictions turn mark-to-market losses into irreversible damage:
#   * Margin maintenance: if the equity ratio E/A falls below a threshold,
#     the fund must sell assets immediately to restore target leverage.
#   * Liquidity haircuts: forced sales execute below mark, with the
#     discount growing in sale size relative to market depth and worsening
#     sharply in jump/stress regimes.
#
# All parameters are stylized assumptions (see README), not estimates.

#' Default portfolio / financing parameters.
default_portfolio_params <- function() {
  list(
    initial_equity          = 100,    # stylized equity, $m
    spread_duration         = 3.5,    # asset value sensitivity per unit spread
    funding_rate_annual     = 0.04,   # borrowing cost
    net_carry_annual        = 0.0075, # convergence premium over funding
    trading_days            = 252,
    maintenance_equity_ratio = 0.03,  # margin call if E/A falls below 3%
    rebalance_every         = 5,      # days between scheduled rebalances
    rebalance_band          = 0.20,   # rebalance if leverage drifts >20%
    base_haircut            = 0.002,  # 20bp baseline exit discount
    impact_coefficient      = 0.01,   # extra haircut per unit sale/depth
    market_depth            = 5000,   # stylized daily market depth, $m
    max_haircut             = 0.15,   # haircut cap
    stress_haircut_multiplier = 2.5,  # haircut multiplier on jump days
    transaction_cost        = 0.0005  # 5bp cost on voluntary rebalancing
  )
}

#' Liquidity haircut on a forced sale.
#'
#' The discount grows with the size of the sale relative to market depth
#' and is multiplied up in stress regimes, when dealers widen bid-ask
#' spreads precisely when leveraged holders must sell.
#'
#' @param sale_amount Gross asset amount sold (same units as equity).
#' @param params Portfolio parameters.
#' @param stress_multiplier Regime multiplier (1 in calm markets).
#' @return Haircut fraction in [0, max_haircut].
liquidity_haircut <- function(sale_amount,
                              params = default_portfolio_params(),
                              stress_multiplier = 1) {
  raw <- (params$base_haircut +
            params$impact_coefficient * sale_amount / params$market_depth) *
    stress_multiplier
  pmin(raw, params$max_haircut)
}

#' Simulate a leveraged portfolio over pre-simulated spread paths.
#'
#' Vectorised across paths; the same spread paths can be reused for every
#' leverage level so that comparisons use common random numbers.
#'
#' @param spread_paths Matrix from `simulate_spread_paths()$spread`.
#' @param jump_regime Logical matrix from `simulate_spread_paths()$jump_regime`.
#' @param target_leverage Assets/equity the fund targets and rebalances to.
#' @param params Portfolio parameters.
#' @return A list with equity paths, terminal equity, ruin indicators and
#'   day, minimum equity ratio, forced-sale counts and haircut losses.
simulate_portfolio <- function(spread_paths,
                               jump_regime,
                               target_leverage,
                               params = default_portfolio_params()) {
  n_paths <- nrow(spread_paths)
  horizon <- ncol(spread_paths) - 1
  stopifnot(nrow(jump_regime) == n_paths, ncol(jump_regime) == horizon,
            target_leverage >= 0)

  equity <- rep(params$initial_equity, n_paths)
  if (target_leverage == 0) {
    # Unlevered cash: equity held as cash, no debt, no spread exposure.
    assets <- equity
    debt <- rep(0, n_paths)
  } else {
    assets <- target_leverage * equity
    debt <- assets - equity
  }

  alive <- rep(TRUE, n_paths)
  ruined <- rep(FALSE, n_paths)
  ruin_day <- rep(NA_integer_, n_paths)
  forced_sales <- integer(n_paths)
  haircut_losses <- numeric(n_paths)
  min_equity_ratio <- rep(1 / max(target_leverage, 1), n_paths)

  equity_paths <- matrix(NA_real_, nrow = n_paths, ncol = horizon + 1)
  equity_paths[, 1] <- equity

  daily_funding <- params$funding_rate_annual / params$trading_days
  daily_asset_carry <- (params$funding_rate_annual +
                          params$net_carry_annual) / params$trading_days

  mark_ruin <- function(idx, day) {
    ruined[idx] <<- TRUE
    ruin_day[idx] <<- day
    alive[idx] <<- FALSE
    equity[idx] <<- 0
  }

  for (t in seq_len(horizon)) {
    if (!any(alive)) {
      equity_paths[, t + 1] <- equity
      next
    }

    # --- Mark to market -------------------------------------------------
    spread_change_bp <- spread_paths[, t + 1] - spread_paths[, t]
    asset_return <- daily_asset_carry -
      params$spread_duration * spread_change_bp / 10000
    asset_return <- pmax(asset_return, -0.95)
    if (target_leverage == 0) asset_return <- rep(0, n_paths)  # cash

    assets[alive] <- assets[alive] * (1 + asset_return[alive])
    debt[alive] <- debt[alive] * (1 + daily_funding)
    equity[alive] <- assets[alive] - debt[alive]

    newly_ruined <- alive & equity <= 0
    if (any(newly_ruined)) mark_ruin(newly_ruined, t)

    equity_ratio <- ifelse(assets > 0, equity / assets, 1)
    min_equity_ratio <- pmin(min_equity_ratio,
                             ifelse(alive, equity_ratio, min_equity_ratio))

    stress_multiplier <- ifelse(jump_regime[, t],
                                params$stress_haircut_multiplier, 1)

    # --- Margin calls: forced deleveraging ------------------------------
    breach <- alive & equity_ratio < params$maintenance_equity_ratio
    if (any(breach)) {
      idx <- which(breach)
      target_assets <- target_leverage * equity[idx]
      sale <- pmax(assets[idx] - target_assets, 0)
      haircut <- liquidity_haircut(sale, params, stress_multiplier[idx])
      loss <- sale * haircut
      assets[idx] <- assets[idx] - sale
      debt[idx] <- debt[idx] - sale * (1 - haircut)
      equity[idx] <- assets[idx] - debt[idx]
      forced_sales[idx] <- forced_sales[idx] + as.integer(sale > 1e-9)
      haircut_losses[idx] <- haircut_losses[idx] + loss
      newly_ruined <- idx[equity[idx] <= 0]
      if (length(newly_ruined) > 0) mark_ruin(newly_ruined, t)
    }

    # --- Scheduled rebalancing toward target leverage -------------------
    if (target_leverage > 0 && t %% params$rebalance_every == 0) {
      current_leverage <- ifelse(equity > 0, assets / equity, Inf)
      drift <- abs(current_leverage / target_leverage - 1)
      rebalance <- alive & drift > params$rebalance_band
      if (any(rebalance)) {
        idx <- which(rebalance)
        target_assets <- target_leverage * equity[idx]
        trade <- target_assets - assets[idx]  # >0 buy, <0 sell
        haircut <- liquidity_haircut(abs(trade), params,
                                     stress_multiplier[idx])
        cost <- abs(trade) * (haircut + params$transaction_cost)
        # Buys are debt-financed; sells repay debt.  Costs hit equity.
        assets[idx] <- assets[idx] + trade
        debt[idx] <- debt[idx] + trade + cost
        equity[idx] <- assets[idx] - debt[idx]
        haircut_losses[idx] <- haircut_losses[idx] + cost
        newly_ruined <- idx[equity[idx] <= 0]
        if (length(newly_ruined) > 0) mark_ruin(newly_ruined, t)
      }
    }

    equity_paths[, t + 1] <- equity
  }

  list(
    equity_paths = equity_paths,
    terminal_equity = equity,
    ruined = ruined,
    ruin_day = ruin_day,
    min_equity_ratio = min_equity_ratio,
    forced_sales = forced_sales,
    haircut_losses = haircut_losses,
    target_leverage = target_leverage,
    initial_equity = params$initial_equity
  )
}
