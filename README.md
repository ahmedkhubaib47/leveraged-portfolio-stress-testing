# Leveraged Portfolio Stress Testing

Financial risk management project studying LTCM-style leveraged convergence trading: how leverage, spread widening and liquidity withdrawal combine to deplete equity, modeled with Monte Carlo simulation and stress scenarios.

## Problem

Long-Term Capital Management's collapse showed that leverage transforms modest spread movements into existential losses, and that liquidity risk — the inability to exit or finance positions — is what makes the loss irreversible. This project models that mechanism quantitatively.

## Methodology

- Credit spread modeling
- Leverage scenarios
- Monte Carlo simulation
- Portfolio rebalancing
- Liquidity risk and financing constraints
- Default probability estimation
- Stress testing and equity depletion analysis
- Sensitivity analysis
- Value at Risk and Expected Shortfall extensions

## Status

Repository reconstruction in progress. The original model, its limitations and instructor feedback are being recovered and will be retained as submitted. Any improved model will be identified as a subsequent extension rather than part of the original submission. Verified results will be published once checked against the originals.

## Limitations

- Stylized spread dynamics; real convergence trades involve basis, funding and counterparty risks beyond the model.
- Liquidity assumptions drive the severe scenarios and require explicit justification.

## Future Improvements

- Endogenous margin calls and forced liquidation dynamics
- Comparison with post-2008 leveraged fund failures
