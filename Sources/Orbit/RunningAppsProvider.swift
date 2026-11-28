import AppKit

/// Supplies the running, user-facing apps and caches their rasterized icons.
/// Icons are rendered once per app at the exact pixel size needed, then reused;
/// entries for apps that have quit are dropped so memory stays bounded.
final class RunningAppsProvider {
    /// Bundle IDs never shown in the pie. Phase 6 will make this user-editable.
    var excludedBundleIDs: Set<String> = []

    private struct CacheKey: Hashable { let pid: pid_t; let pixels: Int }
    private var iconCache: [CacheKey: CGImage] = [:]

    func apps() -> [NSRunningApplication] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications.filter { app in
            app.activationPolicy == .regular
                && app.processIdentifier != ownPID
                && !app.isTerminated
                && !(app.bundleIdentifier.map(excludedBundleIDs.contains) ?? false)
        }
    }

    func icon(for app: NSRunningApplication, points: CGFloat, scale: CGFloat) -> CGImage? {
        let pixels = Int((points * scale * 1.18).rounded(.up)) // room for hover scale-up
        let key = CacheKey(pid: app.processIdentifier, pixels: pixels)
        if let cached = iconCache[key] { return cached }
        guard let image = app.icon else { return nil }
        var rect = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        if let cg { iconCache[key] = cg }
        return cg
    }

    /// Drop icons for apps that are no longer in `current`.
    func prune(keeping current: [NSRunningApplication]) {
        let live = Set(current.map(\.processIdentifier))
        iconCache = iconCache.filter { live.contains($0.key.pid) }
    }
}
