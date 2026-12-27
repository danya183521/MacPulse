import Foundation

enum HealthCategory: String, CaseIterable, Codable, Identifiable {
    case compute
    case memory
    case thermals
    case battery
    case storage

    var id: String { rawValue }
    var title: String { L10n.text("health.category.\(rawValue)") }
    var symbol: String {
        switch self {
        case .compute: "cpu"
        case .memory: "memorychip"
        case .thermals: "thermometer.medium"
        case .battery: "battery.75percent"
        case .storage: "internaldrive"
        }
    }
}

enum HealthSeverity: Int, Codable, Comparable {
    case unavailable = -1
    case excellent = 0
    case normal = 1
    case elevated = 2
    case high = 3
    case critical = 4

    static func < (lhs: HealthSeverity, rhs: HealthSeverity) -> Bool { lhs.rawValue < rhs.rawValue }

    var title: String {
        switch self {
        case .unavailable: L10n.text("Unavailable")
        case .excellent: L10n.text("health.severity.excellent")
        case .normal: L10n.text("health.severity.normal")
        case .elevated: L10n.text("health.severity.elevated")
        case .high: L10n.text("health.severity.high")
        case .critical: L10n.text("health.severity.critical")
        }
    }

    static func score(_ score: Int, available: Bool = true) -> HealthSeverity {
        guard available else { return .unavailable }
        switch score {
        case 90...100: return .excellent
        case 75..<90: return .normal
        case 55..<75: return .elevated
        case 30..<55: return .high
        default: return .critical
        }
    }
}

enum HealthTrend: String, Codable {
    case rising
    case stable
    case falling
    case unavailable

    var title: String { L10n.text("health.trend.\(rawValue)") }
}

enum HealthConfidence: String, Codable {
    case high
    case medium
    case low

    var title: String { L10n.text("health.confidence.\(rawValue)") }
}

enum HealthBaselineState: Equatable, Codable {
    case learning(samples: Int)
    case ready(samples: Int)

    var title: String {
        switch self {
        case .learning: L10n.text("health.baseline.learning")
        case .ready: L10n.text("health.baseline.ready")
        }
    }

    var samples: Int {
        switch self {
        case .learning(let samples), .ready(let samples): samples
        }
    }
}

struct HealthEvidence: Identifiable, Equatable {
    let id: String
    let label: String
    let value: String
    let detail: String?
}

struct HealthRootCause: Equatable {
    let processID: Int32?
    let name: String
    let confidence: HealthConfidence
    let role: String
    let evidence: [HealthEvidence]
}

struct HealthRecommendation: Identifiable, Equatable {
    let id: String
    let title: String
    let detail: String
}

struct HealthIssue: Identifiable, Equatable {
    let id: String
    let category: HealthCategory
    let severity: HealthSeverity
    var isObservation: Bool { severity <= .normal }
    let title: String
    let summary: String
    let duration: TimeInterval
    let evidence: [HealthEvidence]
    let rootCause: HealthRootCause?
    let recommendation: HealthRecommendation?
}

struct HealthCategorySnapshot: Identifiable, Equatable {
    let category: HealthCategory
    let score: Int?
    let severity: HealthSeverity
    let status: String
    let evidence: [HealthEvidence]
    let trend: HealthTrend
    let issues: [HealthIssue]
    var id: HealthCategory { category }
}

struct HealthHistoryPoint: Identifiable, Equatable {
    let segment: Int
    let date: Date
    let overallScore: Int
    let categoryScores: [HealthCategory: Int]
    let activeIssueCount: Int
    var id: Date { date }
}

struct MacHealthSnapshot: Equatable {
    var losses: [HealthLoss] = []
    var recoveringIDs: Set<String> = []
    var recoveredIDs: Set<String> = []
    let overallScore: Int?
    var scoreText: String { overallScore.map(String.init) ?? "—" }
    let overallSeverity: HealthSeverity
    let overallTitle: String
    let summary: String
    let categories: [HealthCategorySnapshot]
    let activeIssues: [HealthIssue]
    let primaryRootCause: HealthRootCause?
    let secondaryFactors: [HealthEvidence]
    let recommendations: [HealthRecommendation]
    let timestamp: Date
    let baselineState: HealthBaselineState

    static let initial = MacHealthSnapshot(
        overallScore: nil,
        overallSeverity: .unavailable,
        overallTitle: L10n.text("Unavailable"),
        summary: L10n.text("health.summary.learning"),
        categories: HealthCategory.allCases.map {
            HealthCategorySnapshot(category: $0, score: nil, severity: .unavailable, status: L10n.text("Unavailable"), evidence: [], trend: .unavailable, issues: [])
        },
        activeIssues: [],
        primaryRootCause: nil,
        secondaryFactors: [],
        recommendations: [],
        timestamp: .distantPast,
        baselineState: .learning(samples: 0)
    )

    func category(_ category: HealthCategory) -> HealthCategorySnapshot {
        categories.first { $0.category == category }
            ?? HealthCategorySnapshot(category: category, score: nil, severity: .unavailable, status: L10n.text("Unavailable"), evidence: [], trend: .unavailable, issues: [])
    }
}

enum HealthThresholds {
    static let historyLimit = 900
    static let historySeconds: TimeInterval = 30 * 60
    static let baselineMinimumSamples = 30
    static let baselineMinimumDuration: TimeInterval = 120
    static let baselineAlpha = 0.02

    static let cpuElevated = 75.0
    static let computeMinimumDuration: TimeInterval = 20

    static let gpuElevated = 80.0
    static let gpuMinimumDuration: TimeInterval = 45
    static let aneMinimumDuration: TimeInterval = 60

    static let memoryMinimumDuration: TimeInterval = 15

    static let temperatureElevated = 85.0
    static let temperatureHigh = 92.0
    static let temperatureCritical = 100.0
    static let thermalMinimumDuration: TimeInterval = 45
    static let thermalHighDuration: TimeInterval = 90
    static let batteryTemperatureElevated = 40.0
    static let batteryTemperatureHigh = 45.0

    static let powerBaselineMultiplier = 1.75
    static let powerMinimumDuration: TimeInterval = 60

    static let storageHighBytes = 10.0 * 1_000_000_000
    static let storageCriticalBytes = 5.0 * 1_000_000_000
    static let diskAbsoluteHigh = 300.0 * 1_000_000
    static let diskMinimumDuration: TimeInterval = 30

    static let recoveryDuration: TimeInterval = 30
}

private struct HealthBaselineMetric: Codable {
    var mean: Double
    var variance: Double
    var count: Int
    var firstDate: Date
    var lastDate: Date

    mutating func ingest(_ value: Double, date: Date) {
        guard value.isFinite else { return }
        let nextCount = min(count + 1, 10_000)
        let alpha = count < 50 ? 1.0 / Double(count + 1) : HealthThresholds.baselineAlpha
        let delta = value - mean
        mean += alpha * delta
        variance = max(0, (1 - alpha) * (variance + alpha * delta * delta))
        count = nextCount
        lastDate = date
    }

