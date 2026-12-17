# Leveraged Portfolio Stress Testing

Ahmed Khubaib — MS in Quantitative Risk Analysis and Management, Georgia State University (expected May 2027); BSc (Hons) Management Science, LUMS

## Abstract

This repository studies LTCM-style leveraged convergence trading in two explicitly separated layers: a stylized Monte Carlo stress framework in which an Ornstein–Uhlenbeck spread process with widening jumps drives a leveraged balance sheet with margin maintenance, forced deleveraging, and liquidity haircuts; and a calibration of the spread dynamics to the ICE BofA US High Yield Index option-adjusted spread (FRED series `BAMLH0A0HYM2`, 1996–2026), with historical replays through the 2008, 2020, and 2022 spread paths. In the stylized grid, ruin risk is a cliff in leverage: under a +100bp widening shock, ruin probability rises from 1.1% at 15x to 23.5% at 20x and 86.1% at 25x, and a +75bp shock with frozen liquidity is more damaging than a larger shock with functioning markets. Calibration shows the stylized parameters resemble the calm 2023–2026 window rather than the long history: jump-adjusted full-history estimates (half-life 104 days, jump probability 0.0168/day, mean jump 42bp) imply a 3.8% ruin probability and 46.1% distress probability at 25x over an ordinary 60 days with no imposed shock, against 0.1% and 5.0% under the stylized parameters. Historical replays ruin 15x–30x leverage early in the 2008 and 2020 episodes, while the slow 2022 widening destroys 94% of equity at 25x without formal ruin. Only the spread process is calibrated; duration, carry, funding, margin, and liquidity parameters remain stylized throughout.

Financial risk management project studying LTCM-style leveraged convergence trading: how leverage, spread widening and liquidity withdrawal combine to deplete equity. The project has two layers, kept explicitly separate throughout:

1. **Stylized Monte Carlo stress framework** — a mean-reverting spread with widening jumps drives a leveraged balance sheet with margin maintenance, forced deleveraging and liquidity haircuts. All parameters are documented modeling assumptions.
2. **Calibration to public data and historical replays** — the spread dynamics are estimated from the ICE BofA US High Yield Index option-adjusted spread (FRED series `BAMLH0A0HYM2`, 1996–2026), the balance sheet is replayed through the actual 2008, 2020 and 2022 spread paths, and the headline Monte Carlo scenarios are rerun under calibrated dynamics. Only the spread process is calibrated; duration, carry, funding, margin and liquidity parameters remain stylized in every result below.

## Research question and contribution

Long-Term Capital Management's collapse showed that leverage transforms modest spread movements into existential losses, and that liquidity risk — the inability to exit or finance positions — is what makes the loss irreversible. This project models that mechanism quantitatively and then asks how the answers change when the spread process is estimated from three decades of observed credit spreads instead of assumed.

The contribution is to connect a transparent leverage-and-liquidity mechanism to observed spread dynamics without conflating the two: stylized scenarios, calibrated scenarios, and historical replays are reported side by side, data provenance and the post-April-2026 FRED distribution restriction are documented and validated, and the limits of high-yield spreads as a proxy for a hedged convergence book are stated as a first-order caveat.

## Historical context

LTCM operated at roughly 25:1 leverage (assets to equity) in 1998. When spreads widened sharply following the Russian debt default, the fund lost approximately $4.6 billion and was recapitalized in a Federal Reserve-brokered bailout by a consortium of banks. These are the well-established facts motivating the model; everything below is simulation and replay of a stylized balance sheet, not a reconstruction of LTCM's actual positions or losses.

## Model

