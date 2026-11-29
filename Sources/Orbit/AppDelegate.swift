import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let settings = Settings.shared
    private let pie = PieController()
    private lazy var trigger = ModifierHoldTrigger(modifier: settings.triggerKey.flags,
                                                   holdDuration: settings.holdDuration)
    private var hintItem: NSMenuItem?
    private var permissionItem: NSMenuItem?
    private var retryTimer: Timer?
    private var settingsWindow: SettingsWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpStatusItem()
        setUpMainMenu()

        trigger.onActivate = { [weak self] in self?.pie.triggerPressed() }
        trigger.onRelease = { [weak self] in self?.pie.triggerReleased() }
        trigger.onInterrupt = { [weak self] in self?.pie.dismiss() }

        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged),
                                               name: Settings.didChange, object: nil)

        if !startTrigger() {
            ModifierHoldTrigger.requestPermission()
            waitForPermission()
        }
    }

    /// Opening the app again (Finder, Spotlight) shows Settings, since there's no Dock icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    @objc private func settingsChanged() {
        trigger.modifier = settings.triggerKey.flags
        trigger.holdDuration = settings.holdDuration
        updateHint()
    }

    /// Starts the trigger and updates the menu. Returns false if permission is missing.
    @discardableResult
    private func startTrigger() -> Bool {
        let ok = trigger.start()
        permissionItem?.isHidden = ok
        return ok
    }

    /// Retries every 2 s *only* while Input Monitoring is missing; stops once granted.
    private func waitForPermission() {
        retryTimer?.invalidate()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            if self.startTrigger() { t.invalidate(); self.retryTimer = nil }
        }
        timer.tolerance = 1 // let macOS batch these wakeups
        RunLoop.main.add(timer, forMode: .common)
        retryTimer = timer
    }

    // MARK: - Menu

    /// A menu-bar-only app has no main menu by default, so ⌘V/⌘C/⌘X/⌘A/⌘Z and ⌘W
    /// do nothing in its windows. These menus are never shown (no Dock icon / menu bar),
    /// but their key equivalents route the standard editing actions to text fields.
    private func setUpMainMenu() {
        let main = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Orbit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(withTitle: "Orbit", action: nil, keyEquivalent: "").submenu = appMenu

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit

        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        main.addItem(withTitle: "Window", action: nil, keyEquivalent: "").submenu = window

        NSApp.mainMenu = main
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "circle.circle", accessibilityDescription: "Orbit")
            image?.isTemplate = true
            button.image = image
        }

        let menu = NSMenu()
        let hint = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        hint.isEnabled = false
        menu.addItem(hint)
        hintItem = hint

        let permission = NSMenuItem(title: "Grant Input Monitoring…", action: #selector(openPrivacySettings), keyEquivalent: "")
        permission.target = self
        permission.isHidden = true
        menu.addItem(permission)
        permissionItem = permission

        menu.addItem(.separator())
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Orbit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        statusItem = item
        updateHint()
    }

    private func updateHint() {
        hintItem?.title = String(format: "Open pie: hold %@ for %.1f s",
                                 settings.triggerKey.symbol, settings.holdDuration)
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let controller = SettingsWindowController()
            // Release the whole window when closed so it costs nothing in the background.
            controller.onClose = { [weak self] in
                DispatchQueue.main.async { self?.settingsWindow = nil }
            }
            settingsWindow = controller
        }
        settingsWindow?.show()
    }

    @objc private func openPrivacySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!
        NSWorkspace.shared.open(url)
    }
}
