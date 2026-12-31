<p align="center">
  <img src="Design/MacPulse-Icon.png" width="104" alt="MacPulse icon">
</p>
<h1 align="center">MacPulse</h1>
<p align="center">A native macOS menu bar monitor that explains what changed on your Mac.</p>
<p align="center">
  <a href="#quick-start">Quick start</a> ·
  <a href="Docs/Guide.md">Guide</a> ·
  <a href="Docs/Diagnostics.md">Diagnostics</a> ·
  <a href="CHANGELOG.md">Changelog</a>
</p>

![MacPulse Overview with a health score, nine resource cards and sidebar navigation](Design/Overview.png)

<p align="center"><sub>Dashboard · SwiftUI rendered on macOS with simulated readings</sub></p>

### From a glance to an explanation

- **Menu bar** — Pin the readings you care about. Open the Quick Panel for live CPU, memory, temperature, power and network activity.
- **Mac Health** — See how much headroom remains on a 0–100 scale. Open the score to see each deduction. A busy CPU during a build can be normal, even at 100%.
- **Diagnostics** — Look back over 24 hours, 7 days or 30 days. See when memory pressure, heat, battery drain or a drop in free space began, how far it went and whether it cleared.

![Five minutes of CPU and memory activity in dark mode](Design/History.png)

<p align="center"><sub>Recent history · Dashboard chart components with the same simulated readings</sub></p>

## Quick start

Use **macOS 14 or later** on Apple silicon with Xcode installed. Build `main` for the interface and diagnostics shown here. The [v1.0.0 binary](https://github.com/danya183521/MacPulse/releases/tag/v1.0.0) predates these updates, even though the app version number is unchanged.

```sh
git clone https://github.com/danya183521/MacPulse.git
cd MacPulse
MACPULSE_CONFIGURATION=Release ./Scripts/build.sh build
open build/Build/Products/Release/MacPulse.app
```

To install, quit MacPulse and drag the built app into **Applications**. The local build is ad-hoc signed and has no Apple notarization. Sensor availability varies by model. Intel hardware is unverified.

## Privacy

MacPulse works on your Mac without accounts or telemetry. The local timeline keeps up to 200 episode summaries for 30 days and excludes process names, file paths and command arguments. Clear it in **Diagnostics → Clear history**.

[Build and test notes](Docs/Guide.md#tests) · [Score model (RU)](Docs/MacHealthEngine.md) · [MIT license](LICENSE)
