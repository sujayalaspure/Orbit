import AppKit
import UniformTypeIdentifiers

struct LauncherItem: Codable, Equatable {
    enum Kind: String, Codable { case app, folder, file, url }

    var id = UUID()
    var kind: Kind
    var title: String
    /// Bookmark for apps, folders and files, so moved/renamed items keep working.
    var bookmark: Data?
    /// Last known path, used as a fallback and for display.
    var path: String?
    /// For apps: lets us mark pinned apps that are running without resolving bookmarks.
    var bundleID: String?
    /// For websites.
    var urlString: String?
}

/// Pinned launcher items, persisted as JSON in Application Support.
/// Icons are rendered once when an item is pinned and cached as PNGs on disk,
/// then kept in memory after first use (a few KB each).
final class LauncherStore {
    static let shared = LauncherStore()
    static let didChange = Notification.Name("OrbitLauncherDidChange")

    /// Pixel size of cached icons: covers the largest slice icon at 2× plus hover scale.
    private static let iconPixels = 144

    private(set) var items: [LauncherItem] = []
    private var iconCache: [UUID: CGImage] = [:]
    private let folder: URL
    private var fileURL: URL { folder.appendingPathComponent("launcher.json") }
    private var iconsFolder: URL { folder.appendingPathComponent("icons", isDirectory: true) }

    private convenience init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.init(folder: support.appendingPathComponent("Orbit", isDirectory: true))
    }

    /// `folder` is injectable so tests never touch real user data.
    init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: iconsFolder, withIntermediateDirectories: true)
        load()
    }

    // MARK: - Editing

    func add(fileURLs: [URL]) {
        for url in fileURLs {
            guard let item = Self.makeItem(for: url),
                  !items.contains(where: { $0.path == item.path && $0.kind == item.kind }) else { continue }
            items.append(item)
            renderIcon(for: item)
        }
        save()
    }

    /// Returns false if `text` isn't a usable web address.
    @discardableResult
    func addWebsite(_ text: String, title: String? = nil) -> Bool {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.contains("://") { trimmed = "https://" + trimmed }
        guard let url = URL(string: trimmed), let host = url.host, host.contains(".") else { return false }
        let name = title?.isEmpty == false ? title! : host.replacingOccurrences(of: "www.", with: "")
        let item = LauncherItem(kind: .url, title: name, urlString: url.absoluteString)
        items.append(item)
        renderIcon(for: item)
        save()
        return true
    }

    func remove(at indexes: IndexSet) {
        for i in indexes where i < items.count {
            let id = items[i].id
            iconCache[id] = nil
            try? FileManager.default.removeItem(at: iconURL(id))
        }
        items = items.enumerated().filter { !indexes.contains($0.offset) }.map(\.element)
        save()
    }

    func move(from source: IndexSet, to destination: Int) {
        let moving = source.map { items[$0] }
        var remaining = items.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let insertAt = destination - source.filter { $0 < destination }.count
        remaining.insert(contentsOf: moving, at: max(0, min(insertAt, remaining.count)))
        items = remaining
        save()
    }

    // MARK: - Using items

    /// Resolves an item to the URL to open. Refreshes stale bookmarks.
    func resolvedURL(for item: LauncherItem) -> URL? {
        if item.kind == .url { return item.urlString.flatMap(URL.init(string:)) }
        if let data = item.bookmark {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting],
                                  relativeTo: nil, bookmarkDataIsStale: &stale) {
                if stale, let index = items.firstIndex(where: { $0.id == item.id }) {
                    items[index].bookmark = try? url.bookmarkData()
                    items[index].path = url.path
                    save(notify: false)
                }
                return url
            }
        }
        return item.path.map { URL(fileURLWithPath: $0) }
    }

    func open(_ item: LauncherItem) {
        guard let url = resolvedURL(for: item) else { NSSound.beep(); return }
        if item.kind == .app {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    func icon(for item: LauncherItem) -> CGImage? {
        if let cached = iconCache[item.id] { return cached }
        if let source = CGImageSourceCreateWithURL(iconURL(item.id) as CFURL, nil),
           let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            iconCache[item.id] = image
            return image
        }
        renderIcon(for: item) // cache file missing: rebuild it
        return iconCache[item.id]
    }

    /// Small icon for the settings list.
    func listIcon(for item: LauncherItem) -> NSImage? {
        icon(for: item).map { NSImage(cgImage: $0, size: NSSize(width: 16, height: 16)) }
    }

    // MARK: - Private

    private static func makeItem(for url: URL) -> LauncherItem? {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .contentTypeKey])
        let isApp = values?.contentType?.conforms(to: .application) == true
        let kind: LauncherItem.Kind = isApp ? .app : (values?.isDirectory == true && values?.isPackage != true ? .folder : .file)
        var title = FileManager.default.displayName(atPath: url.path)
        if isApp, title.hasSuffix(".app") { title = String(title.dropLast(4)) }
        return LauncherItem(kind: kind, title: title, bookmark: try? url.bookmarkData(),
                            path: url.path, bundleID: isApp ? Bundle(url: url)?.bundleIdentifier : nil)
    }

    private func renderIcon(for item: LauncherItem) {
        let size = NSSize(width: Self.iconPixels, height: Self.iconPixels)
        let image: NSImage
        if item.kind == .url {
            image = Self.websiteIcon(size: size)
        } else if let path = resolvedURL(for: item)?.path ?? item.path {
            image = NSWorkspace.shared.icon(forFile: path)
        } else {
            return
        }
        var rect = CGRect(origin: .zero, size: size)
        guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return }
        iconCache[item.id] = cg
        let rep = NSBitmapImageRep(cgImage: cg)
        try? rep.representation(using: .png, properties: [:])?.write(to: iconURL(item.id), options: .atomic)
    }

    private static func websiteIcon(size: NSSize) -> NSImage {
        NSImage(size: size, flipped: false) { rect in
            let inset = rect.insetBy(dx: rect.width * 0.08, dy: rect.height * 0.08)
            let bg = NSBezierPath(roundedRect: inset, xRadius: inset.width * 0.22, yRadius: inset.width * 0.22)
            NSGradient(starting: NSColor.systemTeal, ending: NSColor.systemBlue)?.draw(in: bg, angle: -90)
            let config = NSImage.SymbolConfiguration(pointSize: inset.width * 0.5, weight: .medium)
                .applying(.init(paletteColors: [.white]))
            if let globe = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)?
                .withSymbolConfiguration(config) {
                let s = globe.size
                globe.draw(in: NSRect(x: rect.midX - s.width / 2, y: rect.midY - s.height / 2,
                                      width: s.width, height: s.height))
            }
            return true
        }
    }

    private func iconURL(_ id: UUID) -> URL { iconsFolder.appendingPathComponent("\(id.uuidString).png") }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        items = (try? JSONDecoder().decode([LauncherItem].self, from: data)) ?? []
    }

    private func save(notify: Bool = true) {
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: fileURL, options: .atomic)
        }
        if notify { NotificationCenter.default.post(name: Self.didChange, object: self) }
    }
}
