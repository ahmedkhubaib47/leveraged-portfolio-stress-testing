# Calibration to observed credit spreads --------------------------------------
#
# Estimates the spread-process parameters from the ICE BofA US High Yield
# Index option-adjusted spread (FRED series BAMLH0A0HYM2, percent, daily).
#
# Data provenance (see scripts/download_data.R and README): since April 2026
# FRED distributes only a trailing three-year window of this ICE-licensed
# series, so the official download no longer contains the 2008 or 2020
# episodes.  The long history used here is an archived copy of the same FRED
# series preserved by a third party before that restriction; it is validated
# observation-by-observation against the current official FRED download over
# their overlap (exact agreement on every overlapping observation in the
# retrieved vintage).  Raw files live in data/raw/ and are git-ignored: the
# index values are ICE Data Indices property and are not redistributed here.
#
# Estimation approach, in two layers:
#
# 1. Descriptive OU fit.  The exact discretisation of the OU process is an
#    AR(1):  s[t] = theta * (1 - phi) + phi * s[t-1] + e[t],
#    phi = exp(-kappa),  sd(e) = stationary_sd * sqrt(1 - phi^2).
#    Conditional maximum likelihood for (intercept, phi, sd(e)) is OLS, so
#    kappa, theta and the stationary SD are recovered by that mapping, with
#    delta-method standard errors from the regression covariance matrix.
#
# 2. Jump-adjusted calibration for simulation.  Large positive residuals
#    (widenings above a stated threshold) are classified as jumps.  Simply
#    bolting those jumps onto the layer-1 diffusion would double-count jump
#    variance, because the layer-1 innovation SD already contains it.  The
#    simulation parameters therefore come from an iterated two-step fit:
#    estimate the OU diffusion excluding jump days, re-detect jumps from the
#    new residuals, and repeat until the jump set is stable.  Excluding
#    one-sided (positive-only) outliers truncates the residual distribution
#    and biases kappa upward / theta downward relative to the raw fit; both
#    layers are reported so the size of that adjustment is visible.
#
# A joint OU-plus-jump mixture likelihood was also tried during development
# and is not used: with fat-tailed, volatility-clustered innovations of both
# signs, the mixture component absorbs ordinary tail days (estimated jump
# probability above 10% with a near-zero mean jump) instead of identifying
# rare widening jumps.  The threshold approach is transparent about what it
# calls a jump.

#' Load a spread series CSV from data/raw/.
#'
#' Accepts either the official FRED layout (`observation_date,BAMLH0A0HYM2`)
#' or the archived-mirror layout (`date,value`).  Values are percent in both
#' files and are converted to basis points.
#'
#' @param path Path to the CSV file.
#' @return Data frame with `date` (Date) and `spread_bp`, sorted by date,
#'   missing values removed.
load_spread_series <- function(path) {
  raw <- read.csv(path, stringsAsFactors = FALSE)
  if (all(c("observation_date", "BAMLH0A0HYM2") %in% names(raw))) {
    out <- data.frame(date = as.Date(raw$observation_date),
                      spread_bp = as.numeric(raw$BAMLH0A0HYM2) * 100)
  } else if (all(c("date", "value") %in% names(raw))) {
    out <- data.frame(date = as.Date(raw$date),
                      spread_bp = as.numeric(raw$value) * 100)
  } else {
    stop("unrecognised spread CSV layout in ", path,
         " (columns: ", paste(names(raw), collapse = ", "), ")")
  }
  out <- out[!is.na(out$date) & !is.na(out$spread_bp), ]
  out <- out[order(out$date), ]
  rownames(out) <- NULL
  out
}

#' Compare two vintages of the same series over their overlapping dates.
#'
#' @return List with overlap count, exact-match count and maximum absolute
#'   difference in basis points.
validate_series_overlap <- function(a, b) {
  merged <- merge(a, b, by = "date", suffixes = c("_a", "_b"))
  if (nrow(merged) == 0) stop("series have no overlapping dates")
  diff_bp <- abs(merged$spread_bp_a - merged$spread_bp_b)
  list(n_overlap = nrow(merged),
       n_exact = sum(diff_bp < 1e-9),
       max_abs_diff_bp = max(diff_bp),
       overlap_start = min(merged$date),
       overlap_end = max(merged$date))
}

