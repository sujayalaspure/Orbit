import AppKit

/// Plain AppKit settings window. Built lazily when opened and released when closed,
/// so it costs nothing while you're not looking at it.
final class SettingsWindowController: NSWindowController, NSWindowDelegate,
    NSTableViewDataSource, NSTableViewDelegate {

    var onClose: (() -> Void)?

    private let settings = Settings.shared
    private var excluded: [String] = []

    private let triggerPopup = NSPopUpButton()
    private let holdSlider = NSSlider()
    private let holdLabel = NSTextField(labelWithString: "")
    private let positionPopup = NSPopUpButton()
    private let hapticsCheck = NSButton(checkboxWithTitle: "Haptic feedback on the trackpad", target: nil, action: nil)
    private let soundsCheck = NSButton(checkboxWithTitle: "Sounds when hovering and switching", target: nil, action: nil)
    private let orderPopup = NSPopUpButton()
    private let loginCheck = NSButton(checkboxWithTitle: "Launch Orbit at login", target: nil, action: nil)
    private let table = NSTableView()
    private let addRemove = NSSegmentedControl()
    private let permissionLabel = NSTextField(labelWithString: "")
    private let permissionButton = NSButton(title: "Open Privacy Settings…", target: nil, action: nil)

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 400),
                              styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.title = "Orbit Settings"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        buildUI()
        reload()
        // Size the window to exactly fit its contents (no stretched rows).
        if let content = window.contentView {
            content.layoutSubtreeIfNeeded()
            window.setContentSize(NSSize(width: 500, height: content.fittingSize.height))
        }
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show() {
        reload()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { onClose?() }

    // MARK: - Layout

    private func buildUI() {
        guard let content = window?.contentView else { return }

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

        hapticsCheck.target = self
        hapticsCheck.action = #selector(hapticsChanged)
        soundsCheck.target = self
        soundsCheck.action = #selector(soundsChanged)
        let feedback = NSStackView(views: [hapticsCheck, soundsCheck])
        feedback.orientation = .vertical
        feedback.alignment = .leading
        feedback.spacing = 6

        orderPopup.addItems(withTitles: AppOrder.allCases.map(\.title))
        orderPopup.target = self
        orderPopup.action = #selector(orderChanged)

        loginCheck.target = self
        loginCheck.action = #selector(loginChanged)

        let grid = NSGridView(views: [
            [label("Open the pie by holding:"), triggerPopup],
            [label("Hold for:"), holdRow],
            [label("Show the pie:"), positionPopup],
            [label("Order apps:"), orderPopup],
            [label("Feedback:"), feedback],
            [label("Startup:"), loginCheck],
        ])
        grid.rowSpacing = 10
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline

        // Hidden apps
        let hiddenTitle = NSTextField(labelWithString: "Hidden apps")
        hiddenTitle.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        let hiddenHint = NSTextField(wrappingLabelWithString: "These apps never appear in the pie.")
        hiddenHint.textColor = .secondaryLabelColor
        hiddenHint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)

        let column = NSTableColumn(identifier: .init("app"))
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 22
        table.style = .inset
        table.dataSource = self
        table.delegate = self
        table.allowsMultipleSelection = true
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.heightAnchor.constraint(equalToConstant: 140).isActive = true

        addRemove.segmentCount = 2
        addRemove.setImage(NSImage(named: NSImage.addTemplateName), forSegment: 0)
        addRemove.setImage(NSImage(named: NSImage.removeTemplateName), forSegment: 1)
        addRemove.setToolTip("Hide an app", forSegment: 0)
        addRemove.setToolTip("Show the selected apps again", forSegment: 1)
        addRemove.segmentStyle = .smallSquare
        addRemove.trackingMode = .momentary
        addRemove.target = self
        addRemove.action = #selector(addRemoveClicked(_:))

        // Permission status
        permissionLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        permissionButton.bezelStyle = .push
        permissionButton.controlSize = .small
        permissionButton.target = self
        permissionButton.action = #selector(openPrivacy)
        let permissionRow = NSStackView(views: [permissionLabel, permissionButton])
        permissionRow.spacing = 8

        let stack = NSStackView(views: [grid, separator(), hiddenTitle, hiddenHint, scroll, addRemove,
                                        separator(), permissionRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.setCustomSpacing(2, after: hiddenTitle)
        stack.setCustomSpacing(0, after: scroll)
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -48),
        ])
        for sep in stack.arrangedSubviews where sep is NSBox {
            sep.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -48).isActive = true
        }
    }

    private func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }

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
        hapticsCheck.state = settings.hapticsEnabled ? .on : .off
        soundsCheck.state = settings.soundsEnabled ? .on : .off
        orderPopup.selectItem(at: AppOrder.allCases.firstIndex(of: settings.appOrder) ?? 0)
        loginCheck.state = settings.launchAtLogin ? .on : .off
        excluded = settings.excludedBundleIDs
        table.reloadData()
        updateRemoveEnabled()
        updatePermission()
    }

    private func updateHoldLabel() {
        holdLabel.stringValue = String(format: "%.1f s", holdSlider.doubleValue)
    }

    private func updateRemoveEnabled() {
        addRemove.setEnabled(!table.selectedRowIndexes.isEmpty, forSegment: 1)
    }

    private func updatePermission() {
        let granted = ModifierHoldTrigger.hasPermission
        permissionLabel.stringValue = granted
            ? "✓ Input Monitoring is allowed."
            : "⚠︎ Input Monitoring is off: the pie can't open."
        permissionLabel.textColor = granted ? .secondaryLabelColor : .systemOrange
        permissionButton.isHidden = granted
    }

    func windowDidBecomeKey(_ notification: Notification) {
        // The user may have just come back from System Settings.
        updatePermission()
        loginCheck.state = settings.launchAtLogin ? .on : .off
    }

    // MARK: - Actions

    @objc private func triggerChanged() {
        settings.triggerKey = TriggerKey.allCases[triggerPopup.indexOfSelectedItem]
    }

    @objc private func holdChanged() {
        // Snap to 0.1 s steps.
        let snapped = (holdSlider.doubleValue * 10).rounded() / 10
        holdSlider.doubleValue = snapped
        updateHoldLabel()
        if snapped != settings.holdDuration { settings.holdDuration = snapped }
    }

    @objc private func positionChanged() {
        settings.piePosition = PiePosition.allCases[positionPopup.indexOfSelectedItem]
    }

    @objc private func hapticsChanged() {
        settings.hapticsEnabled = hapticsCheck.state == .on
    }

    @objc private func soundsChanged() {
        settings.soundsEnabled = soundsCheck.state == .on
    }

    @objc private func orderChanged() {
        settings.appOrder = AppOrder.allCases[orderPopup.indexOfSelectedItem]
    }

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

    @objc private func addRemoveClicked(_ sender: NSSegmentedControl) {
        if sender.selectedSegment == 0 { showAddMenu(from: sender) } else { removeSelected() }
    }

    private func showAddMenu(from control: NSSegmentedControl) {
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
            let item = NSMenuItem(title: name, action: #selector(addFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = id
            icon.map { img in
                let small = img.copy() as? NSImage
                small?.size = NSSize(width: 16, height: 16)
                item.image = small
            }
            menu.addItem(item)
        }
        if !running.isEmpty { menu.addItem(.separator()) }
        let choose = NSMenuItem(title: "Choose App…", action: #selector(chooseApp), keyEquivalent: "")
        choose.target = self
        menu.addItem(choose)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: control.bounds.height + 4), in: control)
    }

    @objc private func addFromMenu(_ item: NSMenuItem) {
        if let id = item.representedObject as? String { add(id) }
    }

    @objc private func chooseApp() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self else { return }
            for url in panel.urls {
                if let id = Bundle(url: url)?.bundleIdentifier { self.add(id) }
            }
        }
    }

    private func add(_ id: String) {
        guard !excluded.contains(id) else { return }
        excluded.append(id)
        settings.excludedBundleIDs = excluded
        table.reloadData()
    }

    private func removeSelected() {
        let rows = table.selectedRowIndexes
        excluded = excluded.enumerated().filter { !rows.contains($0.offset) }.map(\.element)
        settings.excludedBundleIDs = excluded
        table.reloadData()
        updateRemoveEnabled()
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { excluded.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = excluded[row]
        let cell = tableView.makeView(withIdentifier: .init("cell"), owner: self) as? NSTableCellView ?? makeCell()
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            cell.textField?.stringValue = FileManager.default.displayName(atPath: url.path)
                .replacingOccurrences(of: ".app", with: "")
            cell.imageView?.image = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            cell.textField?.stringValue = id // not installed any more
            cell.imageView?.image = NSImage(systemSymbolName: "questionmark.app", accessibilityDescription: nil)
        }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) { updateRemoveEnabled() }

    private func makeCell() -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = .init("cell")
        let image = NSImageView()
        let text = NSTextField(labelWithString: "")
        text.lineBreakMode = .byTruncatingTail
        for v in [image, text] {
            v.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(v)
        }
        cell.imageView = image
        cell.textField = text
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: 16),
            image.heightAnchor.constraint(equalToConstant: 16),
            text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6),
            text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}