- **Spread process** (`R/spread_process.R`): Ornstein–Uhlenbeck (OU) mean reversion plus positive widening jumps, simulated with the exact OU discretization `s[t+1] = theta + phi (s[t] - theta) + stationary_sd * sqrt(1 - phi^2) z[t]`, `phi = exp(-kappa)`. Jump sizes are drawn normal, truncated below at 5bp.
- **Leveraged portfolio** (`R/portfolio.R`): explicit balance sheet (assets, debt, equity). Daily asset return = carry − spread duration × spread change; debt accrues at the funding rate. Scheduled rebalancing toward target leverage every 5 days when drift exceeds 20%.
- **Margin calls**: if the equity ratio falls below the maintenance threshold (3%), assets are sold immediately to restore target leverage.
- **Liquidity risk**: forced sales execute at a haircut that grows with sale size relative to market depth and is multiplied up on jump/stress days (base exit haircut 20bp, capped at 15%).
- **Risk measures** (`R/risk_measures.R`): ruin probability (equity exhausted), distress probability (in the Monte Carlo results, terminal equity below half of initial; the historical-replay distress indicator, defined in that section, uses the minimum equity along the path), median terminal equity, VaR and Expected Shortfall of terminal equity returns at 95%/99%.

Stylized portfolio assumptions (unchanged in the calibrated layer): initial equity 100 (stylized $m), spread duration 3.5, funding rate 4%/yr, net convergence carry 75bp/yr, market depth $5bn/day, stress haircut multiplier 2.5.

| Spread parameter | Stylized | Calibrated, full history | Calibrated, post-2010 |
|---|---|---|---|
| Long-run mean theta (bp) | 100 | 410 | 379 |
| Kappa (per day) / half-life | 0.030 / 23d | 0.0067 / 104d | 0.0084 / 83d |
| Stationary SD (bp) | 25 | 67 | 56 |
| Daily innovation SD (bp) | 6.0 | 7.7 | 7.2 |
| Jump probability (per day) | 0.005 | 0.0168 | 0.0135 |
| Jump mean / SD (bp) | 30 / 15 | 42 / 21 | 41 / 19 |
| Starting spread | theta | theta | theta |

Calibrated values are the jump-adjusted estimates described below (`results/calibrated_params.json`). The level difference (theta 410bp vs 100bp) matters little for 60-day equity dynamics — what matters is innovation volatility, mean-reversion speed and jump intensity — but it is a reminder that the calibrated process describes high-yield credit beta, not a 100bp convergence basis (see Limitations).

## Data and provenance

**Series**: ICE BofA US High Yield Index Option-Adjusted Spread, FRED series `BAMLH0A0HYM2` (Ice Data Indices, LLC, via the Federal Reserve Bank of St. Louis), percent, daily close, not seasonally adjusted. Retrieved 15 December 2026 (US Eastern). Full record in `results/data_provenance.json`; raw files are cached in `data/raw/` and git-ignored — the index values are ICE property and are not redistributed in this repository.

**Access restriction that shapes the data work**: since April 2026, FRED distributes only a trailing three-year window of this ICE-licensed series ("Starting in April 2026, this series will only include 3 years of observations. For more data, go to the source."), whatever start date is requested. The official download obtained here (`fredgraph.csv?id=BAMLH0A0HYM2&cosd=1996-12-31&coed=2026-12-15`, after several endpoint timeouts) therefore contains only **784 observations, 2023-12-18 to 2026-12-14**, and no longer reaches the 2008 or 2020 episodes. The long history used for calibration and replays is an archived copy of the same FRED series preserved by a third-party market-indicators project (`raylia529/market-indicators-dashboard`) before the restriction and merged with the current FRED window by that project: **7,730 observations, 1996-12-31 to 2026-12-14**.

**Validation**: over the 773 dates where both files have observations, the archived history matches the official FRED download **exactly on every date** (maximum difference 0.0000bp). That validates the archive's recent segment and its alignment, but the pre-2023 segment remains a third-party archive of the FRED series rather than an ICE/FRED publication, and is labeled as such wherever it is used. Its headline values are consistent with the widely reported history of the series (peak 2,182bp on 2008-12-15; 1,087bp on 2020-03-23).

Sample summary (archived history, bp): mean 515, median 451, SD 253, minimum 241 (2007-06-01), maximum 2,182 (2008-12-15), latest 385 (2026-12-14). Sub-period means underline the regime shifts discussed below: 508bp in 1997–2007, 1,085bp in 2008–2009, 500bp in 2010–2019, 384bp in 2020–2026. Figure: `results/hy_oas_history.png` (SVG alongside).