    var deviation: Double { sqrt(max(variance, 0)) }
    var isReady: Bool { count >= HealthThresholds.baselineMinimumSamples && lastDate.timeIntervalSince(firstDate) >= HealthThresholds.baselineMinimumDuration }
}

private struct HealthBaselineArchive: Codable {
    var metrics: [String: HealthBaselineMetric] = [:]
}

private struct HealthCondition {
    var startedAt: Date
    var lastTriggeredAt: Date
    var surfaced = false
    var recoveryStart: Date?
}

private struct HealthRawPoint {
    let date: Date
    let values: [String: Double]
}

struct HealthLoss: Identifiable, Equatable {
    let id: String
    let category: HealthCategory
    let group: String
    let detail: String
    let raw: Double
    var title: String {
        switch id {
        case "memory": return L10n.text("health.evidence.memoryPressure")
        case "system": return L10n.text("health.evidence.systemThermalState")
        case "storage": return L10n.text("health.evidence.storageFree")
        case "socTemperature": return L10n.text("health.evidence.socTemperature")
        case "drain": return L10n.text("health.issue.highDrain")
        default: return L10n.text("metric." + id)
        }
    }
    var duplicate = false
    var points = 0
}

// Engineering estimates of headroom. Alert thresholds never select score weights.
struct HealthScore {
    var losses: [HealthLoss] = []
    private(set) var swapRate: (percent: Double, seconds: Double)?
    private(set) var pressureDuration = 0.0
    static func drainThreshold(_ reference: Double) -> Double {
        max(8, HealthThresholds.powerBaselineMultiplier * reference)
    }

    // Learn a session reference only from contiguous light-load discharge.
    // Freeze it so the anomaly cannot train away its own evidence.
    fileprivate static func dischargeReference(_ history: [HealthRawPoint]) -> Double? {
        guard let last = history.last else { return nil }
        var elapsed = 0.0, energy = 0.0
        var previous: Double?
        for point in history.reversed() {
            let v = point.values
            guard let power = v["batteryPower"], (-12 ... -2).contains(power),
                  (v["cpu"] ?? 100) < 60, (v["gpu"] ?? 0) < 60,
                  v["pressure"] == 1, v["thermalState"] == 0 else { return nil }
            let end = min(120, last.date.timeIntervalSince(point.date))
            if let previous { energy += (end - elapsed) * (previous - power) / 2 }
            if end >= 120 { return energy / 120 }
            previous = -power
            elapsed = end
        }
        return nil
    }

    static func reserve(_ total: Double?) -> Double {
        guard let total, total.isFinite, total > 0 else { return 20 }
        return min(25, max(10, 0.08 * total))
    }

    static func curve(_ x: Double, _ nodes: [(Double, Double)]) -> Double {
        for (a, b) in zip(nodes, nodes.dropFirst()) where x <= b.0 {
            return a.1 + (b.1 - a.1) * max(0, x - a.0) / (b.0 - a.0)
        }
        return nodes.last!.1
    }

    static func storage(_ free: Double, total: Double?) -> Double {
        let ratio = free / reserve(total)
        return curve(ratio, [(0,80), (0.05,50), (0.25,25), (0.5,10), (0.8,2), (1,0)])
            + 15 * max(0, 1 - free)
    }

    // Largest signal per shared cause. Independent losses consume remaining
    // headroom in descending order. Round cumulative totals, never rows.
    func result(for category: HealthCategory? = nil) -> (score: Int, rows: [HealthLoss]) {
        var rows = losses.filter { category == nil || $0.category == category }.sorted {
            $0.raw == $1.raw ? $0.id < $1.id : $0.raw > $1.raw
        }
        var groups = Set<String>()
        var remaining = 100.0
        for i in rows.indices {
            guard groups.insert(rows[i].group).inserted else {
                rows[i].duplicate = true
                continue
            }
            let before = Int(remaining.rounded())
            remaining *= (100 - rows[i].raw) / 100
            rows[i].points = before - Int(remaining.rounded())
        }
        return (Int(remaining.rounded()), rows)
    }

    fileprivate init(history: [HealthRawPoint] = [], baseline: Double? = nil) {
        guard let current = history.last else { return }
        let v = current.values
        func add(_ key: String, _ category: HealthCategory, _ group: String, _ raw: Double, _ detail: @autoclosure () -> String) {
            guard raw.isFinite, raw > 0 else { return }
            losses.append(.init(id: key, category: category, group: group, detail: detail(), raw: raw))
        }
        // Lower endpoint integral avoids crediting an isolated sample with
        // the whole previous interval. Clip the oldest interval to the window.
        func exposure(_ key: String, _ window: Double, _ transform: (Double) -> Double) -> (Double, Double) {
            guard let value = v[key] else { return (0, 0) }
            func adjusted(_ sample: Double, _ values: [String: Double]) -> Double {
                guard key == "batteryPower" else { return transform(sample) }
                guard let cpu = values["cpu"] else { return 0 }
                return transform(sample) * Self.curve(max(cpu, values["gpu"] ?? 0), [(75,1), (100,0)])
            }
            var newer = adjusted(value, v), elapsed = 0.0, area = 0.0
            guard newer > 0 else { return (0, 0) }
            var floor = newer
            for point in history.dropLast().reversed() {
                guard elapsed < window, let sample = point.values[key] else { break }
                let older = adjusted(sample, point.values)
                let end = min(window, current.date.timeIntervalSince(point.date))
                if elapsed < 10 { floor = min(floor, older) }
                area += max(0, end - max(10, elapsed)) * min(newer, older)
                elapsed = end
                newer = older
            }
            return (min(floor, area / (window - 10)), elapsed)
        }
        func number(_ x: Double) -> String { String(format: "%.2f", locale: Locale.current, x) }
        func timed(_ value: String, _ seconds: Double) -> String {
            value + " · " + L10n.text("health.model.window") + " " + L10n.format("health.duration.seconds", Int(seconds))
        }
        if let bytes = v["storageAvailable"] {
            let total = v["storageTotal"].map { $0 / 1e9 }
            let context = total == nil ? L10n.text("health.model.fallback") : L10n.text("health.model.reserve")
            add("storage", .storage, "storage", Self.storage(bytes / 1e9, total: total),
                number(bytes / 1e9) + " GB · " + context + " " + number(Self.reserve(total)) + " GB")
        }
        for key in ["cpu", "gpu"] {
            guard let value = v[key] else { continue }
            let (loss, time) = exposure(key, 90) { Self.curve($0, [(80,0), (100,16)]) }
            add(key, .compute, "compute", loss, timed(number(value) + "%", time))
        }
        if let ram = v["memoryTotal"], let swap = v["swap"],
           let first = history.reversed().prefix(while: {
               current.date.timeIntervalSince($0.date) <= 300 && $0.values["swap"] != nil && $0.values["memoryTotal"] == ram
           }).last, let old = first.values["swap"] {
            let dt = current.date.timeIntervalSince(first.date)
            if dt > 60 {
                let rate = max(0, swap - old) / ram * 6000 / dt
                if rate > 0 { swapRate = (rate, dt) }
            }
        }
        if let pressure = v["pressure"], pressure == 2 || pressure == 4 {
            let critical = pressure == 4
            let start = history.reversed().prefix { $0.values["pressure"] == pressure }.last?.date ?? current.date
            let duration = current.date.timeIntervalSince(start)
            pressureDuration = duration
            var loss = critical ? 75.0 : 15.0
            loss += (critical ? 12 : 25) * min(1, duration / 120)
            var detail = timed(L10n.text(critical ? "status.critical" : "status.warning"), duration)
            if let growth = swapRate {
                let confidence = min(1, (growth.seconds - 60) / 60)
                loss += (critical ? 10 : 25) * min(1, growth.percent / 5) * confidence
                detail += " · swap +" + number(growth.percent) + L10n.text("health.model.rate")
                    + " · " + L10n.format("health.duration.seconds", Int(growth.seconds))
            }
            add("memory", .memory, "memory", loss, detail)
        }
        if let state = v["thermalState"], state > 0 {
            let duration = current.date.timeIntervalSince(history.reversed().prefix { $0.values["thermalState"] == state }.last?.date ?? current.date)
            let base = [0.0, 5, 50, 80][Int(state)]
            let extra = [0.0, 10, 20, 15][Int(state)]
            let label = ["status.nominal", "status.fair", "status.serious", "status.critical"][Int(state)]
            add("system", .thermals, "heat", base + extra * min(1, duration / 120), timed(L10n.text(label), duration))
        }
        for key in ["cpuTemperature", "gpuTemperature", "socTemperature", "batteryTemperature"] {
            guard let value = v[key] else { continue }
            let battery = key == "batteryTemperature"
            let (loss, time) = exposure(key, 90) {
                battery ? Self.curve($0, [(38,0), (45,20), (60,55)])
                    : Self.curve($0, [(85,0), (95,18), (110,35)])
            }
            add(key, battery ? .battery : .thermals, "heat", loss, timed(number(value) + " °C", time))
        }
        if let baseline, let power = v["batteryPower"], power < 0 {
            let threshold = Self.drainThreshold(baseline)
            let (loss, time) = exposure("batteryPower", 90) {
                Self.curve(-$0 / threshold, [(1,0), (1.5,20), (3,35)])
            }
            let load = max(v["cpu"] ?? 0, v["gpu"] ?? 0)
            add("drain", .battery, "compute", loss,
                timed(number(-power) + " W · " + L10n.text("health.model.baseline") + " " + number(baseline)
                    + " W · CPU/GPU " + number(load) + "%", time))
        }
    }
}

