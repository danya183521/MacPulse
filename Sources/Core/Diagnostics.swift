import Foundation

enum DiagnosticKind: String, Codable, CaseIterable {
    case memory, heat, batteryHeat, drain, storage
}

enum EpisodeState: String, Codable {
    case active, recovered, interrupted
}

// Only typed, numeric evidence crosses the persistence boundary.
struct DiagnosticEpisode: Identifiable, Codable, Equatable {
    let id: UUID
    let kind: DiagnosticKind
    let start: Date
    var end: Date
    var state: EpisodeState = .active
    let before: Double?
    let initial: Double
    var peak: Double
    var peakDate: Date
    var latest: Double
    var peakLoad: Double?
    var peakTemperature: Double?
    var temperatureBased = false
    var worstThermalState: Double?
    var swapGrowth: Double?
    var chargeChange: Double?
    var duration: TimeInterval { end.timeIntervalSince(start) }
}

struct DiagnosticHistory {
    static let retention: TimeInterval = 30 * 86400
    static let limit = 200
    private(set) var episodes: [DiagnosticEpisode] = []
    private var previous: Snapshot?
    private var storageWindow: [(Date, Double)] = []
    private struct Candidate {
        var event: DiagnosticEpisode
        let swap: Double?
        let charge: Double?
        var normalSince: Date?
        var requiredTemperatures: Set<Metric> = []
    }
    private var candidates: [DiagnosticKind: Candidate] = [:]

    init(restoring saved: [DiagnosticEpisode] = [], now: Date = Date()) {
        episodes = saved
        interrupt()
        prune(now)
    }

    mutating func interrupt() {
        for i in episodes.indices where episodes[i].state == .active {
            episodes[i].state = .interrupted
        }
        candidates.removeAll()
        storageWindow.removeAll()
        previous = nil
    }

    private mutating func prune(_ now: Date) {
        let cutoff = now.addingTimeInterval(-Self.retention)
        episodes.removeAll { $0.end < cutoff && $0.state != .active }
        while episodes.count > Self.limit, let index = episodes.lastIndex(where: { $0.state != .active }) {
            episodes.remove(at: index)
        }
    }

    static func visible(_ episodes: [DiagnosticEpisode], days: Int, now: Date) -> [DiagnosticEpisode] {
        let cutoff = now.addingTimeInterval(-Double(days) * 86400)
        return episodes.filter { $0.end >= cutoff && $0.start <= now }
    }

    // The input is the same validated sample that produced health.
    mutating func ingest(_ sample: Snapshot, health: MacHealthSnapshot) {
        guard sample.date == health.timestamp else { interrupt(); return }
        if let previous, !sample.follows(previous) { interrupt() }
        let now = sample.date
        defer { previous = sample; prune(now) }

        if candidates[.memory]?.swap != nil && sample[.swap] == nil { stop(.memory) }
        let pressure = sample.values["pressure"]
        observe(.memory, sample, value: pressure, before: previous?.values["pressure"],
                triggered: (pressure ?? 0) >= 2, normal: pressure == 1, delay: 15)

        let state = sample.values["thermalState"]
        let silicon = [Metric.cpuTemperature, .gpuTemperature]
        let hottest = silicon.compactMap { sample[$0] }.max()
        let hot = silicon.filter { (sample[$0] ?? 0) >= 90 }
        let required = candidates[.heat]?.requiredTemperatures ?? []
        let missing = required.contains { sample[$0] == nil }
        let cool = required.allSatisfy { (sample[$0] ?? 150) < 78 }
        let useTemperature = candidates[.heat]?.event.temperatureBased ?? (!hot.isEmpty && (state ?? 0) < 2)
        let heatValue = useTemperature ? hottest : state
        let priorHeat = useTemperature ? silicon.compactMap { previous?[$0] }.max() : previous?.values["thermalState"]
        observe(.heat, sample, value: missing || state == nil ? nil : heatValue, before: priorHeat,
                triggered: (state ?? 0) >= 2 || !hot.isEmpty,
                normal: state == 0 && cool, delay: (state ?? 0) >= 2 ? 0 : 45, temperatureBased: useTemperature)
        candidates[.heat]?.requiredTemperatures.formUnion(hot)

        let temperature = sample[.batteryTemperature]
        observe(.batteryHeat, sample, value: temperature, before: previous?[.batteryTemperature],
                triggered: (temperature ?? 0) >= 40, normal: (temperature ?? 150) < 38, delay: 60)

        // Keep early evidence only in RAM until Health confirms a sustained anomaly.
        let anomaly = health.activeIssues.contains { $0.id == "battery.drain" && $0.severity >= .high }
        let elevated = health.losses.contains { $0.id == "drain" } &&
            max(sample[.cpu] ?? 100, sample[.gpu] ?? 0) < 60
        let trackingDrain = elevated || health.activeIssues.contains { $0.id == "battery.drain" } ||
            health.recoveringIDs.contains("battery.drain") || health.recoveredIDs.contains("battery.drain")
        if !trackingDrain { stop(.drain) }
        let discharge = sample.values["externalPower"] == 0 && sample.values["charging"] != 1 &&
            health.category(.battery).score != nil && sample[.cpu] != nil
        let watts = discharge ? sample[.batteryPower].flatMap { $0 < 0 ? -$0 : nil } : nil
        observe(.drain, sample, value: watts, before: previous?[.batteryPower].flatMap { $0 < 0 ? -$0 : nil },
                triggered: elevated || anomaly, normal: health.recoveredIDs.contains("battery.drain"),
                delay: anomaly ? 0 : .infinity, recovery: 0)

        let free = sample[.storageAvailable].map { $0 / 1e9 }
        let total = sample[.storageTotal].map { $0 / 1e9 }
        if previous?[.storageTotal] != sample[.storageTotal] || free == nil {
            storageWindow.removeAll()
            stop(.storage)
        }
        storageWindow.removeAll { now.timeIntervalSince($0.0) > 600 }
        if let free {
            let reserve = HealthScore.reserve(total)
            let reference = storageWindow.lazy.map { $0.1 }.max()
            let drop = (reference ?? free) - free >= 5
            let origin = candidates[.storage]?.event.before ?? reference ?? free
            let lowAtStart = (candidates[.storage]?.event.initial ?? free) < reserve
            let restored = lowAtStart ? free >= reserve * 1.2 : free >= reserve && origin - free <= 1
            observe(.storage, sample, value: free, before: reference,
                    triggered: free < reserve || (drop && !restored), normal: restored,
                    delay: free < 5 ? 0 : 30)
            storageWindow.append((now, free))
        }
    }