**Access and licensing.** `scripts/download_data.R` fetches the official FRED window and the archived long history into `data/raw/` (git-ignored) and writes the provenance record to `results/data_provenance.json`. Index values are ICE Data Indices property, are not redistributed here, and only derived summary statistics, estimates, and figures are reported.

## Calibration methodology

**OU estimation** (`R/calibration.R`). The exact discretization of the OU process is an AR(1), `s[t] = theta(1 - phi) + phi s[t-1] + e[t]` with `phi = exp(-kappa)` and `sd(e) = stationary_sd * sqrt(1 - phi^2)`. Conditional maximum likelihood for the AR(1) is OLS, so kappa, theta and the stationary SD are recovered by that mapping, with delta-method standard errors from the regression covariance matrix. Observations are treated as equally spaced trading days.

**Jump estimation**. Widening jumps are defined as one-step OU residuals above **+25bp** — about five times the robust (MAD) residual SD of 5.2bp, and well above ordinary daily index noise. Jump frequency is the share of such days; jump size is the full residual on those days (diffusion plus jump, which slightly overstates the pure jump component when the simulator adds it on top of a diffusion draw).

**Jump-adjusted simulation parameters**. Bolting the estimated jumps onto the raw OU diffusion would double-count jump variance, because the raw innovation SD already contains it. The parameters used for Monte Carlo are therefore estimated by iterated two-step fitting: estimate the OU diffusion excluding jump days, re-detect jumps from the new residuals, repeat until the jump set is stable. Excluding one-sided outliers truncates the residual distribution and biases kappa up and theta down relative to the raw fit, so both layers are reported. A joint OU-plus-jump mixture likelihood was also tried and rejected: with fat-tailed, volatility-clustered innovations of both signs, the mixture component absorbs ordinary tail days (jump probability above 10% with a near-zero mean jump) instead of identifying rare widenings. The threshold definition is transparent about what it calls a jump.

### Estimates

Raw OU fit (all days) and jump-adjusted fit, by sample. Standard errors in parentheses.

| Sample | Fit | Kappa (SE) | Half-life | Theta, bp (SE) | Stationary SD, bp (SE) | Innovation SD, bp |
|---|---|---|---|---|---|---|
| Full archive 1996–2026 (7,729 transitions) | Raw | 0.00076 (0.00044) | 916d | 527 (146) | 249 (71) | 9.66 |
| | Jump-adjusted | 0.00667 (0.00038) | 104d | 410 (14) | 67 (2) | 7.74 |
| Post-2010 (4,379 transitions) | Raw | 0.00232 (0.00099) | 299d | 428 (58) | 129 (27) | 8.78 |
| | Jump-adjusted | 0.00838 (0.00083) | 83d | 379 (15) | 56 (3) | 7.16 |
| Official FRED window 2023–2026 (783 transitions) | Raw | 0.02085 (0.00784) | 33d | 308 (12) | 34 (6) | 6.92 |
| | Jump-adjusted | 0.03164 (0.00705) | 22d | 299 (7) | 25 (3) | 6.09 |

Jump statistics at the +25bp threshold (jump-adjusted residuals; raw-residual values are similar and in `results/jump_statistics.csv`):

| Sample | Jump days | Probability/day | Mean size | SD | Median | 90th pct | Max |
|---|---|---|---|---|---|---|---|
| Full archive | 130 / 7,729 | 0.0168 | 42.0bp | 21.3bp | 34.6bp | 66.4bp | 152bp |
| Post-2010 | 59 / 4,379 | 0.0135 | 40.9bp | 19.3bp | 35.2bp | 63.0bp | 110bp |
| Official window | 5 / 783 | 0.0064 | 39.6bp | 14.6bp | 38.1bp | 55.1bp | 60bp |

