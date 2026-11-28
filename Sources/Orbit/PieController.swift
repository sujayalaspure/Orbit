import AppKit
import Carbon.HIToolbox

/// Owns the panel and the open/select/close lifecycle.
///
/// Interaction model (both modes, no setting needed):
/// - Hold the trigger, point at a slice, release → switch to it.
/// - Tap the trigger (release within `tapThreshold`) → the pie stays open;
///   click a slice, use ←/→ + Return, or 1–9. Esc / click outside / trigger again closes.
///
/// Resource notes: nothing runs while the pie is closed. Mouse monitors and the
/// temporary navigation hot keys exist only while it is visible.
final class PieController {
    private enum State { case hidden, holding(openedAt: TimeInterval), sticky }

    private let tapThreshold: TimeInterval = 0.25
    private let panel = PiePanel()
    private let pieView: PieView
    private let provider = RunningAppsProvider()

    private var state: State = .hidden
    private var apps: [NSRunningApplication] = []
    private var pieCenter: CGPoint = .zero // screen coordinates
    private var monitors: [Any] = []
    private var navHotkeys: [UInt32] = []
    private let haptics = NSHapticFeedbackManager.defaultPerformer

    init() {
        let size = PieView.diameter
        pieView = PieView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        panel.contentView = pieView
        pieView.onClick = { [weak self] in self?.handleClick(insidePanel: true) }
    }

    // MARK: - Trigger

    func triggerPressed() {
        switch state {
        case .hidden: show()
        case .sticky: hide() // pressing the trigger again closes
        case .holding: break
        }
    }

    func triggerReleased() {
        guard case let .holding(openedAt) = state else { return }
        if pieView.selectedIndex != nil {
            commitSelection()
        } else if ProcessInfo.processInfo.systemUptime - openedAt < tapThreshold {
            state = .sticky
        } else {
            hide() // held, then released in the centre: cancel
        }
    }

    // MARK: - Show / hide

    private func show() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let scale = screen?.backingScaleFactor ?? 2

        apps = provider.apps()
        provider.prune(keeping: apps)
        let iconPoints = PieGeometry(count: apps.count, outerRadius: PieView.outerRadius,
                                     deadZoneRadius: PieView.innerRadius)
            .iconSize(radius: (PieView.outerRadius + PieView.innerRadius) / 2, maxSize: PieView.maxIconSize)
        let items = apps.map { app in
            PieItem(title: app.localizedName ?? "App",
                    icon: provider.icon(for: app, points: iconPoints, scale: scale))
        }
        pieView.setItems(items, scale: scale)

        // Centre on the pointer, nudged inward so the whole pie stays on screen.
        let size = PieView.diameter
        var origin = CGPoint(x: mouse.x - size / 2, y: mouse.y - size / 2)
        if let visible = screen?.visibleFrame {
            origin.x = min(max(origin.x, visible.minX), visible.maxX - size)
            origin.y = min(max(origin.y, visible.minY), visible.maxY - size)
        }
        pieCenter = CGPoint(x: origin.x + size / 2, y: origin.y + size / 2)
        panel.setFrameOrigin(origin)
        panel.orderFrontRegardless()

        state = .holding(openedAt: ProcessInfo.processInfo.systemUptime)
        startMonitoring()
        updateSelection(for: mouse)
    }

    private func hide() {
        stopMonitoring()
        panel.orderOut(nil)
        pieView.select(nil)
        apps = []
        state = .hidden
    }

    private func commitSelection() {
        guard let index = pieView.selectedIndex, index < apps.count else { hide(); return }
        let app = apps[index]
        hide()
        activate(app)
    }

    private func activate(_ app: NSRunningApplication) {
        if app.isHidden { app.unhide() }
        if !app.activate(options: [.activateAllWindows]), let url = app.bundleURL {
            // Fallback for when cooperative activation declines a background caller.
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config)
        }
    }

    // MARK: - Input while visible

    private func startMonitoring() {
        let mouseMask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
        let clickMask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]

        // Global monitors see events going to other apps (no permission needed for mouse).
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mouseMask, handler: { [weak self] _ in
            self?.updateSelection(for: NSEvent.mouseLocation)
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: clickMask, handler: { [weak self] _ in
            self?.handleClick(insidePanel: false)
        }) { monitors.append(m) }
        // Local monitor covers movement over our own panel.
        if let m = NSEvent.addLocalMonitorForEvents(matching: mouseMask, handler: { [weak self] event in
            self?.updateSelection(for: NSEvent.mouseLocation)
            return event
        }) { monitors.append(m) }

        // Keyboard: temporary Carbon hot keys, so no Accessibility permission is needed.
        let hk = HotkeyCenter.shared
        func add(_ key: Int, _ action: @escaping () -> Void) {
            let id = hk.register(keyCode: UInt32(key), modifiers: 0, onPress: action)
            if id != 0 { navHotkeys.append(id) }
        }
        add(kVK_Escape) { [weak self] in self?.hide() }
        add(kVK_Return) { [weak self] in self?.commitSelection() }
        add(kVK_ANSI_KeypadEnter) { [weak self] in self?.commitSelection() }
        add(kVK_RightArrow) { [weak self] in self?.step(1) }
        add(kVK_DownArrow) { [weak self] in self?.step(1) }
        add(kVK_LeftArrow) { [weak self] in self?.step(-1) }
        add(kVK_UpArrow) { [weak self] in self?.step(-1) }
        let digitKeys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                         kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        for (i, key) in digitKeys.prefix(apps.count).enumerated() {
            add(key) { [weak self] in
                guard let self else { return }
                self.pieView.select(i)
                self.commitSelection()
            }
        }
    }

    private func stopMonitoring() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        navHotkeys.forEach(HotkeyCenter.shared.unregister)
        navHotkeys.removeAll()
    }

    private func updateSelection(for mouse: CGPoint) {
        let offset = CGPoint(x: mouse.x - pieCenter.x, y: mouse.y - pieCenter.y)
        var index = pieView.geometry.sliceIndex(at: offset)
        // In sticky mode only the pie itself selects, so a click elsewhere just closes.
        if case .sticky = state, hypot(offset.x, offset.y) > PieView.outerRadius + PieView.margin {
            index = nil
        }
        if pieView.select(index), index != nil {
            haptics.perform(.alignment, performanceTime: .now)
        }
    }

    private func step(_ delta: Int) {
        guard !apps.isEmpty else { return }
        if case .holding = state { state = .sticky }
        let current = pieView.selectedIndex ?? (delta > 0 ? -1 : 0)
        let next = (current + delta + apps.count) % apps.count
        pieView.select(next)
    }

    private func handleClick(insidePanel: Bool) {
        if insidePanel, pieView.selectedIndex != nil {
            commitSelection()
        } else {
            hide()
        }
    }
}