final class MacHealthEngine {
    private var model = HealthScore()
    private var discharge: Double?
    private let defaults: UserDefaults?
    private let baselineKey = "macHealthBaseline.v1"
    private var baseline = HealthBaselineArchive()
    private var previousSample: Snapshot?
    private var observed = Set<String>()
    private var required: [HealthCategory: Set<String>] = [:]
    private var incomplete = Set<HealthCategory>()
    private var recoveredIDs = Set<String>()
    private var conditions: [String: HealthCondition] = [:]
    private var stableRootCauses: [String: HealthRootCause] = [:]
    private var rawHistory: [HealthRawPoint] = []
    private var segment = 0
    private(set) var history: [HealthHistoryPoint] = []
    private var lastBaselineSave = Date.distantPast

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        if let data = defaults?.data(forKey: baselineKey), let archive = try? JSONDecoder().decode(HealthBaselineArchive.self, from: data) {
            baseline = archive
        }
    }

    func resetSession() {
        discharge = nil
        segment = 0
        model = HealthScore()
        previousSample = nil
        required.removeAll()
        incomplete.removeAll()
        conditions.removeAll()
        stableRootCauses.removeAll()
        rawHistory.removeAll()
        history.removeAll()
    }

    func evaluate(_ input: Snapshot, processes: [ProcessRecord] = []) -> MacHealthSnapshot {
        let snapshot = input.validated
        if let previousSample, !snapshot.follows(previousSample) { resetSession() }
        observed.removeAll()
        recoveredIDs.removeAll()
        appendRaw(snapshot)
        checkContinuity(snapshot)
        previousSample = snapshot
        if snapshot.values["externalPower"] != 0 || snapshot[.batteryPower] == nil || snapshot.values["charging"] == 1 { discharge = nil }
        if discharge == nil { discharge = HealthScore.dischargeReference(rawHistory) }
        model = HealthScore(history: rawHistory, baseline: incomplete.contains(.battery) ? nil : discharge)
        var categories = [
            analyzeCompute(snapshot, processes: processes),
            analyzeMemory(snapshot, processes: processes),
            analyzeThermals(snapshot),
            analyzeBattery(snapshot, processes: processes),
            analyzeStorage(snapshot, processes: processes)
        ]
        // A missing observation ends continuity without confirming recovery.
        conditions = conditions.filter { observed.contains($0.key) }
        stableRootCauses = stableRootCauses.filter { conditions[$0.key] != nil }
        categories = correlate(categories)
        let issues = categories.flatMap(\.issues).sorted(by: issueOrder)
        let resultScore = model.result()
        let sufficient = incomplete.isEmpty && snapshot[.cpu] != nil && snapshot.values["pressure"] != nil &&
            snapshot.values["thermalState"] != nil && snapshot[.storageAvailable] != nil
        let overall = sufficient ? resultScore.score : nil
        let state = baselineState
        let primary = issues.compactMap(\.rootCause).first
        let secondary = secondaryFactors(from: issues, excluding: primary)
        let recommendations = uniqueRecommendations(issues.compactMap(\.recommendation))
        let severity = overall.map { HealthSeverity.score($0) } ?? .unavailable
        let title: String
        if sufficient, case .learning = state, issues.isEmpty, model.losses.isEmpty { title = state.title }
        else { title = severity.title }
        let summary = !sufficient && issues.isEmpty ? severity.title : summary(for: issues, baselineState: state)
        let result = MacHealthSnapshot(
            losses: resultScore.rows,
            recoveringIDs: Set(conditions.compactMap { $0.value.recoveryStart == nil ? nil : $0.key }),
            recoveredIDs: sufficient ? recoveredIDs : [],
            overallScore: overall,
            overallSeverity: severity,
            overallTitle: title,
            summary: summary,
            categories: categories,
            activeIssues: issues,
            primaryRootCause: primary,
            secondaryFactors: secondary,
            recommendations: recommendations,
            timestamp: snapshot.date,
            baselineState: state
        )
        appendHistory(result)
        updateBaseline(snapshot, categories: categories)
        return result
    }

    // A surviving sibling (e.g. GPU temperature) cannot confirm that a lost
    // signal (e.g. hot CPU) returned to normal. Keep the gap visible until
    // the signal returns, but require a new observation window.
    private func checkContinuity(_ snapshot: Snapshot) {
        guard let values = rawHistory.last?.values else { return }
        let signals: [(String, HealthCategory, String)] = [
            ("compute.cpu", .compute, "cpu"), ("compute.gpu", .compute, "gpu"),
            ("compute.ane", .compute, "anePower"), ("battery.temperature", .battery, "batteryTemperature"),
            ("battery.drain", .battery, "batteryPower"), ("battery.drain", .battery, "externalPower"),
            ("storage.activity", .storage, "diskActivity"), ("storage.low", .storage, "storageAvailable")
        ]
        if model.swapRate != nil { required[.memory] = ["swap", "memoryTotal"] }
        if previousSample?[.swap] != nil && snapshot[.swap] == nil {
            required[.memory, default: []].insert("swap")
        }
        if model.losses.contains(where: { $0.id == "storage" }), previousSample?[.storageTotal] != nil {
            required[.storage, default: []].insert("storageTotal")
        }
        if model.losses.contains(where: { $0.id == "drain" }) {
            for key in ["gpu", "charging"] where previousSample?.values[key] != nil {
                required[.battery, default: []].insert(key)
            }
        }
        for (id, category, key) in signals {
            let factor = id == "battery.drain" ? "drain" : key
            if conditions[id]?.surfaced == true || model.losses.contains(where: { $0.id == factor }) {
                required[category, default: []].insert(key)
            }
        }
        incomplete.removeAll()
        for (category, keys) in required {
            let missing = keys.filter { values[$0] == nil && snapshot.values[$0] == nil }
            if !missing.isEmpty { incomplete.insert(category) }
            if category != .thermals && category != .memory { required[category] = missing }
        }
        if incomplete.contains(.storage) { conditions["storage.low"] = nil }
        if incomplete.contains(.battery) {
            conditions["battery.drain"] = nil
            stableRootCauses["battery.drain"] = nil
        }
        if incomplete.contains(.memory) {
            conditions["memory.pressure"] = nil
            stableRootCauses["memory.pressure"] = nil
        }
        if incomplete.contains(.thermals) { conditions["thermals.system"] = nil }
    }

    private var baselineState: HealthBaselineState {
        let ready = baseline.metrics.values.filter(\.isReady)
        let samples = baseline.metrics.values.map(\.count).max() ?? 0
        return ready.count >= 4 ? .ready(samples: samples) : .learning(samples: samples)
    }

    private func analyzeCompute(_ snapshot: Snapshot, processes: [ProcessRecord]) -> HealthCategorySnapshot {
        var evidence: [HealthEvidence] = []
        var issues: [HealthIssue] = []
        if let cpu = finite(snapshot[.cpu]) {
            evidence.append(.init(id: "cpu", label: L10n.text("CPU"), value: Metric.cpu.format(cpu), detail: nil))
            let average = rollingAverage("cpu", seconds: 60) ?? cpu
            let dynamic = adaptiveThreshold("cpu", absolute: HealthThresholds.cpuElevated, deviations: 2.5)
            let triggered = average >= dynamic
            let root = processRoot(for: "compute.cpu", processes: processes, kind: .cpu, activelyTriggered: triggered)
            if let duration = observe("compute.cpu", triggered: triggered, recovered: average < dynamic - 10 && cpu < dynamic - 10, minimum: HealthThresholds.computeMinimumDuration, date: snapshot.date) {
                let durationText = formatDuration(duration)
                var issueEvidence = [
                    HealthEvidence(id: "cpu-average", label: L10n.text("health.evidence.averageCPU"), value: Metric.cpu.format(average), detail: nil),
                    HealthEvidence(id: "cpu-duration", label: L10n.text("health.evidence.duration"), value: durationText, detail: nil)
                ]
                if let peak = rollingPeak("cpu", seconds: 300) { issueEvidence.append(.init(id: "cpu-peak", label: L10n.text("health.evidence.peak"), value: Metric.cpu.format(peak), detail: nil)) }
                let recommendation = root.map {
                    HealthRecommendation(id: "compute.cpu", title: L10n.text("health.recommendation.reduceLoad"), detail: L10n.format("health.recommendation.closeProcess", $0.name))
                } ?? HealthRecommendation(id: "compute.cpu", title: L10n.text("health.recommendation.reduceLoad"), detail: L10n.text("health.recommendation.reduceCompute"))
                issues.append(.init(id: "compute.cpu", category: .compute, severity: .normal, title: L10n.text("health.issue.highCPU"), summary: L10n.format("health.issue.cpuSustained", durationText), duration: duration, evidence: issueEvidence, rootCause: root, recommendation: recommendation))
            }
        }
        if let gpu = finite(snapshot[.gpu]) {
            evidence.append(.init(id: "gpu", label: L10n.text("GPU"), value: Metric.gpu.format(gpu), detail: nil))
            let average = rollingAverage("gpu", seconds: 60) ?? gpu
            if let duration = observe("compute.gpu", triggered: average >= HealthThresholds.gpuElevated, recovered: average < 65, minimum: HealthThresholds.gpuMinimumDuration, date: snapshot.date) {
                issues.append(.init(id: "compute.gpu", category: .compute, severity: .normal, title: L10n.text("health.issue.highGPU"), summary: L10n.format("health.issue.gpuSustained", formatDuration(duration)), duration: duration, evidence: [.init(id: "gpu-average", label: L10n.text("health.evidence.averageGPU"), value: Metric.gpu.format(average), detail: nil)], rootCause: nil, recommendation: .init(id: "compute.gpu", title: L10n.text("health.recommendation.reduceLoad"), detail: L10n.text("health.recommendation.reduceGraphics"))))
            }
        }
        if let ane = finite(snapshot[.anePower]) {
            evidence.append(.init(id: "ane", label: L10n.text("ANE Power"), value: Metric.anePower.format(ane), detail: nil))
            if let baseline = baseline.metrics["anePower"], baseline.isReady {
                let threshold = max(0.75, baseline.mean + max(0.35, baseline.deviation * 3))
                if let duration = observe("compute.ane", triggered: ane >= threshold, recovered: ane < threshold * 0.7, minimum: HealthThresholds.aneMinimumDuration, date: snapshot.date) {
                    issues.append(.init(id: "compute.ane", category: .compute, severity: .excellent, title: L10n.text("health.issue.highANE"), summary: L10n.format("health.issue.aneSustained", formatDuration(duration)), duration: duration, evidence: [.init(id: "ane-power", label: L10n.text("ANE Power"), value: Metric.anePower.format(ane), detail: L10n.text("health.evidence.baselineDeviation"))], rootCause: nil, recommendation: nil))
                }
            }
        }
        let available = snapshot[.cpu] != nil || snapshot[.gpu] != nil || snapshot[.anePower] != nil
        return category(.compute, evidence: evidence, issues: issues, trend: trend("cpu", minimumDelta: 8), available: available)
    }

    private func analyzeMemory(_ snapshot: Snapshot, processes: [ProcessRecord]) -> HealthCategorySnapshot {
        var evidence: [HealthEvidence] = []
        var issues: [HealthIssue] = []
        let pressure = Int(snapshot.values["pressure"] ?? -1)
        if let used = finite(snapshot[.memory]) { evidence.append(.init(id: "memory-used", label: L10n.text("health.evidence.memoryUsed"), value: Metric.memory.format(used), detail: pressure == 1 ? L10n.text("health.evidence.ramNotPressure") : nil)) }
        if pressure >= 0 { evidence.append(.init(id: "memory-pressure", label: L10n.text("health.evidence.memoryPressure"), value: snapshot.pressureLabel, detail: nil)) }
        if let swap = finite(snapshot[.swap]) { evidence.append(.init(id: "swap", label: L10n.text("metric.swap"), value: Metric.swap.format(swap), detail: nil)) }
        if let compressed = finite(snapshot[.compressed]) { evidence.append(.init(id: "compressed", label: L10n.text("metric.compressed"), value: Metric.compressed.format(compressed), detail: nil)) }
        if let growth = model.swapRate {
            let rate = String(format: "%.2f", locale: Locale.current, growth.percent)
            evidence.append(.init(id: "swap-growth", label: L10n.text("health.evidence.swapGrowth"),
                                  value: rate + L10n.text("health.model.rate"), detail: formatDuration(growth.seconds)))
        }
        let triggered = pressure == 4 || pressure == 2
        let root = processRoot(for: "memory.pressure", processes: processes, kind: .memory, totalMemory: snapshot[.memoryTotal], activelyTriggered: triggered)
        if pressure >= 0, observe("memory.pressure", triggered: triggered, recovered: pressure == 1,
                                  minimum: 0, date: snapshot.date) != nil, triggered {
            let critical = pressure == 4
            let duration = model.pressureDuration
            let severity: HealthSeverity = critical ? .critical :
                max(.elevated, HealthSeverity.score(model.result(for: .memory).score))
            let issueEvidence = evidence.filter { $0.id != "memory-used" }
            let recommendation = root.map {
                HealthRecommendation(id: "memory.pressure", title: L10n.text("health.recommendation.reduceMemory"), detail: L10n.format("health.recommendation.closeMemoryProcess", $0.name))
            } ?? HealthRecommendation(id: "memory.pressure", title: L10n.text("health.recommendation.reduceMemory"), detail: L10n.text("health.recommendation.reduceMemoryGeneric"))
            issues.append(.init(id: "memory.pressure", category: .memory, severity: severity, title: L10n.text(critical ? "health.issue.criticalMemory" : "health.issue.memoryPressure"), summary: L10n.text(critical ? "health.issue.criticalMemorySummary" : "health.issue.memoryPressureSummary"), duration: duration, evidence: issueEvidence, rootCause: root, recommendation: recommendation))
        }
        if conditions["memory.pressure"] == nil && !incomplete.contains(.memory) { required[.memory] = nil }
        let available = pressure >= 0
        return category(.memory, evidence: evidence, issues: issues, trend: trend("swap", minimumDelta: 256 * 1_024 * 1_024), available: available)
    }

    private func analyzeThermals(_ snapshot: Snapshot) -> HealthCategorySnapshot {
        var evidence: [HealthEvidence] = []
        var issues: [HealthIssue] = []
        let thermalState = Int(snapshot.values["thermalState"] ?? -1)
        if thermalState >= 0 { evidence.append(.init(id: "thermal-state", label: L10n.text("health.evidence.systemThermalState"), value: snapshot.thermalLabel, detail: L10n.text("health.evidence.appleThermalState"))) }
        let temperatures: [(String, String, Double?)] = [
            ("cpu-temperature", L10n.text("metric.cpuTemperature"), snapshot[.cpuTemperature]),
            ("gpu-temperature", L10n.text("metric.gpuTemperature"), snapshot[.gpuTemperature]),
            ("soc-temperature", L10n.text("health.evidence.socTemperature"), rawHistory.last?.values["socTemperature"]),
            ("battery-temperature", L10n.text("metric.batteryTemperature"), snapshot[.batteryTemperature])
        ]
        for (id, label, value) in temperatures { if let value = finite(value) { evidence.append(.init(id: id, label: label, value: String(format: "%.1f°C", locale: Locale.current, value), detail: nil)) } }
        let silicon = ["cpuTemperature", "gpuTemperature", "socTemperature"]
        for key in silicon {
            if let value = rawHistory.last?.values[key], value >= HealthThresholds.temperatureElevated {
                required[.thermals, default: []].insert(key)
            }
        }
        let siliconMaximum = silicon.compactMap { rawHistory.last?.values[$0] }.max()
        let hot = (siliconMaximum ?? 0) >= HealthThresholds.temperatureElevated
        let systemElevated = thermalState >= ProcessInfo.ThermalState.fair.rawValue
        let minimum: TimeInterval = thermalState >= ProcessInfo.ThermalState.serious.rawValue ? 0 : HealthThresholds.thermalMinimumDuration
        if thermalState >= 0 || hot, let duration = observe("thermals.system", triggered: hot || systemElevated, recovered: thermalState == ProcessInfo.ThermalState.nominal.rawValue && (siliconMaximum.map { $0 < 78 } ?? true), minimum: minimum, date: snapshot.date) {
            let severity: HealthSeverity
            if thermalState >= ProcessInfo.ThermalState.critical.rawValue || (siliconMaximum ?? 0) >= HealthThresholds.temperatureCritical { severity = .critical }
            else if thermalState >= ProcessInfo.ThermalState.serious.rawValue || ((siliconMaximum ?? 0) >= HealthThresholds.temperatureHigh && duration >= HealthThresholds.thermalHighDuration) { severity = .high }
            else { severity = .elevated }
            issues.append(.init(id: "thermals.system", category: .thermals, severity: severity, title: L10n.text("health.issue.elevatedTemperature"), summary: L10n.format("health.issue.thermalSustained", formatDuration(duration)), duration: duration, evidence: evidence, rootCause: nil, recommendation: .init(id: "thermals.system", title: L10n.text("health.recommendation.coolMac"), detail: L10n.text("health.recommendation.reduceThermalLoad"))))
        }
        if conditions["thermals.system"] == nil && !incomplete.contains(.thermals) { required[.thermals] = nil }
        let available = thermalState >= 0 || siliconMaximum != nil
        return category(.thermals, evidence: evidence, issues: issues, trend: trend("cpuTemperature", minimumDelta: 4), available: available)
    }

    private func analyzeBattery(_ snapshot: Snapshot, processes: [ProcessRecord]) -> HealthCategorySnapshot {
        var evidence: [HealthEvidence] = []
        var issues: [HealthIssue] = []
        if let health = finite(snapshot[.batteryHealth]) { evidence.append(.init(id: "battery-health", label: L10n.text("Battery Health"), value: Metric.batteryHealth.format(health), detail: L10n.text("health.evidence.hardwareSeparate"))) }
        if let power = finite(snapshot[.batteryPower]) { evidence.append(.init(id: "battery-power", label: L10n.text("Battery Power"), value: Metric.batteryPower.format(power), detail: nil)) }
        if let temperature = finite(snapshot[.batteryTemperature]) { evidence.append(.init(id: "battery-temperature", label: L10n.text("Battery Temperature"), value: Metric.batteryTemperature.format(temperature), detail: nil)) }
        let external = snapshot.values["externalPower"]
        if let temperature = finite(snapshot[.batteryTemperature]), let duration = observe("battery.temperature", triggered: temperature >= HealthThresholds.batteryTemperatureElevated, recovered: temperature < 38, minimum: HealthThresholds.powerMinimumDuration, date: snapshot.date) {
            let severity: HealthSeverity = temperature >= HealthThresholds.batteryTemperatureHigh ? .high : .elevated
            issues.append(.init(id: "battery.temperature", category: .battery, severity: severity, title: L10n.text("health.issue.batteryHot"), summary: L10n.format("health.issue.batteryHotSummary", formatDuration(duration)), duration: duration, evidence: evidence.filter { $0.id == "battery-temperature" }, rootCause: nil, recommendation: .init(id: "battery.temperature", title: L10n.text("health.recommendation.coolBattery"), detail: L10n.text("health.recommendation.reduceThermalLoad"))))
        }
        if let discharge, let power = rawHistory.last?.values["batteryPower"],
           !incomplete.contains(.battery), snapshot[.cpu] != nil {
            let threshold = HealthScore.drainThreshold(discharge)
            let triggered = model.losses.contains { $0.id == "drain" }
            let root = processRoot(for: "battery.drain", processes: processes, kind: .energy, activelyTriggered: triggered)
            if let duration = observe("battery.drain", triggered: triggered, recovered: -power < threshold * 0.7,
                                      minimum: HealthThresholds.powerMinimumDuration, date: snapshot.date), triggered {
                let start = rawHistory.reversed().prefix { point in
                    guard let watts = point.values["batteryPower"], let cpu = point.values["cpu"] else { return false }
                    return -watts >= threshold * 1.5 && max(cpu, point.values["gpu"] ?? 0) < 60
                }.last?.date
                let sustained = start.map { snapshot.date.timeIntervalSince($0) >= HealthThresholds.powerMinimumDuration } ?? false
                let average = rollingAverageAbsolute("batteryPower", seconds: 60) ?? -power
                let recommendation = root.map {
                    HealthRecommendation(id: "battery.drain", title: L10n.text("health.recommendation.reduceEnergy"), detail: L10n.format("health.recommendation.energyProcess", $0.name))
                } ?? HealthRecommendation(id: "battery.drain", title: L10n.text("health.recommendation.reduceEnergy"), detail: L10n.text("health.recommendation.reduceCompute"))
                issues.append(.init(id: "battery.drain", category: .battery, severity: sustained ? .high : .elevated, title: L10n.text("health.issue.highDrain"), summary: L10n.format("health.issue.highDrainSummary", formatDuration(duration)), duration: duration, evidence: [.init(id: "battery-drain-average", label: L10n.text("health.evidence.averageBatteryPower"), value: String(format: "−%.1f W", locale: Locale.current, average), detail: L10n.text("health.evidence.aboveBaseline"))], rootCause: root, recommendation: recommendation))
            }
        }
        let available = (snapshot[.batteryPower] != nil && external != nil) || snapshot[.batteryTemperature] != nil
        return category(.battery, evidence: evidence, issues: issues, trend: trend("batteryPower", minimumDelta: 4), available: available)
    }

    private func analyzeStorage(_ snapshot: Snapshot, processes: [ProcessRecord]) -> HealthCategorySnapshot {
        var evidence: [HealthEvidence] = []
        var issues: [HealthIssue] = []
        let availableBytes = finite(snapshot[.storageAvailable])
        let totalBytes = finite(snapshot[.storageTotal])
        let freePercent: Double?
        if let availableBytes, let totalBytes { freePercent = availableBytes / max(totalBytes, 1) * 100 }
        else { freePercent = nil }
        if let availableBytes { evidence.append(.init(id: "storage-free", label: L10n.text("health.evidence.storageFree"), value: Metric.storageAvailable.format(availableBytes), detail: freePercent.map { String(format: "%.1f%%", locale: Locale.current, $0) })) }
        let reserve = HealthScore.reserve(totalBytes.map { $0 / 1e9 }) * 1e9
        let isLow = availableBytes.map { $0 < reserve } == true
        if let availableBytes, let duration = observe("storage.low", triggered: isLow, recovered: availableBytes >= reserve * 1.2, minimum: 0, date: snapshot.date) {
            let severity: HealthSeverity
            if availableBytes < HealthThresholds.storageCriticalBytes { severity = .critical }
            else if availableBytes < HealthThresholds.storageHighBytes { severity = .high }
            else { severity = .elevated }
            issues.append(.init(id: "storage.low", category: .storage, severity: severity, title: L10n.text("health.issue.lowStorage"), summary: L10n.format("health.issue.lowStorageSummary", Metric.storageAvailable.format(availableBytes)), duration: duration, evidence: evidence, rootCause: nil, recommendation: .init(id: "storage.low", title: L10n.text("health.recommendation.freeStorage"), detail: L10n.text("health.recommendation.freeStorageDetail"))))
        }
        if let disk = rawHistory.last?.values["diskActivity"] {
            evidence.append(.init(id: "disk-activity", label: L10n.text("health.evidence.diskActivity"), value: Metric.diskRead.format(disk), detail: nil))
            let diskBaseline = baseline.metrics["diskActivity"]
            let diskThreshold = diskBaseline?.isReady == true ? max(100_000_000, diskBaseline!.mean + max(100_000_000, diskBaseline!.deviation * 3)) : HealthThresholds.diskAbsoluteHigh
            let diskTriggered = disk >= diskThreshold
            let root = processRoot(for: "storage.activity", processes: processes, kind: .disk, activelyTriggered: diskTriggered)
            if let duration = observe("storage.activity", triggered: diskTriggered, recovered: disk < diskThreshold * 0.6, minimum: HealthThresholds.diskMinimumDuration, date: snapshot.date) {
                issues.append(.init(id: "storage.activity", category: .storage, severity: .excellent, title: L10n.text("health.issue.heavyDisk"), summary: L10n.format("health.issue.diskSustained", formatDuration(duration)), duration: duration, evidence: [.init(id: "disk-rate", label: L10n.text("health.evidence.diskActivity"), value: Metric.diskRead.format(disk), detail: diskBaseline?.isReady == true ? L10n.text("health.evidence.aboveBaseline") : L10n.text("health.evidence.absoluteSafetyRule"))], rootCause: root, recommendation: nil))
            }
        }
        let available = availableBytes != nil || rawHistory.last?.values["diskActivity"] != nil
        return category(.storage, evidence: evidence, issues: issues, trend: trend("diskActivity", minimumDelta: 50_000_000), available: available)
    }

    private func category(_ category: HealthCategory, evidence: [HealthEvidence], issues: [HealthIssue], trend: HealthTrend, available: Bool) -> HealthCategorySnapshot {
        guard available && !incomplete.contains(category) else {
            return .init(category: category, score: nil, severity: issues.map(\.severity).max() ?? .unavailable, status: issues.first?.title ?? L10n.text("Unavailable"), evidence: evidence, trend: .unavailable, issues: issues)
        }
        let score = model.result(for: category).score
        let severity = max(issues.map(\.severity).max() ?? .excellent, HealthSeverity.score(score))
        let status = issues.sorted(by: issueOrder).first?.title ?? (category == .memory && evidence.contains { $0.id == "memory-used" && $0.detail != nil } ? L10n.text("health.status.memoryNormal") : severity.title)
        return .init(category: category, score: score, severity: severity, status: status, evidence: evidence, trend: trend, issues: issues)
    }

    private func correlate(_ categories: [HealthCategorySnapshot]) -> [HealthCategorySnapshot] {
        let allIssues = categories.flatMap(\.issues)
        let cpuIssue = allIssues.first { $0.id == "compute.cpu" }
        let thermalIssue = allIssues.first { $0.category == .thermals }
        let batteryIssue = allIssues.first { $0.id == "battery.drain" }
        guard let cpuIssue, thermalIssue != nil || batteryIssue != nil else { return categories }
        return categories.map { category in
            guard category.category == .compute else { return category }
            var revisedIssues = category.issues
            if let index = revisedIssues.firstIndex(where: { $0.id == cpuIssue.id }) {
                let issue = revisedIssues[index]
                var evidence = issue.evidence
                if thermalIssue != nil { evidence.append(.init(id: "correlation-temperature", label: L10n.text("health.evidence.correlation"), value: L10n.text("health.correlation.cpuThermal"), detail: nil)) }
                if batteryIssue != nil { evidence.append(.init(id: "correlation-energy", label: L10n.text("health.evidence.correlation"), value: L10n.text("health.correlation.cpuEnergy"), detail: nil)) }
                revisedIssues[index] = .init(id: issue.id, category: issue.category, severity: issue.severity, title: L10n.text("health.issue.correlatedCompute"), summary: L10n.text("health.issue.correlatedComputeSummary"), duration: issue.duration, evidence: evidence, rootCause: issue.rootCause, recommendation: issue.recommendation)
            }
            return .init(category: category.category, score: category.score, severity: revisedIssues.map(\.severity).max() ?? category.severity, status: revisedIssues.sorted(by: issueOrder).first?.title ?? category.status, evidence: category.evidence, trend: category.trend, issues: revisedIssues)
        }
    }

    private enum ProcessRootKind { case cpu, memory, energy, disk }

    private struct ProcessContribution {
        let process: ProcessRecord
        var value: Double
    }

    private func processRoot(for conditionID: String, processes: [ProcessRecord], kind: ProcessRootKind, totalMemory: Double? = nil, activelyTriggered: Bool) -> HealthRootCause? {
        if conditions[conditionID]?.surfaced == true, let root = stableRootCauses[conditionID] { return root }
        guard activelyTriggered else { return stableRootCauses[conditionID] }
        if let root = processRoot(processes, kind: kind, totalMemory: totalMemory) {
            stableRootCauses[conditionID] = root
            return root
        }
        return stableRootCauses[conditionID]
    }

    private func processRoot(_ processes: [ProcessRecord], kind: ProcessRootKind, totalMemory: Double? = nil) -> HealthRootCause? {
        let contributions: [(ProcessRecord, Double)] = processes.compactMap { process in
            let value: Double?
            switch kind {
            case .cpu: value = process.cpuPercent
            case .memory: value = process.memoryBytes.map { Double($0) }
            case .energy: value = process.energyScore
            case .disk: value = process.diskTotalRate
            }
            guard let value, value.isFinite, value > 0 else { return nil }
            return (process, value)
        }
        var grouped: [String: ProcessContribution] = [:]
        for (process, value) in contributions {
            let key = process.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if var existing = grouped[key] {
                existing.value += value
                grouped[key] = existing
            } else {
                grouped[key] = .init(process: process, value: value)
            }
        }
        let scored = grouped.values.sorted { $0.value > $1.value }
        guard let first = scored.first, first.value < Double(Int64.max) else { return nil }
        switch kind {
        case .cpu where first.value < 5: return nil
        case .memory where first.value < 50 * 1_024 * 1_024: return nil
        case .energy where first.value < 1: return nil
        case .disk where first.value < 1_000_000: return nil
        default: break
        }
        let total = scored.reduce(0) { $0 + $1.value }
        let share = first.value / max(total, 1)
        let confidence: HealthConfidence
        switch kind {
        case .cpu:
            confidence = first.value >= 100 && share >= 0.45 ? .high : first.value >= 35 && share >= 0.25 ? .medium : .low
        case .memory:
            let systemShare = first.value / max(totalMemory ?? total, 1)
            confidence = systemShare >= 0.35 ? .high : systemShare >= 0.15 || share >= 0.4 ? .medium : .low
        case .energy, .disk:
            confidence = share >= 0.6 ? .high : share >= 0.35 ? .medium : .low
        }
        let label: String
        let value: String
        let role: String
        switch kind {
        case .cpu: label = L10n.text("CPU"); value = String(format: "%.0f%%", locale: Locale.current, first.value); role = L10n.text("health.root.likelyContributor")
        case .memory: label = L10n.text("Memory"); value = ByteCountFormatter.string(fromByteCount: Int64(first.value), countStyle: .binary); role = L10n.text(confidence == .high ? "health.root.largestConsumer" : "health.root.likelyContributor")
        case .energy: label = L10n.text("Energy Score"); value = String(format: "%.0f", locale: Locale.current, first.value); role = L10n.text("health.root.likelyContributor")
        case .disk: label = L10n.text("Disk I/O"); value = Metric.diskRead.format(first.value); role = L10n.text("health.root.likelyContributor")
        }
        return .init(processID: first.process.pid, name: first.process.name, confidence: confidence, role: role, evidence: [.init(id: "process-contribution", label: label, value: value, detail: L10n.format("health.evidence.processShare", Int((share * 100).rounded())))])
    }

    private func observe(_ id: String, triggered: Bool, recovered: Bool, minimum: TimeInterval, date: Date) -> TimeInterval? {
        observed.insert(id)
        if triggered {
            var state = conditions[id] ?? HealthCondition(startedAt: date, lastTriggeredAt: date)
            state.recoveryStart = nil
            state.lastTriggeredAt = date
            let duration = date.timeIntervalSince(state.startedAt)
            state.surfaced = state.surfaced || duration >= minimum
            conditions[id] = state
            return state.surfaced ? duration : nil
        }
        guard var state = conditions[id], state.surfaced else {
            conditions[id] = nil
            return nil
        }
        state.recoveryStart = recovered ? (state.recoveryStart ?? date) : nil
        if let start = state.recoveryStart, date.timeIntervalSince(start) >= HealthThresholds.recoveryDuration {
            recoveredIDs.insert(id)
            conditions[id] = nil
            return nil
        }
        conditions[id] = state
        return state.lastTriggeredAt.timeIntervalSince(state.startedAt)
    }

    private func appendRaw(_ snapshot: Snapshot) {
        var values = snapshot.values
        if let read = snapshot[.diskRead], let write = snapshot[.diskWrite] { values["diskActivity"] = read + write }
        values["socTemperature"] = socTemperature(snapshot)
        if snapshot.values["externalPower"] != 0 || snapshot.values["charging"] == 1 || (snapshot[.batteryPower] ?? 0) >= 0 {
            values["batteryPower"] = nil
        }
        rawHistory.append(.init(date: snapshot.date, values: values))
        rawHistory.removeAll { $0.date < snapshot.date.addingTimeInterval(-HealthThresholds.historySeconds) }
        if rawHistory.count > HealthThresholds.historyLimit { rawHistory.removeFirst(rawHistory.count - HealthThresholds.historyLimit) }
    }

    private func appendHistory(_ snapshot: MacHealthSnapshot) {
        let cutoff = snapshot.timestamp.addingTimeInterval(-HealthThresholds.historySeconds)
        history.removeAll { $0.date < cutoff }
        guard let score = snapshot.overallScore else {
            if history.last?.segment == segment { segment += 1 }
            return
        }
        let scores = snapshot.categories.compactMap { item in item.score.map { (item.category, $0) } }
        history.append(.init(segment: segment, date: snapshot.timestamp, overallScore: score,
                             categoryScores: Dictionary(uniqueKeysWithValues: scores),
                             activeIssueCount: snapshot.activeIssues.count))
        if history.count > HealthThresholds.historyLimit { history.removeFirst(history.count - HealthThresholds.historyLimit) }
    }

    private func rollingValues(_ key: String, seconds: TimeInterval) -> [Double] {
        guard let date = rawHistory.last?.date else { return [] }
        let cutoff = date.addingTimeInterval(-seconds)
        return rawHistory.reversed().prefix { $0.date >= cutoff && $0.values[key] != nil }
            .compactMap { $0.values[key] }.reversed()
    }

    private func rollingAverage(_ key: String, seconds: TimeInterval) -> Double? {
        let values = rollingValues(key, seconds: seconds)
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    private func rollingAverageAbsolute(_ key: String, seconds: TimeInterval) -> Double? {
        let values = rollingValues(key, seconds: seconds).map(abs)
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    private func rollingPeak(_ key: String, seconds: TimeInterval) -> Double? { rollingValues(key, seconds: seconds).max() }

    private func trend(_ key: String, minimumDelta: Double) -> HealthTrend {
        let values = rollingValues(key, seconds: 60)
        guard values.count >= 2, let first = values.first, let last = values.last else { return .unavailable }
        let delta = last - first
        if delta >= minimumDelta { return .rising }
        if delta <= -minimumDelta { return .falling }
        return .stable
    }

    private func adaptiveThreshold(_ key: String, absolute: Double, deviations: Double) -> Double {
        guard let baseline = baseline.metrics[key], baseline.isReady else { return absolute }
        return max(absolute, baseline.mean + max(5, baseline.deviation * deviations))
    }

    private func updateBaseline(_ snapshot: Snapshot, categories: [HealthCategorySnapshot]) {
        let blocked = Set(categories.filter { !$0.issues.isEmpty }.map(\.category))
        let candidates: [(String, Double?, HealthCategory)] = [
            ("cpu", snapshot[.cpu], .compute),
            ("gpu", snapshot[.gpu], .compute),
            ("anePower", snapshot[.anePower], .compute),
            ("pressure", snapshot.values["pressure"], .memory),
            ("cpuTemperature", snapshot[.cpuTemperature], .thermals),
            ("gpuTemperature", snapshot[.gpuTemperature], .thermals),
            ("diskActivity", rawHistory.last?.values["diskActivity"], .storage)
        ]
        for (key, rawValue, category) in candidates {
            if key == "anePower", conditions["compute.ane"] != nil { continue }
            guard !blocked.contains(category), let value = finite(rawValue), baselineSafe(key, value: value, snapshot: snapshot) else { continue }
            if var metric = baseline.metrics[key] { metric.ingest(value, date: snapshot.date); baseline.metrics[key] = metric }
            else { baseline.metrics[key] = .init(mean: value, variance: 0, count: 1, firstDate: snapshot.date, lastDate: snapshot.date) }
        }
        guard snapshot.date.timeIntervalSince(lastBaselineSave) >= 60, let defaults, let data = try? JSONEncoder().encode(baseline) else { return }
        defaults.set(data, forKey: baselineKey)
        lastBaselineSave = snapshot.date
    }

    private func baselineSafe(_ key: String, value: Double, snapshot: Snapshot) -> Bool {
        switch key {
        case "cpu", "gpu": value < 70
        case "pressure": Int(value) == 1
        case "cpuTemperature", "gpuTemperature": value < 80 && Int(snapshot.values["thermalState"] ?? 0) == 0
        case "diskActivity": value < 200_000_000
        default: true
        }
    }

    private func summary(for issues: [HealthIssue], baselineState: HealthBaselineState) -> String {
        if let first = issues.first { return first.summary }
        if !model.losses.isEmpty { return L10n.text("health.model.headroom") }
        if case .learning = baselineState { return L10n.text("health.summary.learning") }
        return L10n.text("health.summary.normal")
    }

    private func secondaryFactors(from issues: [HealthIssue], excluding root: HealthRootCause?) -> [HealthEvidence] {
        issues.dropFirst().prefix(3).map {
            HealthEvidence(id: "secondary-\($0.id)", label: $0.category.title, value: $0.title, detail: $0.evidence.first?.value)
        }
    }

    private func uniqueRecommendations(_ recommendations: [HealthRecommendation]) -> [HealthRecommendation] {
        var seen = Set<String>()
        return recommendations.filter { seen.insert($0.id).inserted }
    }

    private func issueOrder(_ lhs: HealthIssue, __ rhs: HealthIssue) -> Bool {
        if lhs.severity != rhs.severity { return lhs.severity > rhs.severity }
        return lhs.id < rhs.id
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let seconds = max(0, Int(duration.rounded()))
        if seconds < 60 { return L10n.format("health.duration.seconds", seconds) }
        return L10n.format("health.duration.minutes", max(1, seconds / 60))
    }

    private func socTemperature(_ snapshot: Snapshot) -> Double? {
        let values = snapshot.sensors.compactMap { name, value -> Double? in
            let lower = name.lowercased()
            return lower.contains("soc") || lower.contains("system") ? finite(value) : nil
        }
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    private func finite(_ value: Double?) -> Double? {
        guard let value, value.isFinite else { return nil }
        return value
    }
}
