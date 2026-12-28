import SwiftUI
import Charts

@MainActor final class DiagnosticJournal: ObservableObject {
    @Published private(set) var episodes: [DiagnosticEpisode] = []
    @Published private(set) var failed = false
    private let queue = DispatchQueue(label: "local.macpulse.diagnostics", qos: .utility)
    private let recorder: DiagnosticRecorder

    init(url: URL?) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        recorder = DiagnosticRecorder(url: url ?? support.appendingPathComponent("MacPulse/diagnostics-v1.json"))
        submit { $0.load() }
    }

    func record(_ sample: Snapshot, health: MacHealthSnapshot) {
        submit { $0.record(sample, health: health) }
    }

    func interrupt() { submit { $0.interrupt() } }
    func clear() { submit { $0.clear() } }

    private func submit(_ operation: @escaping @Sendable (DiagnosticRecorder) -> Void) {
        queue.async { [weak self, recorder] in
            operation(recorder)
            let events = recorder.history.episodes
            let failed = recorder.failed
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if self.episodes != events { self.episodes = events }
                if self.failed != failed { self.failed = failed }
            }
        }
    }
}

private func diagnosticText(_ key: String) -> String { L10n.text("diagnostics." + key) }

private extension DiagnosticKind {
    var title: String { diagnosticText(rawValue) }
    var symbol: String {
        switch self {
        case .memory: "memorychip"
        case .heat: "thermometer.high"
        case .batteryHeat: "thermometer.medium"
        case .drain: "battery.25percent"
        case .storage: "internaldrive"
        }
    }

    func reading(_ value: Double) -> String {
        switch self {
        case .storage: return String(format: "%.2f GB", locale: Locale.current, value)
        case .batteryHeat: return Metric.batteryTemperature.format(value)
        case .drain: return Metric.batteryPower.format(value)
        case .memory: return Snapshot(values: ["pressure": value]).pressureLabel
        case .heat: return Snapshot(values: ["thermalState": value]).thermalLabel
        }
    }
}

struct DiagnosticsView: View {
    @ObservedObject var journal: DiagnosticJournal
    @State private var days = 7
    @State private var confirmClear = false

    var body: some View {
        let now = Date()
        let cutoff = now.addingTimeInterval(-Double(days) * 86400)
        let events = DiagnosticHistory.visible(journal.episodes, days: days, now: now)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(L10n.text("page.Diagnostics")).font(.largeTitle.bold())
                    Spacer()
                    Button(diagnosticText("clear"), systemImage: "trash") { confirmClear = true }
                        .disabled(journal.episodes.isEmpty && !journal.failed)
                        .accessibilityIdentifier("diagnostics-clear")
                }
                Text(diagnosticText("subtitle")).foregroundStyle(.secondary)
                Picker(diagnosticText("range"), selection: $days) {
                    ForEach([1, 7, 30], id: \.self) { day in Text(diagnosticText("days.\(day)")).tag(day) }
                }.pickerStyle(.segmented).frame(maxWidth: 390)
                if journal.failed {
                    Label(diagnosticText("error"), systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                if events.isEmpty {
                    ContentUnavailableView(diagnosticText("empty"), systemImage: "clock.badge.checkmark",
                                           description: Text(diagnosticText("empty.detail"))).frame(minHeight: 240)
                } else {
                    Chart(events) { event in
                        RuleMark(xStart: .value("start", max(cutoff, event.start)),
                                 xEnd: .value("end", event.end), y: .value("kind", event.kind.title))
                            .lineStyle(StrokeStyle(lineWidth: 5, lineCap: .round))
                            .foregroundStyle(event.tint.opacity(0.5))
                        if event.peakDate >= cutoff {
                            PointMark(x: .value("peak", event.peakDate), y: .value("kind", event.kind.title))
                                .foregroundStyle(event.tint)
                        }
                    }
                    .chartXScale(domain: cutoff...now)
                    .chartYAxis { AxisMarks(position: .leading) }
                    .frame(height: 165)
                    .accessibilityLabel(diagnosticText("chart"))
                    Text(diagnosticText("chart")).font(.caption).foregroundStyle(.secondary)
                    ForEach(events) { event in EpisodeCard(event: event) }
                }
                Text(diagnosticText("privacy")).font(.caption).foregroundStyle(.secondary)
            }.padding(28)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .confirmationDialog(diagnosticText("confirm"), isPresented: $confirmClear, titleVisibility: .visible) {
            Button(diagnosticText("clear"), role: .destructive) { journal.clear() }
            Button(diagnosticText("cancel"), role: .cancel) {}
        }
    }
}

