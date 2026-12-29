# Changelog

## Unreleased

These changes are available in [main](https://github.com/danya183521/MacPulse/tree/main). The published v1.0.0 archive is unchanged.

### Mac Health and monitoring · [#1](https://github.com/danya183521/MacPulse/pull/1)

- Explain the overall score with continuous deductions for resource constraints, elapsed time and available evidence. Separate ordinary heavy workloads from high-severity alerts.
- Restore custom temperature and storage thresholds and coordinate notifications with Health alerts.
- Reset observation windows across sleep and sampling gaps. Keep missing readings distinct from confirmed recovery and isolate process sampling from timer changes.

### Diagnostics · [#2](https://github.com/danya183521/MacPulse/pull/2)

- Review episodes of memory pressure, heat, battery drain and storage changes over 24 hours, 7 days or 30 days.
- Inspect peaks, duration, confidence and suggested actions. Clear the bounded local archive independently of preferences.

### Interface · [#3](https://github.com/danya183521/MacPulse/pull/3)

- Share a score dial across Overview, Mac Health and the Quick Panel. Group sidebar resources and show chart units and latest readings.
- Introduce the pulse meter icon, matching menu bar symbol and adaptive diagnostic cards.

## [v1.0.0](https://github.com/danya183521/MacPulse/releases/tag/v1.0.0)

First public release with menu bar monitoring, a dashboard, local charts, alerts and the original Health engine. [Original release notes](RELEASE_NOTES_v1.0.0.md)
