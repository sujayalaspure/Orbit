import AppKit
import ServiceManagement

enum TriggerKey: String, CaseIterable {
    case option, control, command, shift, fn

    var flags: CGEventFlags {
        switch self {
        case .option: .maskAlternate
        case .control: .maskControl
        case .command: .maskCommand
        case .shift: .maskShift
        case .fn: .maskSecondaryFn
        }
    }

    var symbol: String {
        switch self {
        case .option: "⌥"
        case .control: "⌃"
        case .command: "⌘"
        case .shift: "⇧"
        case .fn: "fn"
        }
    }

    /// Carbon modifier mask, for hot keys pressed while the trigger is held.
    var carbonModifier: UInt32 {
        switch self {
        case .option: 0x0800 // optionKey
        case .control: 0x1000 // controlKey
        case .command: 0x0100 // cmdKey
        case .shift: 0x0200 // shiftKey
        case .fn: 0 // Carbon hot keys have no Fn modifier; they match with Fn held anyway
        }
    }

    var title: String {
        switch self {
        case .option: "⌥ Option"
        case .control: "⌃ Control"
        case .command: "⌘ Command"
        case .shift: "⇧ Shift"
        case .fn: "fn / 🌐 Globe"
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

enum AppOrder: String, CaseIterable {
    case recent, launch

    var title: String {
        switch self {
        case .recent: "Recently used first"
        case .launch: "Launch order"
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
        static let sounds = "soundsEnabled"
        static let order = "appOrder"
        static let launcher = "launcherEnabled"
        static let maxApps = "maxApps"
    }

    /// Choices for "Show up to"; 0 means no limit.
    static let maxAppsChoices = [0, 4, 6, 8, 10, 12]

    /// Most apps shown in the Running ring (0 = all). With "Recently used first",
    /// this keeps the N most recent apps.
    var maxApps: Int {
        get { max(0, defaults.integer(forKey: Key.maxApps)) }
        set { set(newValue, Key.maxApps) }
    }

    /// Whether the Launcher ring exists (switch to it with Tab or scrolling).
    var launcherEnabled: Bool {
        get { defaults.bool(forKey: Key.launcher) }
        set { set(newValue, Key.launcher) }
    }

    private init() {
        defaults.register(defaults: [
            Key.trigger: TriggerKey.option.rawValue,
            Key.hold: 0.6,
            Key.position: PiePosition.mouse.rawValue,
            Key.haptics: true,
            Key.excluded: [String](),
            Key.sounds: true,
            Key.order: AppOrder.recent.rawValue,
            Key.launcher: true,
            Key.maxApps: 0,
        ])
    }

    var soundsEnabled: Bool {
        get { defaults.bool(forKey: Key.sounds) }
        set { set(newValue, Key.sounds) }
    }

    var appOrder: AppOrder {
        get { AppOrder(rawValue: defaults.string(forKey: Key.order) ?? "") ?? .recent }
        set { set(newValue.rawValue, Key.order) }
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