Threshold sensitivity (full sample, raw residuals): at +15bp there are 298 jump days (3.9%/day, mean 27bp); at +25bp, 104 (1.35%, mean 42bp); at +40bp, 34 (0.44%, mean 66bp); at +50bp, 24 (0.31%, mean 75bp). The qualitative picture — roughly one economically large widening day every one to two months, averaging 40bp or more — is not an artifact of the 25bp cut.

### What the estimates say

- **The level process is close to a unit root over long samples.** Full-sample raw kappa is 0.0008/day (half-life ~3.6 years) with a theta standard error of 146bp: a single OU mean does not describe 1996–2026, because the spread's typical level shifts across regimes (means of 508, 1,085, 500 and 384bp across the sub-periods above). Even post-2010, the raw half-life is ~300 days. The jump-adjusted fits mean-revert faster (half-lives 104 and 83 days), partly genuine (crisis widenings do retrace) and partly the one-sided-truncation bias noted above; the truth for simulation purposes is bracketed by the two layers, and both calibrated variants are carried through the Monte Carlo.
- **The recent calm regime looks like the stylized assumptions.** On the official 2023–2026 window the jump-adjusted estimates (kappa 0.032, stationary SD 25bp, jump probability 0.006/day) are close to the stylized parameters (0.030, 25bp, 0.005). The stylized model is, in effect, calibrated to a calm three years. The long history says that regime is not representative: daily innovation SD is 7.7bp rather than 6.0bp, jumps are about three times as frequent and 40% larger, and mean reversion is roughly four times slower.
- **Innovations are fat-tailed, clustered and smoothed.** Full-sample residuals have SD 9.7bp but MAD-based sigma of only 5.2bp, skewness 1.3 and excess kurtosis 27.6; 57% of raw jump days fall in 2008–2009 and 2020. Residuals also have lag-1 autocorrelation 0.24 (and 0.38 for absolute residuals), consistent with index pricing smoothing and volatility clustering that a constant-volatility OU-plus-jump process does not capture. Figure: `results/jump_residuals.png`.

## Historical episode replays

`R/historical_replay.R` runs the stylized balance sheet through the actual observed spread path for three widening episodes. Only the spread path is historical; duration (3.5), carry (75bp/yr), funding, margin and haircuts stay stylized, so a replay answers "what would this balance sheet have done if its spread had followed the high-yield index through that episode?" Days with widening above 25bp are stress-regime days for haircuts. Full detail in `results/episode_replay_summary.csv`; paths in `results/episode_replays.png`.

| Episode | Window (observations) | Spread start → peak (date) → end | Widening to peak | Max daily widening |
|---|---|---|---|---|
| 2008 GFC | 2008-09-01 to 2009-03-31 (150) | 836 → 2,182bp (2008-12-15) → 1,703bp | +1,346bp | +145bp |
| 2020 COVID | 2020-02-03 to 2020-03-31 (42) | 397 → 1,087bp (2020-03-23) → 877bp | +690bp | +107bp |
| 2022 tightening | 2022-01-03 to 2022-07-29 (150) | 311 → 587bp (2022-06-30) → 576bp | +276bp | +9bp |

Terminal equity (initial = 100) by leverage; **bold** = ruin (equity exhausted) during the episode:

| Episode | 5x | 10x | 15x | 20x | 25x | 30x |
|---|---|---|---|---|---|---|
| 2008 GFC | 9.2 | 0.0* | **ruin 2008-10-10** | **ruin 2008-10-06** | **ruin 2008-10-10** | **ruin 2008-10-03** |
| 2020 COVID | 29.0 | **ruin 2020-03-23** | **ruin 2020-03-09** | **ruin 2020-03-16** | **ruin 2020-03-09** | **ruin 2020-03-09** |
| 2022 tightening | 62.3 | 37.8 | 21.7 | 11.2 | 6.1 | 4.7 |

