import AppKit
import Combine
import WidgetKit

// Единственная очередь опрашивает датчики; SwiftUI получает готовые снимки.
final class SensorWorker: @unchecked Sendable {
    private var native: MPNativeSensors?
    private var lastStart: Snapshot?
    func reset() {
        native?.resetBaselines()
        lastStart = nil
    }
    func sample() -> Snapshot {
        if native == nil { native = MPNativeSensors() }
        let start = Snapshot(values: ["uptime": ProcessInfo.processInfo.systemUptime])
        if let lastStart, !start.follows(lastStart) { reset() }
        lastStart = start
        let raw = native!.sample()
        var snapshot = Snapshot(date: start.date)
        for (key, value) in raw {
            if let n = value as? NSNumber { snapshot.values[key] = n.doubleValue }
            if let s = value as? String { snapshot.info[key] = s }
        }
        snapshot.cores = (raw["cores"] as? [NSNumber])?.map(\.doubleValue) ?? []
        snapshot.sensors = raw["sensors"] as? [String: Double] ?? [:]
        snapshot.energyChannels = raw["energyChannels"] as? [String: Double] ?? [:]
        snapshot.volumes = (raw["volumes"] as? [[String: Any]] ?? []).compactMap { item in
            guard let name = item["name"] as? String,
                  let total = (item["total"] as? NSNumber)?.doubleValue,
                  let free = (item["available"] as? NSNumber)?.doubleValue,
                  total > 0, total < Double(Int64.max), (0...total).contains(free) else { return nil }
            return Volume(name: name, total: total, available: free)
        }
        return snapshot.validated
    }
}

