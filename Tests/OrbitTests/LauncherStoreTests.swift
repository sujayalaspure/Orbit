import XCTest
@testable import Orbit

final class LauncherStoreTests: XCTestCase {
    private var folder: URL!

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func testAddWebsiteNormalizesAddress() {
        let store = LauncherStore(folder: folder)
        XCTAssertTrue(store.addWebsite("www.example.com"))
        XCTAssertEqual(store.items.first?.urlString, "https://www.example.com")
        XCTAssertEqual(store.items.first?.title, "example.com")
        XCTAssertFalse(store.addWebsite("not a url"))
    }

    func testAddAppFolderAndFile() throws {
        let store = LauncherStore(folder: folder)
        let file = folder.appendingPathComponent("note.txt")
        try "hi".write(to: file, atomically: true, encoding: .utf8)
        store.add(fileURLs: [URL(fileURLWithPath: "/System/Applications/Calculator.app"),
                             URL(fileURLWithPath: NSTemporaryDirectory()), file])
        XCTAssertEqual(store.items.map(\.kind), [.app, .folder, .file])
        XCTAssertEqual(store.items[0].title, "Calculator")
        XCTAssertEqual(store.items[0].bundleID, "com.apple.calculator")
        XCTAssertNotNil(store.icon(for: store.items[0]))
        // Duplicates are ignored.
        store.add(fileURLs: [file])
        XCTAssertEqual(store.items.count, 3)
    }

    func testMoveAndPersistence() {
        let store = LauncherStore(folder: folder)
        ["a.com", "b.com", "c.com"].forEach { store.addWebsite($0) }
        store.move(from: IndexSet(integer: 0), to: 3) // a to the end
        XCTAssertEqual(store.items.map(\.title), ["b.com", "c.com", "a.com"])
        store.move(from: IndexSet(integer: 2), to: 0) // back to the front
        XCTAssertEqual(store.items.map(\.title), ["a.com", "b.com", "c.com"])
        store.remove(at: IndexSet(integer: 1))

        let reloaded = LauncherStore(folder: folder)
        XCTAssertEqual(reloaded.items.map(\.title), ["a.com", "c.com"])
    }
}
