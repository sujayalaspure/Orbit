import AppKit
import Carbon.HIToolbox

/// Owns the panel and the open/select/close lifecycle.
///
/// Interaction model:
/// - Keep holding the trigger, point at a slice (or press 1–9 / arrow keys), release → switch to it.
/// - Release without a selection, press Esc, or click outside → the pie closes.
/// - Clicking a slice while holding also switches.
/// - Tab or scrolling switches between the Running ring and the Launcher ring
///   (pinned apps, folders, files, websites), if the launcher is enabled.
///
/// Resource notes: nothing runs while the pie is closed. Mouse monitors and the
/// temporary navigation hot keys exist only while it is visible.
final class PieController {
    private enum State { case hidden, holding }
    private enum Ring { case running, launcher }

    private let panel = PiePanel()
    private let pieView: PieView
    private let provider = RunningAppsProvider()
    private let sounds = SoundPlayer()
    private let haptics = NSHapticFeedbackManager.defaultPerformer

    private var state: State = .hidden
    private var ring: Ring = .running
    private var apps: [NSRunningApplication] = []          // Running ring
    private var pinned: [LauncherItem] = []                 // Launcher ring
    private var itemCount: Int { ring == .running ? apps.count : pinned.count }
    private var screenScale: CGFloat = 2
    private var scrollAccumulator: CGFloat = 0
    private var lastRingSwitch: TimeInterval = 0
    private var pieCenter: CGPoint = .zero   // screen coordinates
    private var flickOrigin: CGPoint = .zero // pointer position when the pie opened
    private var pointerMoved = false // no mouse selection until the pointer moves after opening
    private var monitors: [Any] = []
    private var navHotkeys: [UInt32] = []
    private var digitHotkeys: [UInt32] = []

    init() {
        let size = PieView.diameter
        pieView = PieView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        panel.contentView = pieView
        pieView.onClick = { [weak self] in self?.handleClick(insidePanel: true) }
    }

    // MARK: - Trigger

    func triggerPressed() {
        if case .hidden = state { show() }
    }

    /// A key the pie doesn't use was pressed while it's open: close without acting.
    func dismiss() { hide() }

    func triggerReleased() {
        guard case .holding = state else { return }
        if pieView.selectedIndex != nil {
            commitSelection()
        } else {
            hide() // released without choosing an app: dismiss
        }
    }

    // MARK: - Show / hide

    private func show() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        screenScale = screen?.backingScaleFactor ?? 2
        let settings = Settings.shared
        ring = .running // always opens on Running apps
        loadRing()

        // Centre on the pointer (or the screen), nudged inward so the whole pie stays on screen.
        let size = PieView.diameter
        let anchor: CGPoint
        switch settings.piePosition {
        case .mouse: anchor = mouse
        case .screenCenter:
            let f = screen?.visibleFrame ?? .zero
            anchor = CGPoint(x: f.midX, y: f.midY)
        }
        var origin = CGPoint(x: anchor.x - size / 2, y: anchor.y - size / 2)
        if let visible = screen?.visibleFrame {
            origin.x = min(max(origin.x, visible.minX), visible.maxX - size)
            origin.y = min(max(origin.y, visible.minY), visible.maxY - size)
        }
        pieCenter = CGPoint(x: origin.x + size / 2, y: origin.y + size / 2)
        flickOrigin = mouse
        pointerMoved = false
        panel.setFrameOrigin(origin)
        pieView.animateIn()
        panel.orderFrontRegardless()

