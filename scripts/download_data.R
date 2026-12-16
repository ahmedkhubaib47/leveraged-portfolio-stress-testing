# Download the high-yield spread series ---------------------------------------
#
# Usage (from the repository root):
#   Rscript scripts/download_data.R
#
# Series: ICE BofA US High Yield Index Option-Adjusted Spread, FRED series
# BAMLH0A0HYM2 (percent, daily close), source Ice Data Indices, LLC via the
# Federal Reserve Bank of St. Louis.
#
# Two files are written to data/raw/ (git-ignored; the index values are ICE
# property and are not redistributed in this repository):
#
#   BAMLH0A0HYM2_fred_current.csv
#     The official FRED download.  Since April 2026 FRED distributes only a
#     trailing three-year window of this ICE-licensed series ("Starting in
#     April 2026, this series will only include 3 years of observations.
#     For more data, go to the source."), whatever start date is requested,
#     so this file no longer reaches the 2008 or 2020 episodes.
#
#   hy_oas_archive_mirror.csv
#     An archived copy of the same FRED series (1996-12-31 onward) preserved
#     by a third-party market-indicators project before the restriction and
#     merged with the current FRED window by that project.  It is used for
#     the long-history calibration and episode replays, and is validated
#     against the official download over their overlap in
#     scripts/run_calibration.R.  Treat it as a third-party archive of the
#     FRED series, not as an ICE or FRED publication.
#
# The FRED endpoint intermittently times out through some networks, so each
# download is retried.  A provenance record (URLs, retrieval time, file
# sizes, sample ranges) is written to results/data_provenance.json.

suppressPackageStartupMessages(library(jsonlite))

args <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", args, value = TRUE)
repo_root <- if (length(file_arg) > 0) {
  dirname(dirname(normalizePath(sub("^--file=", "", file_arg[1]))))
} else {
  getwd()
}
source(file.path(repo_root, "R", "spread_process.R"))
source(file.path(repo_root, "R", "calibration.R"))

raw_dir <- file.path(repo_root, "data", "raw")
results_dir <- file.path(repo_root, "results")
dir.create(raw_dir, showWarnings = FALSE, recursive = TRUE)
dir.create(results_dir, showWarnings = FALSE, recursive = TRUE)

downloads <- list(
  list(
    file = "BAMLH0A0HYM2_fred_current.csv",
    url = paste0("https://fred.stlouisfed.org/graph/fredgraph.csv",
                 "?id=BAMLH0A0HYM2&cosd=1996-12-31"),
    description = paste("Official FRED download of BAMLH0A0HYM2;",
                        "trailing three-year window only since April 2026")
  ),
  list(
    file = "hy_oas_archive_mirror.csv",
    url = paste0("https://cdn.jsdelivr.net/gh/raylia529/",
                 "market-indicators-dashboard@main/data/hy_oas.csv"),
    description = paste("Third-party archived copy of FRED BAMLH0A0HYM2",
                        "(raylia529/market-indicators-dashboard),",
                        "preserved before the FRED window restriction")
  )
)

download_with_retries <- function(url, dest, attempts = 5) {
  # Download to a temporary file and move into place only on success, so a
  # failed refresh never truncates a previously downloaded copy.  The
  # system-curl method is tried first: the FRED endpoint intermittently
  # fails through libcurl's HTTP/2 path on some networks.
  tmp <- tempfile(fileext = ".csv")
  on.exit(unlink(tmp), add = TRUE)
  for (attempt in seq_len(attempts)) {
    for (method in c("curl", "auto")) {
      status <- tryCatch(
        download.file(url, tmp, quiet = TRUE, mode = "wb", method = method,
                      headers = c("User-Agent" = "Mozilla/5.0")),
        error = function(e) -1L,
        warning = function(w) -1L
      )
      if (identical(as.integer(status), 0L) && file.exists(tmp) &&
          file.size(tmp) > 1000) {
        if (!file.copy(tmp, dest, overwrite = TRUE)) {
          stop("could not write ", dest)
        }
        return(attempt)
      }
    }
    cat(sprintf("  attempt %d failed for %s\n", attempt, url))
    Sys.sleep(2 * attempt)
  }
  stop("download failed after ", attempts, " attempts: ", url)
}

provenance <- list(
  series_id = "BAMLH0A0HYM2",
  series_name = "ICE BofA US High Yield Index Option-Adjusted Spread",
  source = "Ice Data Indices, LLC, retrieved from FRED, Federal Reserve Bank of St. Louis",
  units = "percent, daily close, not seasonally adjusted",
  retrieved_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
  fred_window_restriction = paste(
    "Since April 2026 FRED distributes only a trailing three-year window",
    "of this ICE-licensed series, whatever start date is requested; the",
    "official download therefore no longer contains the 2008 or 2020",
    "episodes."),
  raw_data_policy = paste(
    "Raw files are cached in data/raw/ and git-ignored; index values are",
    "ICE Data Indices property and are not redistributed in this",
    "repository. Only summary statistics, estimates and figures derived",
    "from them are reported."),
  files = list()
)

for (item in downloads) {
  dest <- file.path(raw_dir, item$file)
  cat("Downloading", item$file, "\n")
  attempts_used <- download_with_retries(item$url, dest)
  series <- load_spread_series(dest)
  provenance$files[[item$file]] <- list(
    url = item$url,
    description = item$description,
    attempts_used = attempts_used,
    size_bytes = file.size(dest),
    n_observations = nrow(series),
    first_observation = as.character(min(series$date)),
    last_observation = as.character(max(series$date))
  )
  cat(sprintf("  %d observations, %s to %s\n", nrow(series),
              min(series$date), max(series$date)))
}

write_json(provenance, file.path(results_dir, "data_provenance.json"),
           pretty = TRUE, auto_unbox = TRUE)
cat("Provenance written to results/data_provenance.json\n")
cat("Raw files are in data/raw/ and are git-ignored.\n")