\* 2008 at 10x ends with equity 0.01 (minimum 0.004) — not formally ruined, economically wiped out. Maximum drawdowns: 95% at 5x in 2008, 81% at 5x in 2020, and 39%/64%/80%/90%/95%/96% at 5x–30x in 2022. Distress (equity at some point below 50) occurs at every leverage in 2008 and 2020, and at 10x and above in 2022.

Findings:

- **Crisis widenings exhaust equity at LTCM leverage under these mechanics, and ruin arrives early.** In 2008, 15x–30x are ruined by 3–10 October, when the spread had widened only to roughly 1,220–1,540bp — long before the December peak — because margin deleveraging into stress haircuts (14 forced sales and 23.5 of haircut losses per 100 of equity at 25x) crystallizes losses faster than the spread retraces. In 2020, 15x–30x are ruined on 9–16 March, two weeks before the spread peak.
- **Even 5x is badly damaged by crisis paths** (terminal equity 9.2 in 2008, 29.0 in 2020), because a +690 to +1,346bp widening at duration 3.5 is a 24–47% asset loss before leverage. The balance sheet here holds outright credit beta; a hedged convergence trade would have a smaller effective duration, which is precisely the proxy caveat in Limitations.
- **A slow widening causes cumulative damage without a single large jump.** The 2022 episode (+276bp over seven months, no daily widening above 9bp, no stress-regime days) ruins nobody, but still destroys 94% of equity at 25x through steady mark-to-market losses, rebalancing and 4 forced sales. Speed determines ruin; cumulative widening determines damage.
- **Carry does not rescue crisis paths.** As a sensitivity (`terminal_equity_spread_carry` in the CSV), setting net carry to the episode-start spread level (836/397/311bp instead of 75bp) raises 2022 terminal equity at 5x from 62.3 to 68.1 but leaves every crisis ruin unchanged.

## Calibrated vs stylized Monte Carlo

Headline scenarios rerun under the three spread parameter sets: 10,000 paths, 60 days, deterministic shock on day 10, common seeds across parameter sets, identical portfolio mechanics. Jump parameters are held at each set's baseline for every shock size — unlike the original scenario grid below, which also raises jump intensity with shock severity — so stylized ruin here is slightly lower than in that grid at the same shock (e.g. severe widening at 15x: 0.08% here vs 1.1% there). Full table in `results/calibrated_vs_stylized.csv`; figure `results/calibrated_ruin_comparison.png`.

**Ruin probability by leverage**

| Scenario | Parameter set | 5x | 10x | 15x | 20x | 25x | 30x |
|---|---|---|---|---|---|---|---|
| Base (no shock) | Stylized | 0.000 | 0.000 | 0.000 | 0.000 | 0.001 | 0.004 |
| | Calibrated full | 0.000 | 0.000 | 0.000 | 0.006 | 0.038 | 0.096 |
| | Calibrated post-2010 | 0.000 | 0.000 | 0.000 | 0.002 | 0.022 | 0.062 |
| Moderate (+50bp) | Stylized | 0.000 | 0.000 | 0.000 | 0.000 | 0.007 | 0.030 |
| | Calibrated full | 0.000 | 0.000 | 0.001 | 0.010 | 0.053 | 0.122 |
| | Calibrated post-2010 | 0.000 | 0.000 | 0.000 | 0.005 | 0.036 | 0.092 |
| Severe (+100bp) | Stylized | 0.000 | 0.000 | 0.001 | 0.206 | 0.862 | 0.991 |
| | Calibrated full | 0.000 | 0.000 | 0.018 | 0.285 | 0.800 | 0.962 |
| | Calibrated post-2010 | 0.000 | 0.000 | 0.013 | 0.267 | 0.815 | 0.971 |

**Median terminal equity, base scenario** (initial = 100): stylized 101.2 / 101.3 / 100.0 / 96.6 / 91.0 / 83.6 at 5x–30x; calibrated full 96.0 / 89.4 / 80.7 / 68.9 / 54.3 / 42.9; calibrated post-2010 97.7 / 93.2 / 86.5 / 77.2 / 65.1 / 54.8. Base-scenario distress probability at 25x is 5.0% stylized vs 46.1% calibrated full (35.9% post-2010).

