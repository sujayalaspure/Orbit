import AppKit
import ServiceManagement

enum TriggerKey: String, CaseIterable {
    case option, control, command, shift

    var flags: CGEventFlags {
        switch self {
        case .option: .maskAlternate
        case .control: .maskControl
        case .command: .maskCommand
        case .shift: .maskShift
        }
    }

    var symbol: String {
        switch self {
        case .option: "⌥"
        case .control: "⌃"
        case .command: "⌘"
        case .shift: "⇧"
        }
    }

    var title: String {
        switch self {
        case .option: "⌥ Option"
        case .control: "⌃ Control"
        case .command: "⌘ Command"
        case .shift: "⇧ Shift"
        }
    }
}

enum PiePosition: String, CaseIterable {
    case mouse, screenCenter

    var title: String {
        switch self {
        case .mouse: "At the mouse pointer"
        case .screenCenter: "Centre of the screen"
        }
    }
}

/// User preferences, stored in UserDefaults. Values are read on demand (cheap),
/// and `didChange` is posted after every write so live components can update.
final class Settings {
    static let shared = Settings()
    static let didChange = Notification.Name("OrbitSettingsDidChange")

    static let holdRange: ClosedRange<Double> = 0.2...1.5

    private let defaults = UserDefaults.standard
    private enum Key {
        static let trigger = "triggerKey"
        static let hold = "holdDuration"
        static let position = "piePosition"
        static let haptics = "hapticsEnabled"
        static let excluded = "excludedBundleIDs"
    }

    private init() {
        defaults.register(defaults: [
            Key.trigger: TriggerKey.option.rawValue,
            Key.hold: 0.6,
            Key.position: PiePosition.mouse.rawValue,
            Key.haptics: true,
            Key.excluded: [String](),
        ])
    }

    var triggerKey: TriggerKey {
        get { TriggerKey(rawValue: defaults.string(forKey: Key.trigger) ?? "") ?? .option }
        set { set(newValue.rawValue, Key.trigger) }
    }

    var holdDuration: Double {
        get { min(max(defaults.double(forKey: Key.hold), Self.holdRange.lowerBound), Self.holdRange.upperBound) }
        set { set(newValue, Key.hold) }
    }

    var piePosition: PiePosition {
        get { PiePosition(rawValue: defaults.string(forKey: Key.position) ?? "") ?? .mouse }
        set { set(newValue.rawValue, Key.position) }
    }

    var hapticsEnabled: Bool {
        get { defaults.bool(forKey: Key.haptics) }
        set { set(newValue, Key.haptics) }
    }

    var excludedBundleIDs: [String] {
        get { defaults.stringArray(forKey: Key.excluded) ?? [] }
        set { set(newValue, Key.excluded) }
    }

    // Launch at login is owned by the system, not UserDefaults.
    var launchAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns an error message if the change couldn't be applied.
    func setLaunchAtLogin(_ enabled: Bool) -> String? {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            if SMAppService.mainApp.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private func set(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }
}
