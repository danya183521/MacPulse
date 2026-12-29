<p align="center">
  <img src="Design/MacPulse-Icon.png" width="128" height="128" alt="MacPulse icon">
</p>

<h1 align="center">MacPulse</h1>
<p align="center">A native menu bar monitor for Apple silicon Macs.<br>
See what is busy now, how much headroom remains and what changed while you were working.</p>
<p align="center">
  <a href="#build-and-install">Build and install</a> ·
  <a href="Docs/MacHealthEngine.md">Score model (RU)</a> ·
  <a href="Docs/Diagnostics.md">Diagnostics</a> ·
  <a href="CHANGELOG.md">Changelog</a>
</p>

> **Source update** · Build from `main` for the dynamic Health score, diagnostics timeline and refreshed interface. The [v1.0.0 download](https://github.com/danya183521/MacPulse/releases/tag/v1.0.0) predates these changes. Both builds currently display the same version number.

## Start with a question

| What do you want to know? | Where to look |
| --- | --- |
| Is the Mac busy right now? | Choose and reorder menu bar metrics. Open the Quick Panel for live readings and a shortcut to Mac Health. |
| Why did the score drop? | Open **Overview → Mac Health** for measured values, duration, deductions and suggested next steps. |
| What happened earlier? | Open **Diagnostics** and select 24 hours, 7 days or 30 days. Compare the start, peak and last observation of each episode. |
| Which apps are using resources? | Sort and filter the read-only **Processes** view by resource use. Process activity alone cannot establish what caused an episode. |

The dashboard covers CPU and GPU activity, memory pressure and swap, temperatures, battery and power, network throughput, storage and disk activity. English and Russian are available. You can configure thresholds for temperature, free space and low battery.

## How Mac Health works

The 0–100 score estimates current operating headroom. It cannot measure physical wear or predict hardware failure. Sustained CPU or GPU saturation can leave less room for other work. A busy compiler alone does not warrant a high-severity alert. High RAM use can also be normal when macOS reports green memory pressure.

For example, storage uses a reserve of 8% of volume capacity, bounded between 10 and 25 decimal GB. As free space falls below that reserve, the deduction grows continuously. On a 1,000 GB volume with all other signals healthy, the model gives these results.

| Free space | 25 GB | 19 GB | 10 GB | 5 GB | 1 GB |
| --- | ---: | ---: | ---: | ---: | ---: |
| Overall score | 100 | 97 | 84 | 69 | 44 |

Related readings share a deduction. Independent factors reduce the remaining score. If essential evidence disappears, the score shows **—** and known issues remain visible. See the [calibration tables and examples](Docs/MacHealthEngine.md).

## Reading the timeline

Diagnostics records sustained memory pressure, thermal events, battery drain and significant changes in free space. Each episode shows its duration, measured changes, possible explanation, confidence and a suggested action.

For example, if memory pressure rises during a build and the Mac sleeps before pressure returns to normal, the episode ends at the last observation. **Observation ended** means continuity was lost. **Recovered** requires sustained evidence of recovery. Overlapping episodes show timing alone. [See detection and recovery rules](Docs/Diagnostics.md).

## Privacy and storage

MacPulse runs locally without an account, backend or telemetry. The SwiftUI dashboard and menu bar share the same sampler. Live charts use bounded in-memory history. Sampling pauses during sleep.

Diagnostics keeps up to 200 summaries in `~/Library/Application Support/MacPulse/diagnostics-v1.json`. Closed episodes expire after 30 days. The archive excludes process names, file paths, command arguments and network identifiers. **Diagnostics → Clear history** clears the archive after confirmation and leaves preferences and Health baselines intact.

## Build and install

Use an Apple silicon Mac running macOS 14 or later with full Xcode and a macOS 14 or newer SDK. The project uses SwiftUI, AppKit, Charts and native sensor bridges. It has no third-party runtime dependencies.

```sh
git clone https://github.com/danya183521/MacPulse.git
cd MacPulse
MACPULSE_CONFIGURATION=Release ./Scripts/build.sh build
open build/Build/Products/Release/MacPulse.app
```

To install, quit MacPulse and drag the built app into **Applications** in Finder. If you have an older copy, back it up before replacing it. For development, open `MacPulse.xcodeproj`, select the **MacPulse** scheme and run on **My Mac**.

The default local build uses ad-hoc signing. It has no Developer ID signature or notarization. WidgetKit data sharing requires Apple Development signing and a matching App Group. Notifications and launch at login depend on macOS permissions.

## Tests

On an Apple silicon Mac with Xcode, run the native suite from the repository root.

```sh
./Scripts/build.sh test
```

This exercises the scoring model, episode persistence, sampling, status item and hosted SwiftUI views. For Linux with Swift 6.1 and Python 3, run `python3 Scripts/test-portable.py`. The portable runner substitutes the thermal-state enum and removes Apple UI bindings. It cannot validate hardware or render macOS views.

## Hardware limits

Sensor coverage depends on the model, macOS version and power state. Private IOReport and SMC interfaces may change. Neural Engine power is measured in watts and cannot establish utilization or identify a workload. Energy estimates may differ from wall power. Intel hardware has not been validated. Missing readings appear as unavailable.

## License

[MIT](LICENSE) · [Editable icon and export notes](Design/Icon.md)