#' Estimate OU parameters by the AR(1) mapping of the exact discretisation.
#'
#' @param spread_bp Numeric vector of spread levels in basis points,
#'   consecutive observations (assumed equally spaced trading days).
#' @param keep Optional logical vector over the n-1 transitions selecting
#'   which transitions enter the regression (used to exclude jump days).
#' @return List with kappa, theta_bp, stationary_sd_bp, innovation_sd_bp,
#'   phi, half-life in days, delta-method standard errors, the fitted
#'   regression, and residuals for *all* transitions (so jumps can be
#'   detected out of the estimation subsample as well).
estimate_ou_ar1 <- function(spread_bp, keep = NULL) {
  stopifnot(length(spread_bp) >= 50, all(is.finite(spread_bp)))
  x <- spread_bp[-length(spread_bp)]
  y <- spread_bp[-1]
  if (is.null(keep)) keep <- rep(TRUE, length(x))
  stopifnot(length(keep) == length(x), sum(keep) >= 50)

  fit <- lm(y[keep] ~ x[keep])
  intercept <- unname(coef(fit)[1])
  phi <- unname(coef(fit)[2])
  if (phi <= 0 || phi >= 1) {
    stop("AR(1) coefficient outside (0, 1): phi = ", phi,
         "; OU mapping not defined")
  }
  innovation_sd <- summary(fit)$sigma
  kappa <- -log(phi)
  theta <- intercept / (1 - phi)
  stationary_sd <- innovation_sd / sqrt(1 - phi^2)

  # Delta-method SEs.  Parameters of interest as functions of
  # (intercept, phi): kappa = -log(phi), theta = intercept / (1 - phi),
  # stationary_sd = innovation_sd / sqrt(1 - phi^2) (treating innovation_sd
  # as fixed for this term; its own sampling error is comparatively small).
  vcov_ab <- vcov(fit)
  grad_kappa <- c(0, -1 / phi)
  grad_theta <- c(1 / (1 - phi), intercept / (1 - phi)^2)
  grad_stat <- c(0, stationary_sd * phi / (1 - phi^2))
  delta_se <- function(grad) sqrt(max(drop(t(grad) %*% vcov_ab %*% grad), 0))

  list(
    kappa = kappa,
    kappa_se = delta_se(grad_kappa),
    theta_bp = theta,
    theta_se_bp = delta_se(grad_theta),
    stationary_sd_bp = stationary_sd,
    stationary_sd_se_bp = delta_se(grad_stat),
    innovation_sd_bp = innovation_sd,
    phi = phi,
    phi_se = sqrt(vcov_ab[2, 2]),
    half_life_days = log(2) / kappa,
    intercept_bp = intercept,
    n_transitions = length(x),
    n_used = sum(keep),
    residuals_bp = y - (intercept + phi * x),
    fit = fit
  )
}

#' Detect widening jumps as residuals above a threshold.
#'
#' @param residuals_bp One-step residuals from an OU fit.
#' @param threshold_bp Jump threshold in basis points (default 25bp, roughly
#'   five times the robust (MAD) residual SD in the full sample and well
#'   above ordinary daily index noise).
#' @return Logical vector flagging jump transitions.
detect_jumps <- function(residuals_bp, threshold_bp = 25) {
  residuals_bp > threshold_bp
}

#' Empirical jump frequency and size distribution.
#'
#' Jump size is the full one-step residual on a jump day (diffusion plus
#' jump), which is what the simulator adds on top of that day's diffusion
#' draw; this slightly overstates the pure jump component and is disclosed
#' as such in the README.
jump_statistics <- function(residuals_bp, threshold_bp = 25) {
  is_jump <- detect_jumps(residuals_bp, threshold_bp)
  sizes <- residuals_bp[is_jump]
  list(
    threshold_bp = threshold_bp,
    n_transitions = length(residuals_bp),
    n_jumps = sum(is_jump),
    jump_probability = mean(is_jump),
    jump_mean_bp = if (length(sizes)) mean(sizes) else NA_real_,
    jump_sd_bp = if (length(sizes) > 1) sd(sizes) else NA_real_,
    jump_median_bp = if (length(sizes)) median(sizes) else NA_real_,
    jump_q90_bp = if (length(sizes)) {
      as.numeric(quantile(sizes, 0.9, names = FALSE))
    } else {
      NA_real_
    },
    jump_max_bp = if (length(sizes)) max(sizes) else NA_real_,
    mean_excess_bp = if (length(sizes)) mean(sizes - threshold_bp) else NA_real_
  )
}

