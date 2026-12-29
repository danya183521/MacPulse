import XCTest
@testable import MacPulse

final class MacHealthEngineTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testHealthyIdleMacHasHighScoreAndNoIssues() {
        let engine = MacHealthEngine(defaults: nil)
        let result = engine.evaluate(snapshot(0))
        XCTAssertGreaterThanOrEqual(result.overallScore!, 90)
        XCTAssertTrue(result.activeIssues.isEmpty)
    }

    func testTwoSecondCPUSpikeIsSuppressed() {
        let engine = MacHealthEngine(defaults: nil)
        XCTAssertTrue(engine.evaluate(snapshot(0, cpu: 99)).activeIssues.isEmpty)
        XCTAssertTrue(engine.evaluate(snapshot(2, cpu: 99)).activeIssues.isEmpty)
        XCTAssertTrue(engine.evaluate(snapshot(4, cpu: 8)).activeIssues.isEmpty)
    }

    func testSustainedCPULoadFindsDominantProcess() {
        let engine = MacHealthEngine(defaults: nil)
        let processes = [process(name: "DeveloperTool", cpu: 164, memory: 1_000_000_000), process(name: "Safari", cpu: 12, memory: 500_000_000)]
        var result = MacHealthSnapshot.initial
        for second in stride(from: 0.0, through: 90, by: 15) { result = engine.evaluate(snapshot(second, cpu: 96), processes: processes) }
        let issue = result.activeIssues.first { $0.id == "compute.cpu" }
        XCTAssertNotNil(issue)
        XCTAssertEqual(issue?.rootCause?.name, "DeveloperTool")
        XCTAssertEqual(issue?.rootCause?.confidence, .high)
        XCTAssertLessThan(result.category(.compute).score!, 90)
    }

    func testSustainedCPULoadGroupsSameNamedWorkers() {
        let engine = MacHealthEngine(defaults: nil)
        let processes = [
            process(name: "RenderWorker", cpu: 72, memory: 300_000_000, bundleIdentifier: "local.worker.one"),
            process(name: "RenderWorker", cpu: 69, memory: 300_000_000, bundleIdentifier: "local.worker.two"),
            process(name: "Safari", cpu: 50, memory: 500_000_000)
        ]
        var result = MacHealthSnapshot.initial
        for second in stride(from: 0.0, through: 90, by: 15) { result = engine.evaluate(snapshot(second, cpu: 96), processes: processes) }
        XCTAssertEqual(result.activeIssues.first { $0.id == "compute.cpu" }?.rootCause?.name, "RenderWorker")
        XCTAssertEqual(result.activeIssues.first { $0.id == "compute.cpu" }?.rootCause?.confidence, .high)
    }

    func testHighRAMWithNormalPressureRemainsNormal() {
        let engine = MacHealthEngine(defaults: nil)
        let result = engine.evaluate(snapshot(0, memory: 95, pressure: 1, swap: 120_000_000))
        XCTAssertTrue(result.category(.memory).issues.isEmpty)
        XCTAssertGreaterThanOrEqual(result.category(.memory).score!, 90)
    }

    func testCriticalPressureAndRapidSwapGrowthIsCritical() {
        let engine = MacHealthEngine(defaults: nil)
        _ = engine.evaluate(snapshot(0, memory: 94, pressure: 4, swap: 1_000_000_000))
        let result = engine.evaluate(snapshot(20, memory: 95, pressure: 4, swap: 4_000_000_000), processes: [process(name: "Chrome", cpu: 5, memory: 6_400_000_000)])
        XCTAssertEqual(result.category(.memory).severity, .critical)
        XCTAssertEqual(result.category(.memory).issues.first?.rootCause?.name, "Chrome")
    }

    func testShortTemperatureSpikeDoesNotCreateIssue() {
        let engine = MacHealthEngine(defaults: nil)
        XCTAssertTrue(engine.evaluate(snapshot(0, cpuTemperature: 96)).category(.thermals).issues.isEmpty)
        XCTAssertTrue(engine.evaluate(snapshot(2, cpuTemperature: 55)).category(.thermals).issues.isEmpty)
    }

    func testSustainedHighTemperatureCreatesThermalIssue() {
        let engine = MacHealthEngine(defaults: nil)
        _ = engine.evaluate(snapshot(0, cpuTemperature: 94))
        for t in [15.0, 30, 45, 50] { _ = engine.evaluate(snapshot(t, cpuTemperature: 94)) }
        let result = engine.evaluate(snapshot(70, cpuTemperature: 94))
        XCTAssertFalse(result.category(.thermals).issues.isEmpty)
        XCTAssertLessThan(result.category(.thermals).score!, 90)
    }

    func testTwoSecondBatteryDrainSpikeIsSuppressed() {
        let engine = MacHealthEngine(defaults: nil)
        XCTAssertTrue(engine.evaluate(snapshot(0, batteryPower: -24)).category(.battery).issues.isEmpty)
        XCTAssertTrue(engine.evaluate(snapshot(2, batteryPower: -24)).category(.battery).issues.isEmpty)
        XCTAssertTrue(engine.evaluate(snapshot(4, batteryPower: -6)).category(.battery).issues.isEmpty)
    }

    func testSustainedBatteryDrainRelativeToBaselineDegradesBattery() {
        let engine = MacHealthEngine(defaults: nil)
        for index in 0..<31 { _ = engine.evaluate(snapshot(Double(index * 5), batteryPower: -6)) }
        var result = MacHealthSnapshot.initial
        for second in stride(from: 160.0, through: 280, by: 15) { result = engine.evaluate(snapshot(second, cpu: 82, batteryPower: -16)) }
        XCTAssertNotNil(result.activeIssues.first { $0.id == "battery.drain" })
        XCTAssertLessThan(result.category(.battery).score!, 90)
    }

    func testLowDiskSpaceDegradesStorageImmediately() {
        let engine = MacHealthEngine(defaults: nil)
        let result = engine.evaluate(snapshot(0, storageAvailable: 8_000_000_000, storageTotal: 500_000_000_000))
        XCTAssertNotNil(result.activeIssues.first { $0.id == "storage.low" })
        XCTAssertGreaterThanOrEqual(result.category(.storage).severity, .high)
    }

    func testMultipleIssuesCreateCorrelatedDiagnosis() {
        let engine = MacHealthEngine(defaults: nil)
        let processes = [process(name: "DeveloperTool", cpu: 170, memory: 1_500_000_000, energy: 92), process(name: "Other", cpu: 20, memory: 500_000_000, energy: 8)]
        var result = MacHealthSnapshot.initial
        for second in stride(from: 0.0, through: 90, by: 15) {
            result = engine.evaluate(snapshot(second, cpu: 97, cpuTemperature: 95, thermalState: 2, batteryPower: -24), processes: processes)
        }
        XCTAssertEqual(result.primaryRootCause?.name, "DeveloperTool")
        XCTAssertEqual(result.activeIssues.first { $0.category == .compute }?.title, L10n.text("health.issue.correlatedCompute"))
        // No discharge reference exists during this workload.
        XCTAssertEqual(Set(result.activeIssues.map(\.id)), ["compute.cpu", "thermals.system"])
        XCTAssertEqual(Set(result.losses.map(\.group)), ["compute", "heat"])
        XCTAssertEqual(result.activeIssues.filter { $0.severity >= .high }.map(\.id), ["thermals.system"])
    }

    func testRecoveryClearsIssueAndScoreRisesSmoothly() {
        let engine = MacHealthEngine(defaults: nil)
        var loaded = MacHealthSnapshot.initial
        for second in stride(from: 0.0, through: 90, by: 15) { loaded = engine.evaluate(snapshot(second, cpu: 97)) }
        var recovered = loaded
        for second in stride(from: 105.0, through: 240, by: 15) { recovered = engine.evaluate(snapshot(second, cpu: 8)) }
        XCTAssertNil(recovered.activeIssues.first { $0.id == "compute.cpu" })
        XCTAssertGreaterThan(recovered.overallScore!, loaded.overallScore!)
        XCTAssertLessThanOrEqual(recovered.overallScore!, 100)
    }

    func testRecoveryKeepsTheObservedRootCauseUntilIssueClears() {
        let engine = MacHealthEngine(defaults: nil)
        let load = [process(name: "RenderWorker", cpu: 180, memory: 400_000_000)]
        for second in stride(from: 0.0, through: 90, by: 15) { _ = engine.evaluate(snapshot(second, cpu: 97), processes: load) }
        _ = engine.evaluate(snapshot(105, cpu: 8))
        let recovering = engine.evaluate(snapshot(120, cpu: 8))
        XCTAssertEqual(recovering.activeIssues.first { $0.id == "compute.cpu" }?.rootCause?.name, "RenderWorker")
    }

    func testInsufficientBaselineShowsLearning() {
        let engine = MacHealthEngine(defaults: nil)
        var result = MacHealthSnapshot.initial
        for index in 0..<5 { result = engine.evaluate(snapshot(Double(index * 5))) }
        if case .learning(let samples) = result.baselineState { XCTAssertLessThan(samples, HealthThresholds.baselineMinimumSamples) }
        else { XCTFail("Baseline must still be learning") }
    }

    func testMissingSensorsAreHandledWithoutIssue() {
        let engine = MacHealthEngine(defaults: nil)
        let result = engine.evaluate(Snapshot(date: start))
        XCTAssertTrue(result.activeIssues.isEmpty)
        XCTAssertEqual(result.category(.thermals).severity, .unavailable)
    }

    func testHealthHistoryIsBounded() {
        let engine = MacHealthEngine(defaults: nil)
        for index in 0..<1_000 { _ = engine.evaluate(snapshot(Double(index * 2))) }
        XCTAssertLessThanOrEqual(engine.history.count, HealthThresholds.historyLimit)
        XCTAssertLessThanOrEqual(engine.history.last!.date.timeIntervalSince(engine.history.first!.date), HealthThresholds.historySeconds)
    }

    func testSignificantHealthAlertUsesCooldownAndRecoveryDebounce() {
        var policy = HealthAlertPolicy()
        let issue = HealthIssue(id: "compute.cpu", category: .compute, severity: .high, title: "High CPU", summary: "CPU is high.", duration: 60, evidence: [], rootCause: nil, recommendation: nil)
        let active = health(at: 0, issues: [issue])
        XCTAssertEqual(policy.evaluate(active).count, 1)
        XCTAssertTrue(policy.evaluate(health(at: 10, issues: [issue])).isEmpty)
        var restored = health(at: 20, issues: [])
        restored.recoveredIDs = ["compute.cpu"]
        XCTAssertEqual(policy.evaluate(restored).first?.id, "health.recovered.compute.cpu")
        XCTAssertTrue(policy.evaluate(restored).isEmpty)
    }

    func testInvalidNativeValuesAreExcluded() {
        let sample = Snapshot(values: ["cpu": 101, "gpu": .nan, "anePower": 1000, "batteryPower": -12,
                                      "diskRead": -1, "storageAvailable": 12, "storageTotal": 10,
                                      "pressure": 3, "cpuTemperature": 0]).validated
        XCTAssertEqual(sample.values, ["batteryPower": -12, "storageTotal": 10])
        XCTAssertEqual(Metric.memoryUsed.format(Double(Int64.max)), "—")
    }

    func testMissingAndPartialScores() {
        let engine = MacHealthEngine(defaults: nil)
        XCTAssertNil(MacHealthSnapshot.initial.overallScore)
        let empty = engine.evaluate(Snapshot(date: start, values: ["pressure": .nan, "thermalState": .infinity, "cpu": -1]))
        XCTAssertEqual(empty.overallSeverity, .unavailable)
        XCTAssertTrue(empty.categories.allSatisfy { $0.score == nil })
        let partial = engine.evaluate(Snapshot(date: start.addingTimeInterval(1), values: ["storageAvailable": 1e9]))
        XCTAssertNil(partial.overallScore)
        XCTAssertEqual(partial.category(.storage).severity, .critical)
        XCTAssertTrue(engine.history.isEmpty)
    }

    func testRecoveryRequiresContinuousNormalEvidence() {
        let engine = MacHealthEngine(defaults: nil)
        var policy = HealthAlertPolicy()
        func step(_ t: Double, _ free: Double) -> [AlertEvent] {
            policy.evaluate(engine.evaluate(snapshot(t, storageAvailable: free * 1e9)))
        }
        XCTAssertEqual(step(0, 2).count, 1)
        XCTAssertTrue(step(10, 100).isEmpty)
        // With R = 25 GB, 27 GB lies inside the new 25–30 GB hysteresis band.
        XCTAssertTrue(step(20, 27).isEmpty)
        XCTAssertTrue(step(30, 100).isEmpty)
        XCTAssertTrue(step(45, 100).isEmpty)
        XCTAssertEqual(step(60, 100).first?.id, "health.recovered.storage.low")
    }

    func testMissingSensorAndClockGapCannotRecoverOrSustain() {
        let engine = MacHealthEngine(defaults: nil)
        var policy = HealthAlertPolicy()
        for t in [0.0, 15, 30, 45, 60] { _ = policy.evaluate(engine.evaluate(snapshot(t, cpu: 96))) }
        var missing = snapshot(65)
        missing.values["cpu"] = nil
        XCTAssertTrue(policy.evaluate(engine.evaluate(missing)).isEmpty)
        for t in [70.0, 85, 100, 115] { XCTAssertTrue(policy.evaluate(engine.evaluate(snapshot(t))).isEmpty) }
        for t in [200.0, 300, 290] { XCTAssertTrue(engine.evaluate(snapshot(t, cpu: 99)).activeIssues.isEmpty) }
    }

    func testCustomAndHealthShareCooldown() {
        var custom = AlertPolicy()
        var policy = HealthAlertPolicy()
        let engine = MacHealthEngine(defaults: nil)
        var ids: [String] = []
        for t in stride(from: 0.0, through: 105, by: 15) {
            let sample = snapshot(t, cpuTemperature: 94, storageAvailable: 8e9)
            ids += custom.evaluate(sample, temperature: 90, battery: 15, storage: 15, healthSent: policy.sent).map(\.id)
            ids += policy.evaluate(engine.evaluate(sample), customSent: custom.sent).map(\.id)
        }
        XCTAssertEqual(ids, ["health.storage.low", "temperature"])
    }

    func testHistoryBreaksAtMissingSample() {
        let engine = MacHealthEngine(defaults: nil)
        _ = engine.evaluate(snapshot(0))
        _ = engine.evaluate(Snapshot(date: start.addingTimeInterval(2)))
        _ = engine.evaluate(snapshot(4))
        XCTAssertEqual(engine.history.map(\.segment), [0, 1])
        XCTAssertEqual(engine.history.map(\.overallScore), [100, 100])
    }

    func testCoolGPUCannotRecoverMissingHotCPU() {
        let engine = MacHealthEngine(defaults: nil)
        var policy = HealthAlertPolicy()
        for t in stride(from: 0.0, through: 45, by: 15) {
            _ = policy.evaluate(engine.evaluate(snapshot(t, cpuTemperature: 102)))
        }
        for t in stride(from: 60.0, through: 120, by: 15) {
            var sample = snapshot(t)
            sample.values["cpuTemperature"] = nil
            let result = engine.evaluate(sample)
            XCTAssertNil(result.overallScore)
            XCTAssertNil(result.category(.thermals).score)
            XCTAssertTrue(policy.evaluate(result).isEmpty)
        }
        XCTAssertNotNil(engine.evaluate(snapshot(125)).overallScore)
    }

    func testSwapLossCannotConfirmRecovery() {
        let engine = MacHealthEngine(defaults: nil)
        _ = engine.evaluate(snapshot(0))
        _ = engine.evaluate(snapshot(10, swap: 4e9))
        // A short swap jump cannot override green system pressure.
        XCTAssertEqual(engine.evaluate(snapshot(25, swap: 4e9)).category(.memory).severity, .excellent)
        for t in [40.0, 55, 70] {
            var sample = snapshot(t)
            sample.values["swap"] = nil
            let result = engine.evaluate(sample)
            XCTAssertTrue(result.recoveredIDs.isEmpty)
            XCTAssertNil(result.category(.memory).score)
        }
    }

    func testPIDReuseBreaksHistory() {
        let original = process(name: "worker", cpu: 5, memory: 10)
        let reused = process(name: "worker", cpu: 2, memory: 20, started: start.addingTimeInterval(10))
        XCTAssertEqual(original.pid, reused.pid)
        XCTAssertTrue(original.continues(original))
        XCTAssertFalse(reused.continues(original))
    }

    func testGenerationAndFreshness() {
        var session = SamplingSession()
        let old = session.generation
        XCTAssertTrue(session.accepts(old, date: start, last: nil, now: start))
        session.invalidate()
        XCTAssertFalse(session.accepts(old, date: start, last: nil, now: start))
        XCTAssertFalse(session.accepts(session.generation, date: start, last: start, now: start))
        XCTAssertFalse(session.accepts(session.generation, date: start, last: nil, now: start.addingTimeInterval(21)))
        let before = Snapshot(date: start, values: ["uptime": 1])
        XCTAssertFalse(Snapshot(date: start.addingTimeInterval(10), values: ["uptime": 3]).follows(before))
    }

    func testCustomStorageResetsOnGapAndThresholdChange() {
        var policy = AlertPolicy()
        func step(_ t: Double, _ threshold: Double) -> [AlertEvent] {
            policy.evaluate(snapshot(t, storageAvailable: 45e9), temperature: 90, battery: 15, storage: threshold)
        }
        XCTAssertTrue(step(0, 60).isEmpty)
        XCTAssertTrue(step(120, 60).isEmpty)
        XCTAssertTrue(step(135, 50).isEmpty)
        XCTAssertTrue(step(150, 50).isEmpty)
        XCTAssertEqual(step(165, 50).first?.id, "storage")
    }

    func testWidgetAgeUsesSampleDate() {
        let widget = WidgetSnapshot(date: start, cpu: nil, memory: nil, battery: nil, temperature: nil)
        XCTAssertTrue(widget.isStale(at: start.addingTimeInterval(-1)))
        XCTAssertFalse(widget.isStale(at: start.addingTimeInterval(899)))
        XCTAssertTrue(widget.isStale(at: start.addingTimeInterval(900)))
        #if !MACPULSE_SIGNED
        XCTAssertFalse(WidgetSnapshot.isConfigured)
        #endif
    }

    func testCalibrationSweep() {
        for total in [256.0, 1000] {
            var last = 100.0
            for i in 0...3000 {
                let free = Double(i) / 100
                let loss = HealthScore.storage(free, total: total)
                XCTAssertTrue((0...100).contains(loss))
                XCTAssertLessThanOrEqual(loss, last)
                if i > 0 { XCTAssertLessThan(last - loss, 0.6) }
                last = loss
            }
            let engine = MacHealthEngine(defaults: nil)
            var scores = [Int]()
            for (i, free) in [25.0, 20, 19, 15, 10, 5, 2, 1, 0].enumerated() {
                let result = engine.evaluate(snapshot(Double(i), storageAvailable: free * 1e9, storageTotal: total * 1e9))
                scores.append(result.overallScore!)
                XCTAssertEqual(100 - result.overallScore!, result.losses.reduce(0) { $0 + $1.points })
            }
            print("SSD GB", total, scores)
            let expected = total == 256 ? [100,100,99,96,89,74,56,49,5] : [100,98,97,93,84,69,54,44,5]
            XCTAssertEqual(scores, expected)
            XCTAssertEqual(Set([scores[2], scores[4], scores[5], scores[7]]).count, 4)
            XCTAssertEqual(scores.last, 5)
        }
        XCTAssertEqual(HealthScore.storage(20, total: nil), 0)
        XCTAssertEqual(HealthScore.storage(10, total: nil), 10)
        XCTAssertEqual(HealthScore.storage(45, total: 2000), 0)
    }

    func testElapsedLoadAndDuplicateEvidence() {
        for interval in [1, 2, 5, 10] {
            let engine = MacHealthEngine(defaults: nil)
            var result = MacHealthSnapshot.initial
            for t in stride(from: 0, through: 120, by: interval) {
                var sample = snapshot(Double(t), cpu: 100, memory: 95, swap: 10e9)
                sample.values["gpu"] = 100
                sample.values["diskRead"] = 2e9
                result = engine.evaluate(sample)
            }
            XCTAssertEqual(result.overallScore, 84)
            XCTAssertEqual(result.category(.memory).score, 100)
            XCTAssertEqual(result.losses.map(\.points).sorted(), [0, 16])
            XCTAssertLessThan(result.category(.compute).severity, .critical)
        }
    }

    func testIndependentLossAttribution() {
        for free in stride(from: 0.0, through: 25, by: 0.25) {
            let result = MacHealthEngine(defaults: nil).evaluate(snapshot(0, pressure: 4, thermalState: 3, storageAvailable: free * 1e9))
            XCTAssertEqual(result.overallSeverity, .critical)
            XCTAssertLessThanOrEqual(result.overallScore!, 6)
            XCTAssertEqual(100 - result.overallScore!, result.losses.reduce(0) { $0 + $1.points })
            XCTAssertTrue(result.losses.allSatisfy { $0.points >= 0 })
        }
    }

    func testSensorLossBeforeAlertAndIncompleteRecovery() {
        let engine = MacHealthEngine(defaults: nil)
        var result = MacHealthSnapshot.initial
        for t in [0.0, 10, 20] {
            var sample = snapshot(t)
            sample.values["gpu"] = 100
            result = engine.evaluate(sample)
        }
        XCTAssertFalse(result.losses.isEmpty)
        XCTAssertTrue(result.activeIssues.isEmpty)
        var missing = snapshot(30)
        missing.values["gpu"] = nil
        XCTAssertNil(engine.evaluate(missing).overallScore)
        XCTAssertEqual(engine.evaluate(snapshot(40)).overallScore, 100)
        _ = engine.evaluate(snapshot(50, storageAvailable: 1e9))
        for t in [60.0, 75, 90] {
            var sample = snapshot(t)
            sample.values["pressure"] = nil
            XCTAssertTrue(engine.evaluate(sample).recoveredIDs.isEmpty)
        }
        XCTAssertTrue(engine.evaluate(snapshot(100)).recoveredIDs.isEmpty)
    }

    func testIndependentMonotonicityAndFractionalRounding() {
        for pressure in [1.0, 2, 4] {
            var previous = 100
            for free in stride(from: 25.0, through: 0, by: -0.25) {
                let result = MacHealthEngine(defaults: nil).evaluate(snapshot(0, pressure: pressure, storageAvailable: free * 1e9))
                XCTAssertLessThanOrEqual(result.overallScore!, previous)
                previous = result.overallScore!
                XCTAssertEqual(100 - previous, result.losses.reduce(0) { $0 + $1.points })
            }
        }
    }

    func testCriticalSignalsAndCombinedReserve() {
        let engine = MacHealthEngine(defaults: nil)
        let critical = engine.evaluate(snapshot(0, pressure: 4))
        XCTAssertEqual(critical.overallScore, 25)
        XCTAssertEqual(critical.overallSeverity, .critical)
        XCTAssertEqual(engine.evaluate(snapshot(5, thermalState: 2)).overallScore, 50)
        XCTAssertEqual(engine.evaluate(snapshot(10, thermalState: 3)).overallScore, 20)
        let mixed = engine.evaluate(snapshot(15, pressure: 4, storageAvailable: 1e9))
        XCTAssertEqual(mixed.overallScore, 11)
        XCTAssertEqual(mixed.losses.map(\.points), [75, 14])
        XCTAssertEqual(mixed.category(.storage).score, 44)
        XCTAssertEqual(engine.history.last?.overallScore, mixed.overallScore)
        print("Mixed pressure + storage", mixed.overallScore!, mixed.losses.map(\.points))
    }

    func testSwapNeedsTimeAndScalesWithRAM() {
        func loss(_ total: Double, _ duration: Int) -> Double {
            let engine = MacHealthEngine(defaults: nil)
            var result = MacHealthSnapshot.initial
            for t in stride(from: 0, through: duration, by: 10) {
                var sample = snapshot(Double(t), pressure: 2, swap: 1e9 + Double(t) * 1e7)
                sample.values["memoryTotal"] = total
                result = engine.evaluate(sample)
            }
            return result.losses.first!.raw
        }
        XCTAssertEqual(loss(16e9, 60), 27.5)
        XCTAssertEqual(loss(16e9, 120), 58.75)
        XCTAssertEqual(loss(32e9, 120), 49.375)
    }

    func testDischargeCalibrationAndLoadContext() {
        for step in [1, 2, 5, 10] {
            let engine = MacHealthEngine(defaults: nil)
            var result = MacHealthSnapshot.initial
            for t in stride(from: 0, through: 220, by: step) {
                result = engine.evaluate(snapshot(Double(t), batteryPower: t <= 120 ? -6 : -15.75))
            }
            XCTAssertEqual(result.overallScore, 80)
            XCTAssertEqual(result.losses.first?.id, "drain")
            var ac = snapshot(225, batteryPower: -30)
            ac.values["externalPower"] = 1
            XCTAssertEqual(engine.evaluate(ac).overallScore, 100)
            for t in stride(from: 230.0, through: 350, by: 10) {
                XCTAssertTrue(engine.evaluate(snapshot(t, batteryPower: -30)).losses.isEmpty)
            }
            engine.resetSession()
            for t in stride(from: 0.0, through: 240, by: 10) {
                result = engine.evaluate(snapshot(t, cpu: t <= 120 ? 8 : 100, batteryPower: t <= 120 ? -6 : -30))
            }
            XCTAssertEqual(result.overallScore, 84)
        }
    }

    func testThermalSpikeAndSharedHeat() {
        let engine = MacHealthEngine(defaults: nil)
        XCTAssertEqual(engine.evaluate(snapshot(0, cpuTemperature: 105)).overallScore, 100)
        XCTAssertEqual(engine.evaluate(snapshot(2, cpuTemperature: 105)).overallScore, 100)
        var result = MacHealthSnapshot.initial
        for t in stride(from: 10.0, through: 130, by: 10) {
            var sample = snapshot(t, cpuTemperature: 95, thermalState: 2)
            sample.values["batteryTemperature"] = 45
            result = engine.evaluate(sample)
        }
        XCTAssertEqual(result.overallScore, 30)
        XCTAssertEqual(result.losses.map(\.points), [70, 0, 0])
        XCTAssertEqual(result.category(.battery).score, 80)
        XCTAssertEqual(result.losses.filter(\.duplicate).count, 2)
    }

    func testFractionalScoreAndFallback() {
        let engine = MacHealthEngine(defaults: nil)
        var sample = snapshot(0, storageAvailable: 19e9)
        sample.values["storageTotal"] = nil
        let result = engine.evaluate(sample)
        XCTAssertEqual(result.losses.first!.raw, 0.5, accuracy: 1e-10)
        sample.values["cpu"] = nil
        let partial = engine.evaluate(sample)
        XCTAssertNil(partial.overallScore)
        XCTAssertEqual(partial.losses.first?.id, "storage")
        for knot in [0.05, 0.25, 0.5, 0.8, 1] {
            let x = knot * 25
            XCTAssertEqual(HealthScore.storage(x - 1e-8, total: 1000),
                           HealthScore.storage(x + 1e-8, total: 1000), accuracy: 0.00001)
        }
    }

    func testOrdinaryWorkIsNotAnAlarm() {
        let engine = MacHealthEngine(defaults: nil)
        var alerts = HealthAlertPolicy()
        var result = MacHealthSnapshot.initial
        for t in stride(from: 0, through: 340, by: 5) {
            let busy = t >= 160
            var sample = snapshot(Double(t), cpu: busy ? 100 : 5, batteryPower: busy ? -32 : -6)
            sample.values["gpu"] = busy ? 100 : 5
            sample.values["anePower"] = busy ? 5 : 0.1
            sample.values["diskRead"] = busy ? 2e9 : 0
            result = engine.evaluate(sample)
            XCTAssertTrue(alerts.evaluate(result).isEmpty)
            XCTAssertFalse(result.activeIssues.contains { $0.id == "battery.drain" || $0.severity >= .high })
        }
        XCTAssertEqual(result.overallScore, 84)
        XCTAssertEqual(result.category(.storage).score, 100)
        XCTAssertEqual(result.category(.storage).severity, .excellent)
        XCTAssertTrue(Set(result.activeIssues.map(\.id)).isSuperset(of: ["compute.cpu", "compute.gpu", "compute.ane", "storage.activity"]))
    }

    func testGreenSwapGrowthAndPressureAlertDelay() {
        let engine = MacHealthEngine(defaults: nil)
        var alerts = HealthAlertPolicy()
        for t in stride(from: 0, through: 120, by: 10) {
            let result = engine.evaluate(snapshot(Double(t), swap: 1e9 + Double(t) * 25e6))
            XCTAssertEqual(result.overallScore, 100)
            XCTAssertTrue(result.activeIssues.isEmpty)
            XCTAssertTrue(alerts.evaluate(result).isEmpty)
            if t == 120 { XCTAssertTrue(result.category(.memory).evidence.contains { $0.id == "swap-growth" }) }
        }
        for t in [125.0, 135, 140] {
            let result = engine.evaluate(snapshot(t, pressure: 4, swap: 4e9))
            XCTAssertEqual(result.activeIssues.first?.severity, .critical)
            XCTAssertEqual(result.overallSeverity, .critical)
            XCTAssertEqual(alerts.evaluate(result).count, t == 140 ? 1 : 0)
        }
    }

    func testIdleDrainRequiresReferenceAndContinuousEvidence() {
        for calibrated in [true, false] {
            let engine = MacHealthEngine(defaults: nil)
            var policy = HealthAlertPolicy()
            var events = [String]()
            for t in stride(from: 0, through: 240, by: 5) {
                let result = engine.evaluate(snapshot(Double(t), batteryPower: calibrated && t <= 120 ? -6 : -32))
                events += policy.evaluate(result).map(\.id)
                if t == 240 { XCTAssertEqual(result.overallScore, calibrated ? 65 : 100) }
            }
            XCTAssertEqual(events, calibrated ? ["health.battery.drain"] : [])
        }
    }

    func testIdleDrainStopsWhenWorkOrChargingStarts() {
        let engine = MacHealthEngine(defaults: nil)
        var policy = HealthAlertPolicy()
        for t in stride(from: 0, through: 240, by: 5) {
            _ = policy.evaluate(engine.evaluate(snapshot(Double(t), batteryPower: t <= 120 ? -6 : -32)))
        }
        for t in stride(from: 245, through: 325, by: 5) {
            var sample = snapshot(Double(t), cpu: t < 280 ? 100 : 8, batteryPower: -32)
            sample.values["charging"] = t < 280 ? 0 : 1
            let result = engine.evaluate(sample)
            XCTAssertFalse(result.activeIssues.contains { $0.id == "battery.drain" })
            XCTAssertTrue(policy.evaluate(result).isEmpty)
        }
    }

    func testMemoryNotificationRecoveryAndBatteryThresholdRemainIndependent() {
        let engine = MacHealthEngine(defaults: nil)
        var policy = HealthAlertPolicy()
        var custom = AlertPolicy()
        var ids = [String]()
        for t in stride(from: 0, through: 50, by: 5) {
            var sample = snapshot(Double(t), pressure: t < 20 ? 4 : 1)
            sample.values["battery"] = 10
            let result = engine.evaluate(sample)
            ids += policy.evaluate(result).map(\.id)
            ids += custom.evaluate(sample, temperature: 90, battery: 15, storage: 10).map(\.id)
            if t >= 20 {
                XCTAssertEqual(result.overallScore, 100)
                XCTAssertTrue(result.activeIssues.isEmpty)
            }
        }
        XCTAssertEqual(ids, ["health.memory.pressure", "battery", "health.recovered.memory.pressure"])
    }

    func testKnownReserveLossDoesNotSwitchToHealthyFallback() {
        let engine = MacHealthEngine(defaults: nil)
        let known = engine.evaluate(snapshot(0, storageAvailable: 22e9))
        XCTAssertEqual(known.overallScore, 99)
        var missing = snapshot(5, storageAvailable: 22e9)
        missing.values["storageTotal"] = nil
        XCTAssertNil(engine.evaluate(missing).overallScore)
        let restored = engine.evaluate(snapshot(10, storageAvailable: 22e9))
        XCTAssertEqual(restored.overallScore, known.overallScore)
        XCTAssertTrue(restored.recoveredIDs.isEmpty)
        XCTAssertEqual(MacHealthEngine(defaults: nil).evaluate(missing).overallScore, 100)
    }

    func testLostContextDoesNotImproveScore() {
        for key in ["storageTotal", "memoryTotal", "swap", "gpu", "externalPower", "batteryPower", "charging"] {
            let engine = MacHealthEngine(defaults: nil)
            var sample = Snapshot()
            for t in stride(from: 0, through: 240, by: 10) {
                let memory = key == "memoryTotal" || key == "swap"
                sample = snapshot(Double(t), pressure: memory ? 2 : 1, swap: 1e9 + Double(t) * 1e7,
                                  batteryPower: t <= 120 ? -6 : -32, storageAvailable: 22e9)
                sample.values["charging"] = 0
                _ = engine.evaluate(sample)
            }
            sample.values[key] = nil
            for _ in 0..<4 {
                sample.date.addTimeInterval(10)
                let partial = engine.evaluate(sample)
                XCTAssertNil(partial.overallScore, key)
                XCTAssertTrue(partial.recoveredIDs.isEmpty)
            }
        }
    }

    func testDiagnosticsPressureAndRecovery() {
        let engine = MacHealthEngine(defaults: nil)
        var history = DiagnosticHistory()
        for t in stride(from: 0, through: 80, by: 5) {
            let sample = snapshot(Double(t), pressure: t < 5 || t >= 50 ? 1 : t < 30 ? 2 : 4, swap: 1e9 + Double(t) * 1e7)
            history.ingest(sample, health: engine.evaluate(sample))
            XCTAssertEqual(history.episodes.count, t < 20 ? 0 : 1)
        }
        let event = history.episodes.first!
        XCTAssertEqual(event.state, .recovered)
        XCTAssertEqual(event.duration, 75)
        XCTAssertEqual(event.before, 1)
        XCTAssertEqual(event.initial, 2)
        XCTAssertEqual(event.peak, 4)
        XCTAssertEqual(event.latest, 1)
        XCTAssertEqual(event.swapGrowth, 0.75)
    }

    func testDiagnosticsStorageDropAndDeduplication() {
        for step in [1, 2, 5, 10] {
            let engine = MacHealthEngine(defaults: nil)
            var history = DiagnosticHistory()
            for t in stride(from: 0, through: 120, by: step) {
                let free = t < 10 || t >= 90 ? 100.0 : t < 60 ? 94 : 80
                let sample = snapshot(Double(t), storageAvailable: free * 1e9)
                history.ingest(sample, health: engine.evaluate(sample))
            }
            XCTAssertEqual(history.episodes.count, 1)
            XCTAssertEqual(history.episodes.first?.before, 100)
            XCTAssertEqual(history.episodes.first?.peak, 80)
            XCTAssertEqual(history.episodes.first?.state, .recovered)
        }
    }

    func testDiagnosticsGapsAndSensorLoss() {
        let engine = MacHealthEngine(defaults: nil)
        var history = DiagnosticHistory()
        for t in [0.0, 10, 20, 100, 110, 120, 130] {
            var sample = snapshot(t, pressure: 4)
            if t == 130 { sample.values["pressure"] = nil }
            history.ingest(sample, health: engine.evaluate(sample))
        }
        XCTAssertEqual(history.episodes.map(\.state), [.interrupted, .interrupted])
        XCTAssertEqual(history.episodes.map(\.duration), [20, 20])
    }

    func testDiagnosticsWorkAndSpikesAreQuiet() {
        let engine = MacHealthEngine(defaults: nil)
        var history = DiagnosticHistory()
        for t in stride(from: 0, through: 360, by: 5) {
            let busy = t > 120
            var sample = snapshot(Double(t), cpu: busy ? 100 : 5, pressure: t == 30 ? 4 : 1,
                                  cpuTemperature: t == 50 ? 100 : 50, batteryPower: busy ? -32 : -6,
                                  storageAvailable: t == 90 ? 50e9 : 100e9)
            sample.values["diskRead"] = 2e9
            history.ingest(sample, health: engine.evaluate(sample))
        }
        XCTAssertTrue(history.episodes.isEmpty)
    }

    func testDiagnosticsDrainAndHeat() {
        let engine = MacHealthEngine(defaults: nil)
        var history = DiagnosticHistory()
        for t in stride(from: 0, through: 300, by: 5) {
            let high = t > 120 && t < 250
            var sample = snapshot(Double(t), cpuTemperature: high ? 95 : 50, batteryPower: high ? -32 : -6)
            sample.values["battery"] = 80 - Double(t) / 60
            history.ingest(sample, health: engine.evaluate(sample))
        }
        XCTAssertEqual(Set(history.episodes.map(\.kind)), [.heat, .drain])
        XCTAssertTrue(history.episodes.allSatisfy { $0.state == .recovered })
        XCTAssertEqual(history.episodes.first { $0.kind == .heat }?.peakTemperature, 95)
        XCTAssertEqual(history.episodes.first { $0.kind == .heat }?.peak, 95)
        XCTAssertEqual(history.episodes.first { $0.kind == .drain }?.peak, 32)
    }

    func testDiagnosticsInterruptedTemperatureAndBatteryHeat() {
        let engine = MacHealthEngine(defaults: nil)
        var history = DiagnosticHistory()
        for t in stride(from: 0, through: 110, by: 10) {
            var sample = snapshot(Double(t), cpuTemperature: 97)
            if t >= 60 { sample.values["cpuTemperature"] = nil }
            sample.values["batteryTemperature"] = t < 80 ? 46 : 34
            history.ingest(sample, health: engine.evaluate(sample))
        }
        XCTAssertEqual(history.episodes.count, 2)
        XCTAssertEqual(history.episodes.first { $0.kind == .heat }?.state, .interrupted)
        XCTAssertEqual(history.episodes.first { $0.kind == .batteryHeat }?.state, .recovered)
    }

    func testDiagnosticsRecorderCheckpointsAndRangeOverlap() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("history.json")
        let recorder = DiagnosticRecorder(url: file)
        let engine = MacHealthEngine(defaults: nil)
        for t in stride(from: 0, through: 80, by: 10) {
            let sample = snapshot(Double(t), thermalState: 2)
            recorder.record(sample, health: engine.evaluate(sample))
        }
        let checkpoint = try recorder.archive.read(now: start.addingTimeInterval(80))
        XCTAssertEqual(checkpoint.episodes.first?.duration, 60)
        recorder.interrupt()
        let restored = try recorder.archive.read(now: start.addingTimeInterval(80))
        XCTAssertEqual(restored.episodes.first?.duration, 80)
        XCTAssertEqual(DiagnosticHistory.visible(restored.episodes, days: 1, now: start.addingTimeInterval(86450)).count, 1)
        XCTAssertTrue(DiagnosticHistory.visible(restored.episodes, days: 1, now: start.addingTimeInterval(86481)).isEmpty)
    }

    func testDiagnosticsArchiveRestartAndClear() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("history.json")
        let recorder = DiagnosticRecorder(url: file)
        let engine = MacHealthEngine(defaults: nil)
        var sample = snapshot(0, thermalState: 2)
        sample.date = Date()
        sample.info["secret"] = "/private/example"
        recorder.load()
        recorder.record(sample, health: engine.evaluate(sample))
        XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains("private"))
        let restored = DiagnosticRecorder(url: file)
        restored.load()
        XCTAssertEqual(restored.history.episodes.first?.state, .interrupted)
        XCTAssertFalse(restored.failed)
        try Data("broken".utf8).write(to: file)
        let broken = DiagnosticRecorder(url: file)
        broken.load()
        broken.record(sample, health: engine.evaluate(sample))
        XCTAssertTrue(broken.failed)
        XCTAssertEqual(try Data(contentsOf: file), Data("broken".utf8))
        broken.clear()
        XCTAssertFalse(broken.failed)
        XCTAssertTrue(broken.history.episodes.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testDiagnosticsRangeAndBounds() {
        let engine = MacHealthEngine(defaults: nil)
        var history = DiagnosticHistory()
        for i in 0..<205 {
            let sample = snapshot(Double(i * 60), thermalState: 2)
            history.ingest(sample, health: engine.evaluate(sample))
        }
        XCTAssertEqual(history.episodes.count, 200)
        let later = start.addingTimeInterval(2 * 86400)
        XCTAssertTrue(DiagnosticHistory.visible(history.episodes, days: 1, now: later).isEmpty)
        XCTAssertEqual(DiagnosticHistory.visible(history.episodes, days: 7, now: later).count, 200)
        let expired = DiagnosticHistory(restoring: history.episodes, now: start.addingTimeInterval(31 * 86400))
        XCTAssertTrue(expired.episodes.isEmpty)
    }

    private func snapshot(
        _ seconds: Double,
        cpu: Double = 8,
        memory: Double = 55,
        pressure: Double = 1,
        swap: Double = 100_000_000,
        cpuTemperature: Double = 52,
        thermalState: Double = 0,
        batteryPower: Double = -6,
        storageAvailable: Double = 250_000_000_000,
        storageTotal: Double = 500_000_000_000
    ) -> Snapshot {
        Snapshot(date: start.addingTimeInterval(seconds), values: [
            "cpu": cpu,
            "gpu": 5,
            "memory": memory,
            "memoryTotal": 16_000_000_000,
            "pressure": pressure,
            "swap": swap,
            "compressed": 500_000_000,
            "cpuTemperature": cpuTemperature,
            "gpuTemperature": 45,
            "thermalState": thermalState,
            "battery": 70,
            "batteryHealth": 85,
            "batteryTemperature": 31,
            "batteryPower": batteryPower,
            "externalPower": 0,
            "storageAvailable": storageAvailable,
            "storageTotal": storageTotal,
            "diskRead": 2_000_000,
            "diskWrite": 1_000_000
        ])
    }

    private func process(name: String, cpu: Double, memory: UInt64, energy: Double = 20, disk: Double = 0, bundleIdentifier: String? = nil, started: Date? = nil) -> ProcessRecord {
        ProcessRecord(pid: Int32(abs((name + (bundleIdentifier ?? "")).hashValue % 30_000) + 100), name: name, executablePath: nil, bundleIdentifier: bundleIdentifier, isApplication: true, isUserProcess: true, parentPID: 1, startDate: started ?? start, cpuPercent: cpu, memoryBytes: memory, energyScore: energy, networkDownload: nil, networkUpload: nil, diskReadRate: disk, diskWriteRate: 0, diskReadBytes: nil, diskWriteBytes: nil, threadCount: 4, processState: "running")
    }

    private func health(at seconds: Double, issues: [HealthIssue]) -> MacHealthSnapshot {
        MacHealthSnapshot(overallScore: issues.isEmpty ? 95 : 50, overallSeverity: issues.isEmpty ? .excellent : .high, overallTitle: "", summary: "", categories: [], activeIssues: issues, primaryRootCause: nil, secondaryFactors: [], recommendations: [], timestamp: start.addingTimeInterval(seconds), baselineState: .ready(samples: 100))
    }
}