@MainActor final class SamplingEngine: ObservableObject {
    @Published private(set) var snapshot = Snapshot()
    @Published private(set) var history = HistoryStore()
    @Published private(set) var healthSnapshot = MacHealthSnapshot.initial
    @Published private(set) var healthHistory: [HealthHistoryPoint] = []
    @Published private(set) var widgetStatus = L10n.text("Waiting for first snapshot")
    @Published private(set) var samplingMilliseconds = 0.0
    @Published private(set) var paused = false
    let batteryIntelligence = BatteryIntelligence()
    let aneIntelligence = ANEIntelligence()
    let alerts = AlertEngine()
    let journal: DiagnosticJournal
    private let healthEngine: MacHealthEngine
    private weak var processMonitor: ProcessMonitor?
    private let worker = SensorWorker()
    private let widgetQueue = DispatchQueue(label: "local.macpulse.widget", qos: .utility)
    private let queue = DispatchQueue(label: "local.macpulse.sampling", qos: .utility)
    private var session = SamplingSession()
    private var lastSample: Snapshot?
    private var stopped = false
    private var timer: DispatchSourceTimer?
    private var subscriptions = Set<AnyCancellable>()
    private var observers: [NSObjectProtocol] = []
    private var lastWidgetWrite = Date.distantPast
    private var lastWidgetReload = Date.distantPast
    private let preferences: Preferences
    init(preferences: Preferences, processMonitor: ProcessMonitor? = nil, healthDefaults: UserDefaults? = .standard, diagnosticURL: URL? = nil) {
        journal = DiagnosticJournal(url: diagnosticURL)
        self.preferences = preferences
        self.processMonitor = processMonitor
        self.healthEngine = MacHealthEngine(defaults: healthDefaults)
        preferences.$interval.removeDuplicates().sink { [weak self] rate in self?.start(rate) }.store(in: &subscriptions)
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.stopForSleep() } })
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.wake() } })
    }
    func shutdown() {
        stopped = true
        stopForSleep()
        subscriptions.removeAll()
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observers.removeAll()
    }
    private func clearObservations() {
        journal.interrupt()
        lastSample = nil
        snapshot = Snapshot()
        history = HistoryStore()
        healthEngine.resetSession()
        healthHistory = []
        healthSnapshot = .initial
        alerts.resetConditions()
        batteryIntelligence.resetSession()
        aneIntelligence.resetSession()
        widgetStatus = L10n.text(WidgetSnapshot.isConfigured ? "Waiting for first snapshot" : "Developer signing required for shared widget data")
        lastWidgetWrite = .distantPast
        lastWidgetReload = .distantPast
    }

    private func stopForSleep() {
        paused = true
        session.invalidate()
        timer?.cancel()
        timer = nil
        processMonitor?.setSuspended(true)
        queue.async { [worker] in worker.reset() }
        clearObservations()
    }

    private func wake() {
        guard !stopped else { return }
        if !paused { stopForSleep() }
        paused = false
        processMonitor?.setSuspended(false)
        start(preferences.interval)
    }

    private func start(_ interval: Double) {
        guard !paused, !stopped else { return }
        session.invalidate()
        let token = session.generation
        timer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(100))
        timer.setEventHandler { [weak self, worker] in
            let start = ProcessInfo.processInfo.systemUptime
            let snapshot = autoreleasepool { worker.sample() }
            let elapsed = (ProcessInfo.processInfo.systemUptime-start)*1000
            Task { @MainActor [weak self] in
                guard let self, elapsed <= Snapshot.maxGap * 1000,
                      self.session.accepts(token, date: snapshot.date, last: nil) else { return }
                self.receive(snapshot, duration: elapsed)
            }
        }
        self.timer = timer
        timer.resume()
    }
    private func receive(_ value: Snapshot, duration: Double) {
        if let uptime = value.values["uptime"], let previous = lastSample?.values["uptime"],
           uptime <= previous { return }
        if let lastSample, !value.follows(lastSample) {
            clearObservations()
            processMonitor?.setSuspended(true)
            processMonitor?.setSuspended(false)
        }
        lastSample = value
        batteryIntelligence.ingest(value)
        aneIntelligence.ingest(value)
        var enriched = value
        if let remaining = batteryIntelligence.estimatedRemainingHours { enriched.values[Metric.estimatedRemaining.rawValue] = remaining }
        snapshot = enriched
        samplingMilliseconds = duration
        history.append(enriched)
        healthSnapshot = healthEngine.evaluate(enriched, processes: processMonitor?.freshRecords(at: value.date) ?? [])
        healthHistory = healthEngine.history
        journal.record(enriched, health: healthSnapshot)
        alerts.evaluate(enriched, health: healthSnapshot, preferences: preferences)
        if enriched.date.timeIntervalSince(lastWidgetWrite) >= 60 {
            let widget = WidgetSnapshot(date: enriched.date, cpu: enriched[.cpu], memory: enriched[.memory], battery: enriched[.battery], temperature: enriched[.cpuTemperature])
            lastWidgetWrite = enriched.date
            if WidgetSnapshot.isConfigured {
                let token = session.generation
                widgetQueue.async { [weak self] in
                    let failure: String?
                    do { try widget.write(); failure = nil }
                    catch { failure = L10n.format("Shared container: %@", error.localizedDescription) }
                    Task { @MainActor [weak self] in
                        guard let self, self.session.generation == token else { return }
                        self.widgetStatus = failure ?? L10n.text("Shared snapshot updated")
                        if failure == nil,
                           widget.date.timeIntervalSince(self.lastWidgetReload) >= 900 {
                            WidgetCenter.shared.reloadTimelines(ofKind: "MacPulseWidget")
                            self.lastWidgetReload = widget.date
                        }
                    }
                }
            } else { widgetStatus = L10n.text("Developer signing required for shared widget data") }
        }
    }
    var menuText: String {
        let items = preferences.menu
        var result: [String] = []
        for metric in items {
            let text = metric == .health
                ? "HLTH \(healthSnapshot.scoreText)"
                : [metric.menuPrefix, metric.format(snapshot[metric], compact: true)].filter { !$0.isEmpty }.joined(separator: " ")
            let candidate = (result + [text]).joined(separator: "  ")
            let width = (candidate as NSString).size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)]).width
            if width > 310 { break }
            result.append(text)
        }
        if result.count < items.count { result.append("+\(items.count-result.count)") }
        return result.joined(separator: "  ")
    }
}
