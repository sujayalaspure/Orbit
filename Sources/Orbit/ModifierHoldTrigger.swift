import AppKit
import CoreGraphics

/// Fires when a modifier key (⌥ by default) is held *on its own* for `holdDuration`.
///
/// Resource design:
/// - A listen-only event tap on `flagsChanged` only, so the process wakes just when
///   a modifier key goes up or down, never on ordinary typing or mouse movement.
/// - A second "cancel" tap (keys, clicks, scroll) exists but stays disabled; it's
///   switched on only during the hold window, so typing ⌥-shortcuts (⌥E, ⌥-click…)
///   cancels the hold instead of opening the pie.
/// - While the pie is open the cancel tap stays on for key presses only, so a key the
///   pie doesn't use (⌥⌫ to delete a word…) closes it. The key still reaches the app.
/// - Needs the Input Monitoring permission (narrower than Accessibility).
final class ModifierHoldTrigger {
    var onActivate: (() -> Void)?
    var onRelease: (() -> Void)?
    /// The pie is open and a key it doesn't use was pressed (e.g. ⌥⌫): close it without acting.
    var onInterrupt: (() -> Void)?

    /// Keys the open pie handles itself: Tab, 1–9, Esc, Return/Enter, arrows.
    private static let pieKeys: Set<Int64> = [48, 18, 19, 20, 21, 23, 22, 26, 28, 25, 53, 36, 76, 123, 124, 125, 126]

    /// Both can change at runtime (from Settings); they take effect on the next press.
    var holdDuration: TimeInterval
    var modifier: CGEventFlags {
        didSet { if isModifierDown { modifierWentUp() } }
    }

    private var flagsTap: CFMachPort?
    private var cancelTap: CFMachPort?
    private var pending: DispatchWorkItem?
    private var isModifierDown = false
    private var didActivate = false

    private static let relevantFlags: CGEventFlags = [.maskAlternate, .maskCommand, .maskControl, .maskShift, .maskSecondaryFn]

    init(modifier: CGEventFlags = .maskAlternate, holdDuration: TimeInterval = 1.0) {
        self.modifier = modifier
        self.holdDuration = holdDuration
    }

    static var hasPermission: Bool { CGPreflightListenEventAccess() }

    /// Asks macOS for Input Monitoring access (shows the system prompt once).
    @discardableResult
    static func requestPermission() -> Bool { CGRequestListenEventAccess() }

    /// Returns false if the taps couldn't be created (usually: permission not granted yet).
    @discardableResult
    func start() -> Bool {
        guard flagsTap == nil else { return true }
        let me = Unmanaged.passUnretained(self).toOpaque()

        let flagsMask = CGEventMask(1 << CGEventType.flagsChanged.rawValue)
        guard let flags = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                            options: .listenOnly, eventsOfInterest: flagsMask,
                                            callback: ModifierHoldTrigger.callback, userInfo: me)
        else { return false }

        let cancelTypes: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        let cancelMask = cancelTypes.reduce(CGEventMask(0)) { $0 | CGEventMask(1 << $1.rawValue) }
        let cancel = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                       options: .listenOnly, eventsOfInterest: cancelMask,
                                       callback: ModifierHoldTrigger.callback, userInfo: me)

        for tap in [flags, cancel].compactMap({ $0 }) {
            let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        flagsTap = flags
        cancelTap = cancel
        if let cancel { CGEvent.tapEnable(tap: cancel, enable: false) }
        return true
    }

    // MARK: - Event handling

    private static let callback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else { return Unmanaged.passUnretained(event) }
        let trigger = Unmanaged<ModifierHoldTrigger>.fromOpaque(userInfo).takeUnretainedValue()
        trigger.handle(type: type, event: event)
        return Unmanaged.passUnretained(event)
    }

    private func handle(type: CGEventType, event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // macOS can switch a tap off; turn the flags tap back on.
            if let flagsTap { CGEvent.tapEnable(tap: flagsTap, enable: true) }
        case .flagsChanged:
            let pressed = event.flags.intersection(Self.relevantFlags)
            if pressed == modifier {
                if !isModifierDown { modifierWentDown() }
            } else if isModifierDown {
                // ⌥ released, or another modifier joined it (⌥⌘…): end the hold.
                modifierWentUp()
            }
        case .keyDown where didActivate:
            // Pie is open: its own keys are fine; any other key means ⌥ was meant for typing.
            let key = event.getIntegerValueField(.keyboardEventKeycode)
            guard !Self.pieKeys.contains(key) else { return }
            didActivate = false   // so releasing ⌥ won't open anything
            setCancelTap(enabled: false)
            onInterrupt?()
        default:
            // While the pie is open, clicks and scrolls belong to the pie.
            guard !didActivate else { return }
            // Any key, click or scroll during the hold window means the user is using
            // ⌥ for something else, so cancel.
            cancelPending()
        }
    }

    private func modifierWentDown() {
        isModifierDown = true
        didActivate = false
        setCancelTap(enabled: true)
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isModifierDown else { return }
            self.pending = nil
            self.didActivate = true   // cancel tap stays on to catch non-pie keys
            self.onActivate?()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + holdDuration, execute: work)
    }

    private func modifierWentUp() {
        isModifierDown = false
        cancelPending()
        if didActivate {
            didActivate = false
            onRelease?()
        }
    }

    private func cancelPending() {
        pending?.cancel()
        pending = nil
        setCancelTap(enabled: false)
    }

    private func setCancelTap(enabled: Bool) {
        if let cancelTap { CGEvent.tapEnable(tap: cancelTap, enable: enabled) }
    }
}
