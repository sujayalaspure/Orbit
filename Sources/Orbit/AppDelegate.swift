import AppKit
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let pie = PieController()
    private let hotkeys = HotkeyCenter.shared
    private var triggerID: UInt32 = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpStatusItem()

        // Default trigger: ⌥Space. Carbon hot keys need no Accessibility permission
        // and cost nothing while idle (no event tap, no polling).
        triggerID = hotkeys.register(
            keyCode: UInt32(kVK_Space),
            modifiers: UInt32(optionKey),
            onPress: { [weak self] in self?.pie.triggerPressed() },
            onRelease: { [weak self] in self?.pie.triggerReleased() }
        )
        if triggerID == 0 {
            NSLog("Orbit: could not register ⌥Space — another app may own it.")
        }
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "circle.circle", accessibilityDescription: "Orbit")
            image?.isTemplate = true
            button.image = image
        }

        let menu = NSMenu()
        let hint = NSMenuItem(title: "Open pie: ⌥Space", action: nil, keyEquivalent: "")
        hint.isEnabled = false
        menu.addItem(hint)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Orbit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        statusItem = item
    }
}
