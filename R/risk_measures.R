# Risk measures ---------------------------------------------------------------
#
# Ruin (equity exhausted), distress (equity halved), and Value at Risk /
# Expected Shortfall of terminal equity returns.  Losses are reported as
# positive fractions of initial equity, so a VaR of 0.40 means a 40% equity
# loss at the stated confidence level over the simulation horizon.

#' Risk summary for one portfolio simulation.
#'
#' @param sim Result of `simulate_portfolio()`.
#' @return A one-row data frame of risk measures.
equity_risk_measures <- function(sim) {
  terminal_return <- sim$terminal_equity / sim$initial_equity - 1
  loss <- -terminal_return

  var_at <- function(level) {
    as.numeric(quantile(loss, probs = level, names = FALSE, type = 7))
  }
  es_at <- function(level) {
    threshold <- var_at(level)
    tail_losses <- loss[loss >= threshold]
    if (length(tail_losses) == 0) threshold else mean(tail_losses)
  }

  data.frame(
    ruin_probability       = mean(sim$ruined),
    distress_probability   = mean(sim$terminal_equity <
                                    0.5 * sim$initial_equity),
    median_terminal_equity = median(sim$terminal_equity),
    mean_terminal_equity   = mean(sim$terminal_equity),
    equity_q05             = as.numeric(quantile(sim$terminal_equity, 0.05,
                                                 names = FALSE)),
    equity_q95             = as.numeric(quantile(sim$terminal_equity, 0.95,
                                                 names = FALSE)),
    var_95                 = var_at(0.95),
    es_95                  = es_at(0.95),
    var_99                 = var_at(0.99),
    es_99                  = es_at(0.99),
    median_ruin_day        = if (any(sim$ruined)) {
      median(sim$ruin_day[sim$ruined])
    } else {
      NA_real_
    },
    mean_forced_sales      = mean(sim$forced_sales),
    mean_haircut_loss      = mean(sim$haircut_losses),
    stringsAsFactors = FALSE
  )
}

#' Labelled one-row summary for a scenario x leverage combination.
summarise_simulation <- function(sim, scenario, leverage) {
  cbind(
    data.frame(scenario = scenario, leverage = leverage,
               stringsAsFactors = FALSE),
    equity_risk_measures(sim)
  )
}