Interpretation:

- **Calibration shifts ruin risk to lower leverage and makes the base scenario materially risky.** Under long-history dynamics, a 25x fund has a 3.8% ruin probability and a 46% distress probability over an ordinary 60 days with no imposed shock — versus 0.1% and 5.0% stylized — and median equity nearly halves. At 20x, base ruin is 0.6% calibrated vs 0.0% stylized. The stylized parameters describe the recent calm window; the long history contains crisis regimes that a 60-day window can draw at any time, which is exactly the LTCM lesson.
- **Under a large imposed shock the ordering partly reverses at the top end.** With +100bp imposed, calibrated ruin at 25x/30x (80.0%/96.2%) is slightly *below* stylized (86.2%/99.1%), while remaining higher at 15x/20x (1.8%/28.5% vs 0.1%/20.6%). Once the shock alone destroys ~88% of 25x equity, survival depends on the pre-shock buffer and the post-shock path; the calibrated process's higher dispersion creates more paths that had tightened before day 10 or retrace afterwards, even though its median outcome is worse (median terminal equity at 20x: 8.5 calibrated vs 20.6 stylized) and distress is higher at every leverage. Ruin probability alone saturates at high leverage — median equity and distress discriminate better there, as in the stylized results.
- **Post-2010 calibration sits between the two**, as expected: the sample excludes 2008 but includes 2020 and 2022. The spread between the three parameter sets is itself the appropriate uncertainty statement about regime choice; no single set is "the" calibrated truth.

## Stylized scenario results (original grid)

From `scripts/run_stress_tests.R` (10,000 paths per cell, 60 days, initial equity 100). Scenarios: base, moderate (+50bp), severe (+100bp) and extreme (+150bp) widening shocks on day 10 with elevated jump intensity, plus a liquidity freeze (+75bp with 6x haircut multiplier, reduced market depth, tighter margin). Sensitivity grid over leverage × shock size (0–200bp) in `results/sensitivity_ruin_probability.csv`.

**Ruin probability by scenario and leverage**

| Scenario | 5x | 10x | 15x | 20x | 25x | 30x |
|---|---|---|---|---|---|---|
| Base | 0.000 | 0.000 | 0.000 | 0.000 | 0.001 | 0.004 |
| Moderate widening (+50bp) | 0.000 | 0.000 | 0.000 | 0.001 | 0.008 | 0.040 |
| Severe widening (+100bp) | 0.000 | 0.000 | 0.011 | 0.235 | 0.861 | 0.989 |
| Extreme widening (+150bp) | 0.000 | 0.002 | 0.263 | 0.991 | 1.000 | 1.000 |
| Liquidity freeze (+75bp) | 0.000 | 0.000 | 0.100 | 0.847 | 0.989 | 0.999 |

Key findings from the stylized model:

- **Ruin risk is a cliff, not a slope.** Under severe widening, ruin probability goes from 1.1% at 15x to 23.5% at 20x to 86.1% at 25x. The leverage that looks safe in the base scenario (0.1% ruin at 25x) is the leverage that fails when spreads gap.
- **Liquidity withdrawal is as dangerous as the shock itself.** A +75bp shock with frozen liquidity (ruin 84.7% at 20x, 98.9% at 25x) is substantially more damaging than a larger +100bp shock with functioning markets at the same leverage, because forced sales execute at deep haircuts into a thin market.
- **Median equity erodes even without ruin.** In the base scenario, median terminal equity falls from 101.3 at 10x to 91.0 at 25x and 83.6 at 30x: variance drag, rebalancing costs and haircut losses outweigh the convergence carry at high leverage.
- **Tail measures saturate.** At 25x in the base scenario, 95% VaR is a 49.9% equity loss and 95% Expected Shortfall is 63.1%; under moderate widening, 99% VaR reaches 98.2% of equity. Once leverage is high enough, VaR/ES stop discriminating — ruin probability is the informative measure.
- **Sensitivity grid**: at 25x, ruin probability rises from 0.6% (50bp shock) to 28.1% (75bp) to 86.2% (100bp). At 10x, even a 200bp shock produces only 0.1% ruin — the same trade at lower leverage is robust to shocks that are fatal at 25x.

