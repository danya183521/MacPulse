import AppKit
import SwiftUI
import Combine

// AppKit даёт точную ширину пункта и доступную с клавиатуры нативную панель.
@MainActor final class StatusBarController: NSObject, ObservableObject, NSPopoverDelegate {
    let item: NSStatusItem
    private let popover = NSPopover()
    private let engine: SamplingEngine
    private let preferences: Preferences
    private var subscriptions = Set<AnyCancellable>()
    var openDashboard: (() -> Void)?
    var openHealth: (() -> Void)?
    var openSettings: (() -> Void)?
    init(engine: SamplingEngine, preferences: Preferences) {
        self.engine = engine; self.preferences = preferences
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        if let button = item.button {
            button.image = PulseMark.image
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            button.target = self; button.action = #selector(togglePanel)
            button.setAccessibilityIdentifier("macpulse-status-item")
        }
        popover.behavior = .transient
        popover.delegate = self
        engine.$snapshot.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateTitle() }.store(in: &subscriptions)
        preferences.$menu.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateTitle() }.store(in: &subscriptions)
        updateTitle()
    }
    private func updateTitle() {
        let title = engine.menuText
        item.button?.title = title.isEmpty ? "" : " " + title
        item.button?.toolTip = L10n.text("MacPulse · Click for details")
        item.button?.setAccessibilityLabel(L10n.text("MacPulse") + " " + title)
    }
    func popoverDidClose(_ notification: Notification) { popover.contentViewController = nil }
    func shutdown() { subscriptions.removeAll(); popover.performClose(nil); NSStatusBar.system.removeStatusItem(item) }
    @objc func togglePanel() {
        guard let button = item.button else { return }
        if popover.isShown { popover.performClose(nil) }
        else {
            popover.contentViewController = NSHostingController(rootView: MenuPanel(engine: engine, preferences: preferences, dashboard: { [weak self] in self?.popover.performClose(nil); self?.openDashboard?() }, health: { [weak self] in self?.popover.performClose(nil); self?.openHealth?() }, settings: { [weak self] in self?.popover.performClose(nil); self?.openSettings?() }))
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }
}

// One template for AppKit and SwiftUI. The menu bar supplies the contrast.
@MainActor enum PulseMark {
    static let image: NSImage = {
        let result = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            let arc = NSBezierPath()
            arc.appendArc(withCenter: NSPoint(x: 9, y: 9), radius: 7.8, startAngle: 75, endAngle: 375)
            arc.lineWidth = 1.7
            arc.lineCapStyle = .round
            arc.stroke()
            NSBezierPath(ovalIn: NSRect(x: 13.3, y: 13.3, width: 2.4, height: 2.4)).fill()
            let trace = NSBezierPath()
            trace.move(to: NSPoint(x: 4, y: 8.5))
            trace.line(to: NSPoint(x: 6.4, y: 8.5))
            trace.line(to: NSPoint(x: 8, y: 12.5))
            trace.line(to: NSPoint(x: 10, y: 5.5))
            trace.line(to: NSPoint(x: 11.6, y: 9))
            trace.line(to: NSPoint(x: 14, y: 9))
            trace.lineWidth = 1.5
            trace.lineJoinStyle = .round
            trace.lineCapStyle = .round
            trace.stroke()
            return true
        }
        result.isTemplate = true
        return result
    }()
}

struct PulseWordmark: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: PulseMark.image).foregroundStyle(Color.accentColor).accessibilityHidden(true)
            Text(verbatim: "MacPulse")
        }
    }
}