        state = .holding
        startMonitoring()
        updateSelection(for: mouse)
    }

    /// Fills the pie with the current ring's items.
    private func loadRing() {
        let launcherOn = Settings.shared.launcherEnabled
        switch ring {
        case .running:
            let settings = Settings.shared
            provider.excludedBundleIDs = Set(settings.excludedBundleIDs)
            var running = provider.apps()
            if settings.appOrder == .recent { running = RecentOrder.sorted(running) }
            if settings.maxApps > 0 { running = Array(running.prefix(settings.maxApps)) }
            apps = running
            provider.prune(keeping: apps)
            pinned = []

            let iconPoints = PieGeometry(count: apps.count, outerRadius: PieView.outerRadius,
                                         deadZoneRadius: PieView.innerRadius)
                .iconSize(radius: (PieView.outerRadius + PieView.innerRadius) / 2, maxSize: PieView.maxIconSize)
            let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let items = apps.map { app in
                PieItem(title: app.localizedName ?? "App",
                        icon: provider.icon(for: app, points: iconPoints, scale: screenScale),
                        showsDot: app.processIdentifier == frontPID,
                        isHidden: app.isHidden)
            }
            pieView.setItems(items, scale: screenScale, idleText: launcherOn ? "Apps" : "", emptyText: "No apps")

        case .launcher:
            let store = LauncherStore.shared
            pinned = store.items
            apps = []
            let runningIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
            let items = pinned.map { item in
                PieItem(title: item.title, icon: store.icon(for: item),
                        showsDot: item.bundleID.map(runningIDs.contains) ?? false)
            }
            pieView.setItems(items, scale: screenScale, idleText: "Launcher", emptyText: "Nothing pinned")
        }
    }

    private func switchRing() {
        guard Settings.shared.launcherEnabled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastRingSwitch > 0.2 else { return } // one switch per scroll gesture burst
        lastRingSwitch = now
        ring = ring == .running ? .launcher : .running
        loadRing()
        registerDigitKeys()
        pieView.animateIn()
        sounds.play(.hover)
        updateSelection(for: NSEvent.mouseLocation)
    }

    private func hide() {
        guard case .holding = state else { return }
        stopMonitoring()
        state = .hidden
        apps = []
        pinned = []
        pieView.animateOut { [weak self] in
            guard let self, case .hidden = self.state else { return }
            self.panel.orderOut(nil)
            self.pieView.select(nil)
        }
    }

    private func commitSelection() {
        guard let index = pieView.selectedIndex, index < itemCount else { hide(); return }
        sounds.play(.select)
        switch ring {
        case .running:
            let app = apps[index]
            hide()
            activate(app)
        case .launcher:
            let item = pinned[index]
            hide()
            LauncherStore.shared.open(item)
        }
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
        let launcherOn = Settings.shared.launcherEnabled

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
        // Scrolling switches rings (only monitored when the launcher is enabled).
        if launcherOn {
            if let m = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] e in
                self?.handleScroll(e)
            }) { monitors.append(m) }
            if let m = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] e in
                self?.handleScroll(e)
                return nil
            }) { monitors.append(m) }
        }

        // Keyboard: temporary Carbon hot keys (no Accessibility permission needed).
        // Registered with the trigger modifier, since the user is still holding it,
        // and without it, in case they let go of the modifier mid-gesture.
        func add(_ key: Int, _ action: @escaping () -> Void) {
            navHotkeys += registerHeld(key, action)
        }
        add(kVK_Escape) { [weak self] in self?.hide() }
        add(kVK_Return) { [weak self] in self?.commitSelection() }
        add(kVK_RightArrow) { [weak self] in self?.step(1) }
        add(kVK_DownArrow) { [weak self] in self?.step(1) }
        add(kVK_LeftArrow) { [weak self] in self?.step(-1) }
        add(kVK_UpArrow) { [weak self] in self?.step(-1) }
        if launcherOn { add(kVK_Tab) { [weak self] in self?.switchRing() } }
        registerDigitKeys()
    }

    /// Registers a key both with the trigger modifier (still held) and without it.
    private func registerHeld(_ key: Int, _ action: @escaping () -> Void) -> [UInt32] {
        let held = Settings.shared.triggerKey.carbonModifier
        // Fn has no Carbon modifier (0), so register once rather than twice.
        let combos: [UInt32] = held == 0 ? [0] : [held, 0]
        return combos.compactMap { mods in
            let id = HotkeyCenter.shared.register(keyCode: UInt32(key), modifiers: mods, onPress: action)
            return id != 0 ? id : nil
        }
    }

    /// 1–9 highlight a slice; releasing the trigger then opens it. Re-registered per ring.
    private func registerDigitKeys() {
        digitHotkeys.forEach(HotkeyCenter.shared.unregister)
        digitHotkeys.removeAll()
        let digitKeys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                         kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        for (i, key) in digitKeys.prefix(itemCount).enumerated() {
            digitHotkeys += registerHeld(key) { [weak self] in self?.highlight(i) }
        }
    }

    private func handleScroll(_ event: NSEvent) {
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 10
        scrollAccumulator += delta
        if abs(scrollAccumulator) >= 30 {
            scrollAccumulator = 0
            switchRing()
        }
    }

    private func stopMonitoring() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        (navHotkeys + digitHotkeys).forEach(HotkeyCenter.shared.unregister)
        navHotkeys.removeAll()
        digitHotkeys.removeAll()
        scrollAccumulator = 0
    }

    private func updateSelection(for mouse: CGPoint) {
        // At a screen edge the pie is nudged inward, so the resting pointer can sit on a
        // slice; ignore it until it moves on purpose, or releasing would switch apps.
        if !pointerMoved {
            guard hypot(mouse.x - flickOrigin.x, mouse.y - flickOrigin.y) > 10 else { return }
            pointerMoved = true
        }
        let offset = CGPoint(x: mouse.x - pieCenter.x, y: mouse.y - pieCenter.y)
        let overPie = hypot(offset.x, offset.y) <= PieView.outerRadius + PieView.margin
        // Over the pie: use its real geometry. Elsewhere: measure the flick direction
        // from where the pointer was when the pie opened (matters in centre-of-screen mode).
        let index = overPie
            ? pieView.geometry.sliceIndex(at: offset)
            : pieView.geometry.sliceIndex(at: CGPoint(x: mouse.x - flickOrigin.x, y: mouse.y - flickOrigin.y))
        highlight(index)
    }

    private func highlight(_ index: Int?) {
        guard pieView.select(index), index != nil else { return }
        if Settings.shared.hapticsEnabled { haptics.perform(.alignment, performanceTime: .now) }
        sounds.play(.hover)
    }

    private func step(_ delta: Int) {
        let count = itemCount
        guard count > 0 else { return }
        let current = pieView.selectedIndex ?? (delta > 0 ? -1 : 0)
        highlight((current + delta + count) % count)
    }

    private func handleClick(insidePanel: Bool) {
        if insidePanel, pieView.selectedIndex != nil {
            commitSelection()
        } else {
            hide()
        }
    }
}