Figures: `results/equity_depletion_paths.png`, `results/ruin_probability_by_leverage.png`, `results/sensitivity_heatmap.png`, `results/terminal_equity_distribution.png` (SVG versions alongside). Full tables in `results/scenario_summary.csv` and `results/summary.json`.

![ICE BofA US High Yield option-adjusted spread history](results/hy_oas_history.png)

![Ruin probability by leverage and scenario](results/ruin_probability_by_leverage.png)

## Repository structure

```
R/spread_process.R        OU + jump spread simulation (stylized defaults)
R/portfolio.R             leveraged balance sheet, margin, liquidity haircuts
R/risk_measures.R         ruin/distress, VaR/ES summaries
R/stress_scenarios.R      stylized scenarios and sensitivity grid
R/calibration.R           data loading/validation, OU estimation, jump
                          detection, jump-adjusted calibration, parameter IO
R/historical_replay.R     episode definitions, extraction, replay, drawdown
scripts/download_data.R   downloads both data files, writes provenance
scripts/run_stress_tests.R  stylized grid, sensitivity, figures
scripts/run_calibration.R   estimation, replays, calibrated comparison, figures
tests/test_stress_framework.R  40 checks with downloaded data (36 without)
results/                  tables (CSV/JSON), figures (PNG + SVG), session info
data/raw/                 downloaded series (git-ignored, not redistributed)
```

## Reproducibility

```bash
Rscript tests/test_stress_framework.R   # 40 checks with data/raw/ present
                                        # (36 without); real-data checks run if
                                        # data/raw/ is present, else skipped
Rscript scripts/run_stress_tests.R      # stylized grid, writes results/
Rscript scripts/download_data.R         # fetch BAMLH0A0HYM2 (official window
                                        # + archived long history) to data/raw/
Rscript scripts/run_calibration.R       # calibration, replays, comparison
```

Requires R (results generated with R 4.3.3) with the `jsonlite` package; everything else is base R (base graphics only). Seeds are fixed (20261214 stylized, 20261215 calibration) for reproducibility; session information is written to `results/session_info.txt` and `results/session_info_calibration.txt`. The test suite covers, among other things: OU stationary-variance and parameter recovery from simulated data with known parameters, jump detection and calibration on planted jumps, episode extraction date ranges (synthetic and, when data is present, real), zero-leverage equity preservation in simulation and replay, margin/liquidity mechanics, ruin monotonicity in leverage under common random numbers, VaR/ES ordering, and calibrated-parameter file round-trip.

Environment and seeds: results were generated with R 4.3.3 (see `results/session_info.txt` and `results/session_info_calibration.txt`); the only package dependency is `jsonlite` (see `DESCRIPTION`), and everything else is base R. Seeds are fixed (20261214 for the stylized grid, 20261215 for calibration), so rerunning the commands above from the repository root regenerates the tables and figures, subject to the downloaded series in `data/raw/`.

## Status

Repository reconstruction in progress. The stylized framework was rebuilt from the documented methodology of the original financial risk management project and is labeled as a reconstructed implementation; the calibration, historical replays and calibrated comparison are a subsequent extension using public data, identified as such rather than part of the original project. All results are from this code, run as documented. The original model documentation is still being recovered; the reconstruction and the public-data extension are labeled separately throughout.

## Limitations

