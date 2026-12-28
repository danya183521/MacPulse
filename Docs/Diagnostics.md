# Diagnostics

Open **Dashboard → Diagnostics**. Select 24 hours, 7 days or 30 days. These are rolling periods, including episodes that began earlier and overlap the selected period. The chart shows actual intervals, with dots at the first worst reading. The list is newest first. Each card shows the last confirmed observation time and elapsed duration, including any recovery confirmation period.

**Active** means recovery has not yet been observed. **Recovered** requires continuous normal readings. **Observation ended** means the monitor lost continuity. This includes sleep, restart, a timestamp mismatch, an unexpected clock change or missing essential evidence. The last observed time ends the event. Time asleep contributes nothing. Related events may overlap. The chart makes their timing visible without claiming one caused another.

## What counts as an episode

All rules consume existing validated samples and the matching Mac Health result. There is no additional sensor timer. Each type has at most one open episode. Pending samples are kept in memory. Durations use sample timestamps with the same uptime and gap checks as Mac Health.

| Signal | Start and confirmation | End |
| --- | --- | --- |
| Memory | macOS warning or critical for 15 s. Green pressure and swap growth alone do not qualify. | Normal for 30 s |
| System heat | Serious or critical immediately, or CPU/GPU at least 90°C for 45 s. Related heat readings share a card. | Nominal and triggering sensors below 78°C for 30 s |
| Battery heat | At least 40°C for 60 s | Below 38°C for 30 s |
| Discharge | The first elevated light-load reading is retained provisionally. Publish only after the calibrated Health engine confirms high drain. | Engine-confirmed recovery. Changing power source or losing evidence ends observation. |
| Storage | At least 5 decimal GB below the preceding 10-minute high, or below the Health reserve for 30 s. Below 5 GB remaining is immediate. | For initially low space, reach 120% of reserve. For a drop, return within 1 GB of the reference and above reserve. Hold for 30 s. |

Storage compares the monitored volume, not I/O throughput. A persistent decrease can remain active until space returns. The prior storage reading is the observed window high. A volume size change interrupts the comparison. For heat, the numeric series is the highest available CPU/GPU temperature when the episode started with sensor heat, otherwise the macOS thermal state. A separate maximum is context, not a claim about the same instant. Other readings use percent-point charge changes, signed decimal GB swap changes, discharge watts or pressure levels.

Confidence describes the explanation, not sensor accuracy. Coincident high CPU/GPU demand at a thermal peak, growing swap under pressure or a calibrated discharge anomaly support a moderate-confidence hypothesis. Other explanations are low-confidence. No process is blamed. These thresholds are product heuristics, not hardware safety specifications.

## Local data

The app writes a versioned JSON file in its Application Support directory under `MacPulse/diagnostics-v1.json` using atomic replacement on a serial utility queue. It stores episode IDs, times, type, state and selected numerical evidence. No process names, paths, arguments, network identifiers or raw sample stream are archived. At most 200 summaries are kept. Closed episodes expire after 30 days at load or while sampling. Open episodes are kept through the observation. Writes occur at episode transitions, interruption and approximately every minute while active. Abrupt exit can lose the latest unflushed interval. On restart, open entries become interrupted at the last saved sample.

**Clear history** deletes the whole diagnostics archive after confirmation, including active entries and pending evidence. Monitoring continues. An unreadable file is preserved and the UI warns that updates are in memory until explicitly cleared. This action does not change Health baselines, settings or alert cooldowns.

## Verification

Run `python3 Scripts/test-portable.py` for the portable engine, archive and regression scenarios. On an Apple Silicon Mac run `./Scripts/build.sh test` and `MACPULSE_CONFIGURATION=Release ./Scripts/build.sh build` in a separate checkout. The native test `testNativeDiagnosticsDashboard` hosts the Dashboard with Diagnostics selected and an isolated archive. Manually verify sidebar navigation, chart readability, EN/RU text, VoiceOver, date boundaries, clear/cancel, restart, sleep/wake and interrupted writes. Check CPU and file activity with Instruments while the dashboard is closed and while reviewing 200 episodes.
