# Leveraged Portfolio Stress Testing

Financial risk management project studying LTCM-style leveraged convergence trading: how leverage, spread widening and liquidity withdrawal combine to deplete equity, modeled with Monte Carlo simulation and stress scenarios.

## Problem

Long-Term Capital Management's collapse showed that leverage transforms modest spread movements into existential losses, and that liquidity risk — the inability to exit or finance positions — is what makes the loss irreversible. This project models that mechanism quantitatively: a mean-reverting credit spread with widening jumps drives a leveraged balance sheet with margin maintenance, forced deleveraging and liquidity haircuts.

## Historical context

LTCM operated at roughly 25:1 leverage (assets to equity) in 1998. When spreads widened sharply following the Russian debt default, the fund lost approximately $4.6 billion and was recapitalized in a Federal Reserve-brokered bailout by a consortium of banks. These are the well-established facts motivating the model; everything below is a stylized simulation, not a reconstruction of LTCM's actual positions or losses.

## Methodology

- **Spread process** (`R/spread_process.R`): Ornstein-Uhlenbeck mean reversion (long-run mean 100bp, stationary SD 25bp, daily mean-reversion speed 0.03) plus positive widening jumps. Exact OU discretisation.
- **Leveraged portfolio** (`R/portfolio.R`): explicit balance sheet (assets, debt, equity). Asset return = carry − spread duration × spread change; debt accrues at the funding rate. Scheduled rebalancing toward target leverage every 5 days when drift exceeds 20%.
- **Margin calls**: if the equity ratio falls below the maintenance threshold (3%), assets are sold immediately to restore target leverage.
- **Liquidity risk**: forced sales execute at a haircut that grows with sale size relative to market depth and is multiplied up on jump/stress days.
- **Scenarios** (`R/stress_scenarios.R`): base, moderate (+50bp), severe (+100bp) and extreme (+150bp) widening shocks on day 10 with elevated jump intensity, plus a liquidity-freeze scenario (+75bp with 6x haircut multiplier, reduced market depth, tighter margin). Leverage grid 5x–30x, 10,000 paths, 60-day horizon, common random numbers across leverage levels.
- **Risk measures** (`R/risk_measures.R`): ruin probability (equity exhausted), distress probability (equity halved), median terminal equity, VaR and Expected Shortfall of terminal equity returns at 95%/99%.
- **Sensitivity analysis**: ruin probability over leverage × deterministic shock size (0–200bp).

All parameters are stylized modelling assumptions, chosen to be economically plausible and documented in the code — they are not estimated from LTCM or market data. Key assumptions: initial equity 100 (stylized $m), spread duration 3.5, funding rate 4%/yr, net convergence carry 75bp/yr, market depth $5bn/day, base exit haircut 20bp rising with sale size (capped at 15%).

## How to run

```bash
Rscript tests/test_stress_framework.R   # 19 deterministic tests
Rscript scripts/run_stress_tests.R      # full grid, writes results/
```

Requires R with the `jsonlite` package; everything else is base R. Seed is fixed (20261214) for reproducibility; session information is written to `results/session_info.txt`.

## Results

From the run in `results/` (10,000 paths per cell, 60 days, initial equity 100):

**Ruin probability by scenario and leverage**

| Scenario | 5x | 10x | 15x | 20x | 25x | 30x |
|---|---|---|---|---|---|---|
| Base | 0.000 | 0.000 | 0.000 | 0.000 | 0.001 | 0.004 |
| Moderate widening (+50bp) | 0.000 | 0.000 | 0.000 | 0.001 | 0.008 | 0.040 |
| Severe widening (+100bp) | 0.000 | 0.000 | 0.011 | 0.235 | 0.861 | 0.989 |
| Extreme widening (+150bp) | 0.000 | 0.002 | 0.263 | 0.991 | 1.000 | 1.000 |
| Liquidity freeze (+75bp) | 0.000 | 0.000 | 0.100 | 0.847 | 0.989 | 0.999 |

Key findings from the model:

- **Ruin risk is a cliff, not a slope.** Under severe widening, ruin probability goes from 1.1% at 15x to 23.5% at 20x to 86.1% at 25x. The leverage that looks safe in the base scenario (0.1% ruin at 25x) is the leverage that fails when spreads gap.
- **Liquidity withdrawal is as dangerous as the shock itself.** A +75bp shock with frozen liquidity (ruin 84.7% at 20x, 98.9% at 25x) is far deadlier than a larger +100bp shock with functioning markets at the same leverage, because forced sales execute at deep haircuts into a thin market.
- **Median equity erodes even without ruin.** In the base scenario, median terminal equity falls from 101.3 at 10x to 91.0 at 25x and 83.6 at 30x: variance drag, rebalancing costs and haircut losses (mean cumulative haircut/transaction losses of 5.2 at 25x, 10.1 at 30x, per 100 of initial equity) outweigh the convergence carry at high leverage.
- **Tail measures saturate.** At 25x in the base scenario, 95% VaR is a 49.9% equity loss and 95% Expected Shortfall is 63.1%; under moderate widening, 99% VaR reaches 98.2% of equity. Once leverage is high enough, VaR/ES stop discriminating — ruin probability is the informative measure.
- **Sensitivity grid** (`results/sensitivity_ruin_probability.csv`): at 25x, ruin probability rises from 0.6% (50bp shock) to 28.1% (75bp) to 86.2% (100bp). At 10x, even a 200bp shock produces only 0.1% ruin — the same trade at lower leverage is robust to shocks that are fatal at 25x.

Figures: `results/equity_depletion_paths.png`, `results/ruin_probability_by_leverage.png`, `results/sensitivity_heatmap.png`, `results/terminal_equity_distribution.png` (SVG versions alongside). Full tables in `results/scenario_summary.csv` and `results/summary.json`.

## Status

Repository reconstruction in progress. The implementation above was rebuilt from the documented methodology of the original financial risk management project and is labeled as a reconstructed implementation; results are from this code, run as documented. The original model, its limitations and instructor feedback are being recovered and will be retained as submitted when available. Any improved model will be identified as a subsequent extension rather than part of the original submission.

## Limitations

- Stylized spread dynamics and parameters; real convergence trades involve basis, funding, counterparty and crowding risks beyond the model. Parameters are assumed, not estimated.
- Single spread factor and constant spread duration; no convexity, no correlation breakdown across multiple trades, no endogenous price impact of the fund's own sales on the spread itself (haircuts capture exit cost only).
- Liquidity assumptions drive the severe scenarios and require explicit justification; the haircut function is a reduced form, not a market-microstructure model.
- Margin terms are simplified to a single equity-ratio threshold; real repo financing has haircuts per asset, tenor and counterparty discretion.
- Ruin is defined as equity exhaustion within 60 days; a fund can be economically dead (forced wind-down, investor redemptions) well before that point — the distress probability partially captures this.

## Future Improvements

- Endogenous spread impact: forced sales widen the spread, feeding back into other holders' margin calls (the 1998 contagion channel).
- Multi-trade portfolio with correlation regime switching.
- Comparison with post-2008 leveraged fund failures and modern margin regimes.