#' Iterated jump-adjusted calibration.
#'
#' Alternates between (i) OU estimation excluding jump transitions and
#' (ii) jump detection from the resulting residuals, until the jump set
#' stops changing (or `max_iter` is reached).
#'
#' @return List with the final OU fit (`ou`), jump statistics (`jumps`),
#'   the jump indicator over transitions, and the iteration count.
calibrate_jump_adjusted <- function(spread_bp, threshold_bp = 25,
                                    max_iter = 50) {
  keep <- rep(TRUE, length(spread_bp) - 1)
  ou <- NULL
  for (iteration in seq_len(max_iter)) {
    ou <- estimate_ou_ar1(spread_bp, keep = keep)
    new_keep <- !detect_jumps(ou$residuals_bp, threshold_bp)
    if (identical(new_keep, keep)) {
      return(list(ou = ou,
                  jumps = jump_statistics(ou$residuals_bp, threshold_bp),
                  is_jump = !keep,
                  iterations = iteration,
                  converged = TRUE))
    }
    keep <- new_keep
  }
  list(ou = ou,
       jumps = jump_statistics(ou$residuals_bp, threshold_bp),
       is_jump = !keep,
       iterations = max_iter,
       converged = FALSE)
}

#' Convert a calibration result into simulator spread parameters.
#'
#' The simulation starts at the estimated long-run mean, matching the
#' stylized setup (which also starts at its long-run mean) so that the
#' comparison isolates dynamics rather than starting level.  The spread
#' floor is set to 50bp, below the sample minimum of the HY index.
calibrated_spread_params <- function(calibration, min_spread_bp = 50) {
  ou <- calibration$ou
  jumps <- calibration$jumps
  list(
    initial_spread_bp = ou$theta_bp,
    long_run_mean_bp = ou$theta_bp,
    kappa = ou$kappa,
    stationary_sd_bp = ou$stationary_sd_bp,
    jump_probability = jumps$jump_probability,
    jump_mean_bp = jumps$jump_mean_bp,
    jump_sd_bp = jumps$jump_sd_bp,
    min_spread_bp = min_spread_bp
  )
}

#' Write calibrated parameters to a JSON file (round-trippable).
save_calibrated_params <- function(params, path, metadata = list()) {
  if (!requireNamespace("jsonlite", quietly = TRUE)) {
    stop("jsonlite is required to write calibrated parameters")
  }
  payload <- c(list(spread_params = params), metadata)
  jsonlite::write_json(payload, path, pretty = TRUE, auto_unbox = TRUE,
                       digits = 10)
  invisible(path)
}

#' Read calibrated parameters written by `save_calibrated_params()`.
load_calibrated_params <- function(path) {
  if (!requireNamespace("jsonlite", quietly = TRUE)) {
    stop("jsonlite is required to read calibrated parameters")
  }
  payload <- jsonlite::read_json(path, simplifyVector = TRUE)
  params <- payload$spread_params
  expected <- names(default_spread_params())
  missing <- setdiff(expected, names(params))
  if (length(missing) > 0) {
    stop("calibrated parameter file is missing: ",
         paste(missing, collapse = ", "))
  }
  params[expected]
}

#' One-row summary of an OU fit, for results tables.
ou_summary_row <- function(ou, sample_label, start_date, end_date) {
  data.frame(
    sample = sample_label,
    start_date = as.character(start_date),
    end_date = as.character(end_date),
    n_transitions = ou$n_transitions,
    n_used = ou$n_used,
    kappa = ou$kappa,
    kappa_se = ou$kappa_se,
    half_life_days = ou$half_life_days,
    theta_bp = ou$theta_bp,
    theta_se_bp = ou$theta_se_bp,
    stationary_sd_bp = ou$stationary_sd_bp,
    stationary_sd_se_bp = ou$stationary_sd_se_bp,
    innovation_sd_bp = ou$innovation_sd_bp,
    phi = ou$phi,
    phi_se = ou$phi_se,
    stringsAsFactors = FALSE
  )
}