    private mutating func stop(_ kind: DiagnosticKind) {
        candidates[kind] = nil
        if let index = episodes.firstIndex(where: { $0.kind == kind && $0.state == .active }) {
            episodes[index].state = .interrupted
        }
    }

    private mutating func observe(_ kind: DiagnosticKind, _ sample: Snapshot, value: Double?,
                                  before: Double?, triggered: Bool, normal: Bool,
                                  delay: TimeInterval, recovery: TimeInterval = 30, temperatureBased: Bool = false) {
        guard let value else { stop(kind); return }
        let now = sample.date
        guard triggered || candidates[kind] != nil else { return }
        var candidate = candidates[kind] ?? Candidate(
            event: DiagnosticEpisode(id: UUID(), kind: kind, start: now, end: now,
                                     before: before, initial: value, peak: value, peakDate: now, latest: value),
            swap: sample[.swap], charge: sample[.battery])
        let index = episodes.firstIndex { $0.id == candidate.event.id }
        if !triggered && index == nil { candidates[kind] = nil; return }
        var event = candidate.event
        event.temperatureBased = temperatureBased
        event.end = now
        event.latest = value
        let worse = kind == .storage ? value < event.peak : value > event.peak
        if worse || now == event.start {
            event.peak = value
            event.peakDate = now
            event.peakLoad = [sample[.cpu], sample[.gpu]].compactMap { $0 }.max()
        }
        if kind == .heat, let state = sample.values["thermalState"] {
            event.worstThermalState = max(event.worstThermalState ?? state, state)
        }
        if kind == .heat, let temp = [sample[.cpuTemperature], sample[.gpuTemperature]].compactMap({ $0 }).max() {
            event.peakTemperature = max(event.peakTemperature ?? temp, temp)
        }
        if kind == .memory, let initial = candidate.swap, let swap = sample[.swap] {
            event.swapGrowth = (swap - initial) / 1e9
        }
        if kind == .drain, let initial = candidate.charge, let charge = sample[.battery] {
            event.chargeChange = charge - initial
        }
        candidate.normalSince = normal && !triggered ? candidate.normalSince ?? now : nil
        if let since = candidate.normalSince, now.timeIntervalSince(since) >= recovery {
            event.state = .recovered
        }
        candidate.event = event
        candidates[kind] = event.state == .active ? candidate : nil
        if let index { episodes[index] = event }
        else if event.duration >= delay { episodes.insert(event, at: 0) }
    }
}

struct DiagnosticArchive {
    let url: URL
    func read(now: Date = Date()) throws -> DiagnosticHistory {
        guard FileManager.default.fileExists(atPath: url.path) else { return DiagnosticHistory() }
        let records = try JSONDecoder().decode([DiagnosticEpisode].self, from: Data(contentsOf: url))
        guard Set(records.map(\.id)).count == records.count,
              records.allSatisfy({ $0.start <= $0.peakDate && $0.peakDate <= $0.end }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return DiagnosticHistory(restoring: records, now: now)
    }

    func write(_ episodes: [DiagnosticEpisode]) throws {
        let manager = FileManager.default
        if episodes.isEmpty {
            if manager.fileExists(atPath: url.path) { try manager.removeItem(at: url) }
            return
        }
        try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(episodes).write(to: url, options: .atomic)
    }
}

// Confined to the journal's utility queue. A damaged archive is never overwritten
// without explicit clearing. New episodes remain visible in memory.
final class DiagnosticRecorder: @unchecked Sendable {
    let archive: DiagnosticArchive
    private(set) var history = DiagnosticHistory()
    private(set) var failed = false
    private var unreadable = false
    private var lastWrite = Date.distantPast
    private var dirty = false

    init(url: URL) { archive = DiagnosticArchive(url: url) }

    func load() {
        do {
            history = try archive.read()
            save()
        } catch {
            failed = true
            unreadable = true
        }
    }

    func record(_ sample: Snapshot, health: MacHealthSnapshot) {
        let previous = history.episodes
        history.ingest(sample, health: health)
        guard previous != history.episodes || dirty else { return }
        dirty = true
        let transition = previous.count != history.episodes.count ||
            previous.first?.id != history.episodes.first?.id ||
            zip(previous, history.episodes).contains { $0.state != $1.state }
        if transition || sample.date.timeIntervalSince(lastWrite) >= 60 {
            lastWrite = sample.date
            save()
        }
    }

    func interrupt() {
        history.interrupt()
        save()
    }

    func clear() {
        do {
            try archive.write([])
            history = DiagnosticHistory()
            failed = false
            unreadable = false
            dirty = false
        } catch { failed = true }
    }

    private func save() {
        guard !unreadable else { return }
        do {
            try archive.write(history.episodes)
            dirty = false
            failed = false
        } catch {
            failed = true
            dirty = true
        }
    }
}
