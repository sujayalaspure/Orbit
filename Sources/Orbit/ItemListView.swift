import AppKit
import UniformTypeIdentifiers

/// A bordered list with +/− buttons, optional drag-to-reorder and file drops.
/// Used for both "Hidden apps" and "Launcher" in Settings.
final class ItemListView: NSView, NSTableViewDataSource, NSTableViewDelegate {
    var count: () -> Int = { 0 }
    var content: (Int) -> (title: String, subtitle: String?, icon: NSImage?) = { _ in ("", nil, nil) }
    var onAdd: ((NSView) -> Void)?
    var onRemove: ((IndexSet) -> Void)?
    /// Set to enable drag-to-reorder.
    var onMove: ((IndexSet, Int) -> Void)?
    /// Set to accept files dropped from Finder.
    var onDropFiles: (([URL]) -> Void)?

    let table = NSTableView()
    private let buttons = NSSegmentedControl()
    private static let rowType = NSPasteboard.PasteboardType("app.orbit.row")

    init(height: CGFloat, emptyHint: String) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        table.addTableColumn(NSTableColumn(identifier: .init("item")))
        table.headerView = nil
        table.rowHeight = 24
        table.style = .inset
        table.allowsMultipleSelection = true
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel(emptyHint)

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let hint = NSTextField(labelWithString: emptyHint)
        hint.textColor = .tertiaryLabelColor
        hint.alignment = .center
        hint.translatesAutoresizingMaskIntoConstraints = false
        hint.identifier = .init("emptyHint")

        buttons.segmentCount = 2
        buttons.setImage(NSImage(named: NSImage.addTemplateName), forSegment: 0)
        buttons.setImage(NSImage(named: NSImage.removeTemplateName), forSegment: 1)
        buttons.segmentStyle = .smallSquare
        buttons.trackingMode = .momentary
        buttons.target = self
        buttons.action = #selector(buttonClicked(_:))
        buttons.translatesAutoresizingMaskIntoConstraints = false

        for v in [scroll, hint, buttons] { addSubview(v) }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.heightAnchor.constraint(equalToConstant: height),
            hint.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            hint.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            hint.widthAnchor.constraint(lessThanOrEqualTo: scroll.widthAnchor, constant: -24),
            buttons.topAnchor.constraint(equalTo: scroll.bottomAnchor),
            buttons.leadingAnchor.constraint(equalTo: leadingAnchor),
            buttons.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func setTooltips(add: String, remove: String) {
        buttons.setToolTip(add, forSegment: 0)
        buttons.setToolTip(remove, forSegment: 1)
    }

    func reload() {
        var types: [NSPasteboard.PasteboardType] = []
        if onMove != nil { types.append(Self.rowType) }
        if onDropFiles != nil { types.append(.fileURL) }
        table.registerForDraggedTypes(types)
        table.reloadData()
        let empty = count() == 0
        subviews.first { $0.identifier == .init("emptyHint") }?.isHidden = !empty
        updateButtons()
    }

    private func updateButtons() {
        buttons.setEnabled(!table.selectedRowIndexes.isEmpty, forSegment: 1)
    }

    @objc private func buttonClicked(_ sender: NSSegmentedControl) {
        if sender.selectedSegment == 0 {
            onAdd?(sender)
        } else {
            let rows = table.selectedRowIndexes
            table.deselectAll(nil)
            onRemove?(rows)
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 51 || event.keyCode == 117, !table.selectedRowIndexes.isEmpty { // delete
            let rows = table.selectedRowIndexes
            table.deselectAll(nil)
            onRemove?(rows)
        } else {
            super.keyDown(with: event)
        }
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { count() }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: .init("cell"), owner: self) as? NSTableCellView ?? makeCell()
        let c = content(row)
        cell.textField?.stringValue = c.title
        cell.textField?.toolTip = c.subtitle
        cell.imageView?.image = c.icon
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) { updateButtons() }

    // Reorder + file drops
    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard onMove != nil else { return nil }
        let item = NSPasteboardItem()
        item.setString(String(row), forType: Self.rowType)
        return item
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation op: NSTableView.DropOperation) -> NSDragOperation {
        tableView.setDropRow(row, dropOperation: .above)
        if info.draggingSource as? NSTableView === tableView { return onMove != nil ? .move : [] }
        return onDropFiles != nil ? .copy : []
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
                   dropOperation: NSTableView.DropOperation) -> Bool {
        let pb = info.draggingPasteboard
        if info.draggingSource as? NSTableView === tableView, let onMove {
            let rows = IndexSet(pb.pasteboardItems?.compactMap { $0.string(forType: Self.rowType).flatMap(Int.init) } ?? [])
            guard !rows.isEmpty else { return false }
            onMove(rows, row)
            return true
        }
        if let onDropFiles,
           let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            onDropFiles(urls)
            return true
        }
        return false
    }

    private func makeCell() -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = .init("cell")
        let image = NSImageView()
        let text = NSTextField(labelWithString: "")
        text.lineBreakMode = .byTruncatingTail
        for v in [image, text] {
            v.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(v)
        }
        cell.imageView = image
        cell.textField = text
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: 16),
            image.heightAnchor.constraint(equalToConstant: 16),
            text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6),
            text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}
