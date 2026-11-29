import AppKit

/// Plain AppKit settings window with toolbar tabs (General · Launcher · Hidden Apps).
/// Built lazily when opened and released when closed, so it costs nothing otherwise.
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    var onClose: (() -> Void)?

    private let settings = Settings.shared
    private let launcher = LauncherStore.shared
    private var excluded: [String] = []
    private static let pageWidth: CGFloat = 500

    // General
    private let triggerPopup = NSPopUpButton()
    private lazy var fnHint: NSTextField = {
        let f = caption("Set System Settings → Keyboard → \"Press 🌐 key to\" to \"Do Nothing\", or macOS will also act on the key.")
        f.preferredMaxLayoutWidth = 260
        return f
    }()
    private var generalItem: NSTabViewItem?
    private let holdSlider = NSSlider()
    private let holdLabel = NSTextField(labelWithString: "")
    private let positionPopup = NSPopUpButton()
    private let orderPopup = NSPopUpButton()
    private let limitPopup = NSPopUpButton()
    private let hapticsCheck = NSButton(checkboxWithTitle: "Haptic feedback on the trackpad", target: nil, action: nil)
    private let soundsCheck = NSButton(checkboxWithTitle: "Sounds when hovering and switching", target: nil, action: nil)
    private let loginCheck = NSButton(checkboxWithTitle: "Launch Orbit at login", target: nil, action: nil)
    private let permissionLabel = NSTextField(labelWithString: "")
    private let permissionButton = NSButton(title: "Open Privacy Settings…", target: nil, action: nil)

    // Launcher
    private let launcherCheck = NSButton(checkboxWithTitle: "Enable the Launcher ring", target: nil, action: nil)
    private lazy var launcherList = ItemListView(height: 220, emptyHint: "Drop apps, folders or files here, or click +")

    // Hidden apps
    private lazy var hiddenList = ItemListView(height: 220, emptyHint: "No hidden apps")

    private var observers: [NSObjectProtocol] = []

    init() {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        tabs.canPropagateSelectedChildViewControllerTitle = false

        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.title = "Orbit Settings"
        window.isReleasedWhenClosed = false
        window.toolbarStyle = .preference
        super.init(window: window)
        window.delegate = self

        let general = tab("General", symbol: "gearshape", view: buildGeneral())
        generalItem = general
        tabs.addTabViewItem(general)
        tabs.addTabViewItem(tab("Launcher", symbol: "square.grid.2x2", view: buildLauncher()))
        tabs.addTabViewItem(tab("Hidden Apps", symbol: "eye.slash", view: buildHidden()))

        observers.append(NotificationCenter.default.addObserver(
            forName: LauncherStore.didChange, object: nil, queue: .main) { [weak self] _ in
                self?.launcherList.reload()
            })
        reload()
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    func show() {
        reload()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { onClose?() }

    func windowDidBecomeKey(_ notification: Notification) {
        // The user may have just come back from System Settings.
        updatePermission()
        loginCheck.state = settings.launchAtLogin ? .on : .off
    }

    // MARK: - Pages

    private func tab(_ title: String, symbol: String, view: NSView) -> NSTabViewItem {
        let vc = NSViewController()
        vc.view = view
        view.layoutSubtreeIfNeeded()
        vc.preferredContentSize = NSSize(width: Self.pageWidth, height: view.fittingSize.height)
        let item = NSTabViewItem(viewController: vc)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        return item
    }

    /// Wraps arranged views in a padded vertical stack, sized to the page width.
    private func page(_ views: [NSView]) -> NSView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.widthAnchor.constraint(equalToConstant: Self.pageWidth).isActive = true
        for v in views where v is ItemListView || v is NSBox {
            v.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -48).isActive = true
        }
        return stack
    }

    private func buildGeneral() -> NSView {
        triggerPopup.addItems(withTitles: TriggerKey.allCases.map(\.title))
        triggerPopup.target = self
        triggerPopup.action = #selector(triggerChanged)

        holdSlider.minValue = Settings.holdRange.lowerBound
        holdSlider.maxValue = Settings.holdRange.upperBound
        holdSlider.isContinuous = true
        holdSlider.target = self
        holdSlider.action = #selector(holdChanged)
        holdSlider.widthAnchor.constraint(equalToConstant: 200).isActive = true
        holdLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let holdRow = NSStackView(views: [holdSlider, holdLabel])
        holdRow.spacing = 8

        positionPopup.addItems(withTitles: PiePosition.allCases.map(\.title))
        positionPopup.target = self
        positionPopup.action = #selector(positionChanged)

        orderPopup.addItems(withTitles: AppOrder.allCases.map(\.title))
        orderPopup.target = self
        orderPopup.action = #selector(orderChanged)

        limitPopup.addItems(withTitles: Settings.maxAppsChoices.map { $0 == 0 ? "All apps" : "\($0) apps" })
        limitPopup.target = self
        limitPopup.action = #selector(limitChanged)

        hapticsCheck.target = self
        hapticsCheck.action = #selector(hapticsChanged)
        soundsCheck.target = self
        soundsCheck.action = #selector(soundsChanged)
        let feedback = NSStackView(views: [hapticsCheck, soundsCheck])
        feedback.orientation = .vertical
        feedback.alignment = .leading
        feedback.spacing = 6

        loginCheck.target = self
        loginCheck.action = #selector(loginChanged)

        let triggerCell = NSStackView(views: [triggerPopup, fnHint])
        triggerCell.orientation = .vertical
        triggerCell.alignment = .leading
        triggerCell.spacing = 4
        fnHint.isHidden = settings.triggerKey != .fn

        let grid = NSGridView(views: [
            [label("Open the pie by holding:"), triggerCell],
            [label("Hold for:"), holdRow],
            [label("Show the pie:"), positionPopup],
            [label("Order apps:"), orderPopup],
            [label("Show up to:"), limitPopup],
            [label("Feedback:"), feedback],
            [label("Startup:"), loginCheck],
        ])
        grid.rowSpacing = 10
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline

        permissionLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        permissionButton.controlSize = .small
        permissionButton.target = self
        permissionButton.action = #selector(openPrivacy)
        let permissionRow = NSStackView(views: [permissionLabel, permissionButton])
        permissionRow.spacing = 8

        return page([grid, separator(), permissionRow])
    }

    private func buildLauncher() -> NSView {
        launcherCheck.target = self
        launcherCheck.action = #selector(launcherToggled)
        let hint = caption("While the pie is open, press Tab or scroll to switch between running apps and these pinned items. Drag to reorder.")

        launcherList.count = { [weak self] in self?.launcher.items.count ?? 0 }
        launcherList.content = { [weak self] row in
            guard let self else { return ("", nil, nil) }
            let item = self.launcher.items[row]
            return (item.title, item.path ?? item.urlString, self.launcher.listIcon(for: item))
        }
        launcherList.onAdd = { [weak self] view in self?.showLauncherAddMenu(from: view) }
        launcherList.onRemove = { [weak self] rows in self?.launcher.remove(at: rows) }
        launcherList.onMove = { [weak self] rows, to in self?.launcher.move(from: rows, to: to) }
        launcherList.onDropFiles = { [weak self] urls in self?.launcher.add(fileURLs: urls) }
        launcherList.setTooltips(add: "Pin an app, folder, file or website", remove: "Unpin the selected items")

        return page([launcherCheck, hint, launcherList])
    }

    private func buildHidden() -> NSView {
        let hint = caption("These apps never appear in the Running ring.")
        hiddenList.count = { [weak self] in self?.excluded.count ?? 0 }
        hiddenList.content = { [weak self] row in
            guard let self else { return ("", nil, nil) }
            let id = self.excluded[row]
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                let icon = NSWorkspace.shared.icon(forFile: url.path)
                icon.size = NSSize(width: 16, height: 16)
                var name = FileManager.default.displayName(atPath: url.path)
                if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
                return (name, id, icon)
            }
            return (id, "Not installed", NSImage(systemSymbolName: "questionmark.app", accessibilityDescription: nil))
        }
        hiddenList.onAdd = { [weak self] view in self?.showHiddenAddMenu(from: view) }
        hiddenList.onRemove = { [weak self] rows in
            guard let self else { return }
            self.excluded = self.excluded.enumerated().filter { !rows.contains($0.offset) }.map(\.element)
            self.settings.excludedBundleIDs = self.excluded
            self.hiddenList.reload()
        }
        hiddenList.onDropFiles = { [weak self] urls in
            urls.compactMap { Bundle(url: $0)?.bundleIdentifier }.forEach { self?.addHidden($0) }
        }
        hiddenList.setTooltips(add: "Hide an app", remove: "Show the selected apps again")
        return page([hint, hiddenList])
    }

    private func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }

    private func caption(_ text: String) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.textColor = .secondaryLabelColor
        field.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        field.preferredMaxLayoutWidth = Self.pageWidth - 48
        return field
    }

    private func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        return box
    }

    // MARK: - State

    private func reload() {
        triggerPopup.selectItem(at: TriggerKey.allCases.firstIndex(of: settings.triggerKey) ?? 0)
        holdSlider.doubleValue = settings.holdDuration
        updateHoldLabel()
        positionPopup.selectItem(at: PiePosition.allCases.firstIndex(of: settings.piePosition) ?? 0)
        orderPopup.selectItem(at: AppOrder.allCases.firstIndex(of: settings.appOrder) ?? 0)
        limitPopup.selectItem(at: Settings.maxAppsChoices.firstIndex(of: settings.maxApps) ?? 0)
        hapticsCheck.state = settings.hapticsEnabled ? .on : .off
        soundsCheck.state = settings.soundsEnabled ? .on : .off
        loginCheck.state = settings.launchAtLogin ? .on : .off
        launcherCheck.state = settings.launcherEnabled ? .on : .off
        updateLauncherEnabled()
        excluded = settings.excludedBundleIDs
        hiddenList.reload()
        launcherList.reload()
        updatePermission()
    }

    private func updateHoldLabel() {
        holdLabel.stringValue = String(format: "%.1f s", holdSlider.doubleValue)
    }

    private func updateLauncherEnabled() {
        let on = settings.launcherEnabled
        launcherList.alphaValue = on ? 1 : 0.5
        launcherList.table.isEnabled = on
    }

    private func updatePermission() {
        let granted = ModifierHoldTrigger.hasPermission
        permissionLabel.stringValue = granted
            ? "✓ Input Monitoring is allowed."
            : "⚠︎ Input Monitoring is off: the pie can't open."
        permissionLabel.textColor = granted ? .secondaryLabelColor : .systemOrange
        permissionButton.isHidden = granted
    }

    // MARK: - General actions

    @objc private func triggerChanged() {
        settings.triggerKey = TriggerKey.allCases[triggerPopup.indexOfSelectedItem]
        let showHint = settings.triggerKey == .fn
        guard fnHint.isHidden == showHint else { return }
        // Grow or shrink by the note's height, keeping the top edge where it is.
        // (The tab controller only resizes itself on tab switches.)
        let delta = (fnHint.fittingSize.height + 4) * (showHint ? 1 : -1)
        fnHint.isHidden = !showHint
        if let vc = generalItem?.viewController {
            vc.preferredContentSize.height += delta
        }
        if let w = window {
            var frame = w.frame
            frame.size.height += delta
            frame.origin.y -= delta
            w.setFrame(frame, display: true, animate: true)
        }
    }

    @objc private func holdChanged() {
        let snapped = (holdSlider.doubleValue * 10).rounded() / 10 // 0.1 s steps
        holdSlider.doubleValue = snapped
        updateHoldLabel()
        if snapped != settings.holdDuration { settings.holdDuration = snapped }
    }

    @objc private func positionChanged() {
        settings.piePosition = PiePosition.allCases[positionPopup.indexOfSelectedItem]
    }

    @objc private func orderChanged() {
        settings.appOrder = AppOrder.allCases[orderPopup.indexOfSelectedItem]
    }

    @objc private func limitChanged() {
        settings.maxApps = Settings.maxAppsChoices[limitPopup.indexOfSelectedItem]
    }

    @objc private func hapticsChanged() { settings.hapticsEnabled = hapticsCheck.state == .on }
    @objc private func soundsChanged() { settings.soundsEnabled = soundsCheck.state == .on }

    @objc private func loginChanged() {
        if let error = settings.setLaunchAtLogin(loginCheck.state == .on) {
            loginCheck.state = settings.launchAtLogin ? .on : .off
            let alert = NSAlert()
            alert.messageText = "Couldn't change the login setting"
            alert.informativeText = error
            if let window { alert.beginSheetModal(for: window) }
        }
    }

    @objc private func openPrivacy() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Launcher actions

    @objc private func launcherToggled() {
        settings.launcherEnabled = launcherCheck.state == .on
        updateLauncherEnabled()
    }

    private func showLauncherAddMenu(from view: NSView) {
        let menu = NSMenu()
        let files = NSMenuItem(title: "Apps, Folders or Files…", action: #selector(chooseLauncherFiles), keyEquivalent: "")
        files.target = self
        menu.addItem(files)
        let site = NSMenuItem(title: "Website…", action: #selector(addWebsite), keyEquivalent: "")
        site.target = self
        menu.addItem(site)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.bounds.height + 4), in: view)
    }

    @objc private func chooseLauncherFiles() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.treatsFilePackagesAsDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Pin"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK else { return }
            self?.launcher.add(fileURLs: panel.urls)
        }
    }

    @objc private func addWebsite() {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = "Pin a website"
        alert.informativeText = "Enter a web address and, optionally, a name."
        let address = NSTextField(frame: NSRect(x: 0, y: 30, width: 280, height: 24))
        address.placeholderString = "example.com"
        let name = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        name.placeholderString = "Name (optional)"
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 54))
        box.addSubview(address)
        box.addSubview(name)
        alert.accessoryView = box
        alert.addButton(withTitle: "Pin")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = address
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else { return }
            if !self.launcher.addWebsite(address.stringValue, title: name.stringValue) { NSSound.beep() }
        }
    }

    // MARK: - Hidden apps actions

    private func showHiddenAddMenu(from view: NSView) {
        let menu = NSMenu()
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let running = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != ownPID }
            .compactMap { app -> (String, String, NSImage?)? in
                guard let id = app.bundleIdentifier, !excluded.contains(id) else { return nil }
                return (id, app.localizedName ?? id, app.icon)
            }
            .sorted { $0.1.localizedCaseInsensitiveCompare($1.1) == .orderedAscending }

        if !running.isEmpty {
            let header = NSMenuItem(title: "Running Apps", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
        }
        for (id, name, icon) in running {
            let item = NSMenuItem(title: name, action: #selector(addHiddenFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = id
            if let small = icon?.copy() as? NSImage {
                small.size = NSSize(width: 16, height: 16)
                item.image = small
            }
            menu.addItem(item)
        }
        if !running.isEmpty { menu.addItem(.separator()) }
        let choose = NSMenuItem(title: "Choose App…", action: #selector(chooseHiddenApp), keyEquivalent: "")
        choose.target = self
        menu.addItem(choose)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.bounds.height + 4), in: view)
    }

    @objc private func addHiddenFromMenu(_ item: NSMenuItem) {
        if let id = item.representedObject as? String { addHidden(id) }
    }

    @objc private func chooseHiddenApp() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK else { return }
            panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }.forEach { self?.addHidden($0) }
        }
    }

    private func addHidden(_ id: String) {
        guard !excluded.contains(id) else { return }
        excluded.append(id)
        settings.excludedBundleIDs = excluded
        hiddenList.reload()
    }
}
