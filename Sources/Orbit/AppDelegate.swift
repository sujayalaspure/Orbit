import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let pie = PieController()
    private let trigger = ModifierHoldTrigger(modifier: .maskAlternate, holdDuration: 0.6)
    private var permissionItem: NSMenuItem?
    private var retryTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpStatusItem()

        trigger.onActivate = { [weak self] in self?.pie.triggerPressed() }
        trigger.onRelease = { [weak self] in self?.pie.triggerReleased() }

        if !startTrigger() {
            ModifierHoldTrigger.requestPermission()
            waitForPermission()
        }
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

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "circle.circle", accessibilityDescription: "Orbit")
            image?.isTemplate = true
            button.image = image
        }

        let menu = NSMenu()
        let hint = NSMenuItem(title: "Open pie: hold ⌥ for 0.6 seconds", action: nil, keyEquivalent: "")
        hint.isEnabled = false
        menu.addItem(hint)

        let permission = NSMenuItem(title: "Grant Input Monitoring…", action: #selector(openPrivacySettings), keyEquivalent: "")
        permission.target = self
        permission.isHidden = true
        menu.addItem(permission)
        permissionItem = permission

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Orbit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        statusItem = item
    }

    @objc private func openPrivacySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!
        NSWorkspace.shared.open(url)
    }
}