- **High-yield OAS is a proxy, not the trade.** LTCM-style convergence trades are (in principle) hedged basis positions with a small spread and partial insulation from outright credit beta; the HY index is unhedged below-investment-grade credit with theta ~410bp and crisis widenings of 690–1,346bp. Calibrated and replay results therefore describe a leveraged holder of credit beta with duration 3.5, and overstate the spread risk of a genuinely hedged convergence book — while arguably understating its basis, crowding and funding risks, which the index does not contain at all. The comparison is informative about dynamics (volatility, jump frequency, mean-reversion speed across regimes), not a literal LTCM calibration.
- **Nonstationarity / regime dependence.** A single OU mean fits the long sample poorly (raw half-life ~916 days, theta SE 146bp); estimates differ materially by sample (full vs post-2010 vs 2023–2026), and the jump-adjusted fit's faster mean reversion partly reflects one-sided truncation bias. Results are reported for multiple parameter sets for this reason; none should be read as a stable structural parameter.
- **Single factor, constant duration.** No convexity, no correlation breakdown across multiple trades, no endogenous price impact of the fund's own sales on the spread itself (haircuts capture exit cost only) — the 1998 contagion channel is absent.
- **Innovation distribution.** Constant-volatility Gaussian diffusion plus positive-only jumps ignores volatility clustering (absolute-residual autocorrelation 0.38), tightening jumps, and index smoothing (residual autocorrelation 0.24). Jump size measured as the full residual slightly overstates the pure jump component in simulation.
- **Stylized financing and liquidity.** Margin is a single equity-ratio threshold; real repo financing has per-asset haircuts, tenor and counterparty discretion. The haircut function is a reduced form, not a market-microstructure model, and it drives the severe scenarios. Carry in replays is the stylized 75bp convergence premium, not the index spread; the spread-carry sensitivity shows this does not change crisis conclusions.
- **Data provenance.** Pre-2023 values come from a third-party archive of the FRED series, validated exactly against the official download only over the 2023–2026 overlap. If ICE/FRED access terms change, `scripts/download_data.R` documents exactly what was fetched and from where.
- **Ruin definition.** Ruin is equity exhaustion within the horizon; a fund can be economically dead (forced wind-down, redemptions, margin terms withdrawn) well before that point — distress probability and maximum drawdown partially capture this, and several "surviving" replays above are economic wipeouts.

## Future improvements

- Endogenous spread impact: forced sales widen the spread, feeding back into other holders' margin calls (the 1998 contagion channel).
- Regime-switching or GARCH-filtered spread dynamics, estimated jointly with jumps, to replace the threshold two-step calibration.
- Multi-trade portfolio with correlation regime switching, and a hedged-basis spread series (e.g. swap spreads) as a closer convergence-trade proxy than HY OAS.
- Comparison with post-2008 leveraged fund failures and modern margin regimes.

## References

- Brunnermeier, M. K., and Pedersen, L. H. (2009). Market liquidity and funding liquidity. *Review of Financial Studies*, 22(6), 2201–2238.
- Ice Data Indices, LLC. ICE BofA US High Yield Index Option-Adjusted Spread [BAMLH0A0HYM2], retrieved from FRED, Federal Reserve Bank of St. Louis. See `results/data_provenance.json` for retrieval details and the archived-history validation.
- Lowenstein, R. (2000). *When Genius Failed: The Rise and Fall of Long-Term Capital Management*. Random House.
- Uhlenbeck, G. E., and Ornstein, L. S. (1930). On the theory of the Brownian motion. *Physical Review*, 36(5), 823–841.
- Vasicek, O. (1977). An equilibrium characterization of the term structure. *Journal of Financial Economics*, 5(2), 177–188.

## Citation

If you use this work, please cite it as:

> Khubaib, A. (2026). *Leveraged Portfolio Stress Testing* (Version 0.1.0) [Software]. Reconstructed implementation; see the status and limitations sections above for data provenance and scope.

```bibtex
@misc{khubaib2026leveragedstresstesting,
  author  = {Khubaib, Ahmed},
  title   = {Leveraged Portfolio Stress Testing},
  year    = {2026},
  version = {0.1.0},
  note    = {Reconstructed implementation; see README for data provenance and scope}
}
```

Machine-readable citation metadata are in [`CITATION.cff`](CITATION.cff).

## Author

Ahmed Khubaib — MS in Quantitative Risk Analysis and Management, Georgia State University (expected May 2027); BSc (Hons) Management Science, LUMS