private extension DiagnosticEpisode {
    var tint: Color {
        switch state {
        case .active: HealthSeverity.elevated.tint
        case .recovered: HealthSeverity.excellent.tint
        case .interrupted: .secondary
        }
    }
}

private struct EpisodeCard: View {
    let event: DiagnosticEpisode

    private var stateSymbol: String {
        switch event.state {
        case .active: "waveform"
        case .recovered: "checkmark.circle"
        case .interrupted: "pause.circle"
        }
    }

    private var explanation: String {
        if event.kind == .heat, let load = event.peakLoad, load >= 80 { return "busyHeat" }
        if event.kind == .memory, let growth = event.swapGrowth, growth >= 0.5 { return "swap" }
        return event.kind.rawValue
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(event.kind.title, systemImage: event.kind.symbol).font(.headline)
                Spacer()
                Label(diagnosticText(event.state.rawValue), systemImage: stateSymbol)
                    .font(.subheadline.weight(.medium)).foregroundStyle(event.tint)
            }
            HStack {
                Text(event.start, format: .dateTime.day().month().hour().minute().second())
                Image(systemName: "arrow.right")
                Text(event.end, format: .dateTime.day().month().hour().minute().second())
                Spacer()
                Text(Duration.seconds(event.duration), format: .time(pattern: .hourMinuteSecond))
            }.font(.caption).foregroundStyle(.secondary).monospacedDigit()
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 124), spacing: 12)], alignment: .leading, spacing: 12) {
                if let before = event.before { metric("before", before) }
                metric("start", event.initial)
                metric(event.kind == .storage ? "minimum" : "peak", event.peak)
                metric("last", event.latest)
            }
            HStack {
                Text(diagnosticText("extreme"))
                Text(event.peakDate, format: .dateTime.day().month().hour().minute().second())
                if event.temperatureBased, let state = event.worstThermalState {
                    Text(DiagnosticKind.heat.reading(state))
                } else if let value = event.peakTemperature {
                    Text(diagnosticText("temp") + " " + Metric.cpuTemperature.format(value))
                }
                if let value = event.swapGrowth { Text(String(format: "Δ swap %+.2f GB", locale: Locale.current, value)) }
                if let value = event.chargeChange { Text(diagnosticText("charge") + String(format: " %+.1f", locale: Locale.current, value)) }
            }.font(.caption).foregroundStyle(.secondary)
            Divider()
            if event.kind == .storage, let prior = event.before {
                Text(String(format: "Δ %+.2f GB", locale: Locale.current, event.latest - prior))
                    .font(.caption).monospacedDigit()
            }
            let confidence: HealthConfidence = ["busyHeat", "swap", "drain"].contains(explanation) ? .medium : .low
            Text(diagnosticText("confidence") + " " + confidence.title).font(.caption).foregroundStyle(.secondary)
            Text(diagnosticText("why." + explanation))
            if explanation == "busyHeat" { Text("CPU/GPU · " + Metric.cpu.format(event.peakLoad)).font(.caption) }
            Label(diagnosticText("action." + event.kind.rawValue), systemImage: "lightbulb")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding(18).background(.background, in: RoundedRectangle(cornerRadius: 14))
    }

    private func metric(_ key: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(diagnosticText(key)).font(.caption).foregroundStyle(.secondary)
            Text(event.temperatureBased ? Metric.cpuTemperature.format(value) : event.kind.reading(value))
                .font(.title3.weight(.medium)).monospacedDigit()
                .foregroundStyle(key == "peak" || key == "minimum" ? event.tint : Color.primary)
        }.frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
