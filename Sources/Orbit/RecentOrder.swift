import AppKit
import CoreGraphics

/// "Recently used" ordering, derived from the window server's front-to-back
/// window stack at the moment the pie opens.
///
/// Why not track app activations? Observing NSWorkspace activation notifications
/// keeps ~5 MB of app metadata resident. Reading the window list on demand costs
/// nothing while idle and needs no permission (only owner PIDs are read).
enum RecentOrder {
    /// Apps with a window, frontmost first; the rest keep launch order at the end.
    static func sorted(_ apps: [NSRunningApplication]) -> [NSRunningApplication] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return apps
        }
        var rank: [pid_t: Int] = [:]
        for window in windows where (window[kCGWindowLayer as String] as? Int) == 0 {
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, rank[pid] == nil else { continue }
            rank[pid] = rank.count
        }
        // The frontmost app may have no on-screen window (e.g. all minimized): keep it first.
        if let front = NSWorkspace.shared.frontmostApplication?.processIdentifier {
            rank[front] = -1
        }
        return apps.enumerated().sorted { a, b in
            let ra = rank[a.element.processIdentifier] ?? Int.max
            let rb = rank[b.element.processIdentifier] ?? Int.max
            return ra != rb ? ra < rb : a.offset < b.offset
        }.map(\.element)
    }
}
