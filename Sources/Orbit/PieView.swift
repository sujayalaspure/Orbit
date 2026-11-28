import AppKit
import QuartzCore

/// What the pie displays. Kept minimal so later rings (launcher, music…) can reuse it.
struct PieItem {
    let title: String
    let icon: CGImage?
}

/// Layer-backed view that renders the pie with Core Animation.
/// No `draw(_:)` override: all drawing is done by the GPU compositor, and layers
/// are reused between shows so opening the pie allocates almost nothing.
final class PieView: NSView {
    static let outerRadius: CGFloat = 140
    static let innerRadius: CGFloat = 46
    static let maxIconSize: CGFloat = 56
    static let margin: CGFloat = 12

    static var diameter: CGFloat { (outerRadius + margin) * 2 }

    var onClick: (() -> Void)?

    private(set) var geometry = PieGeometry(count: 0, outerRadius: outerRadius, deadZoneRadius: innerRadius)
    private(set) var selectedIndex: Int?

    private let discLayer = CAShapeLayer()
    private let hubLayer = CAShapeLayer()
    private let highlightLayer = CAShapeLayer()
    private let labelLayer = CATextLayer()
    private var iconLayers: [CALayer] = []
    private var items: [PieItem] = []

    private var center: CGPoint { CGPoint(x: bounds.midX, y: bounds.midY) }
    private var iconRadius: CGFloat { (Self.outerRadius + Self.innerRadius) / 2 }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        guard let root = layer else { return }

        for l in [discLayer, highlightLayer, hubLayer] { root.addSublayer(l) }

        highlightLayer.opacity = 0
        hubLayer.lineWidth = 0

        labelLayer.alignmentMode = .center
        labelLayer.truncationMode = .end
        labelLayer.isWrapped = false
        labelLayer.fontSize = 12
        labelLayer.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        root.addSublayer(labelLayer)

        setAccessibilityRole(.group)
        setAccessibilityLabel("App switcher")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) { onClick?() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    override func layout() {
        super.layout()
        layoutStaticLayers()
    }

    // MARK: - Content

    func setItems(_ newItems: [PieItem], scale: CGFloat) {
        items = newItems
        geometry.count = newItems.count
        selectedIndex = nil

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        // Grow the layer pool only when needed; extra layers are just hidden.
        while iconLayers.count < newItems.count {
            let l = CALayer()
            l.contentsGravity = .resizeAspect
            l.minificationFilter = .trilinear
            layer?.insertSublayer(l, below: labelLayer)
            iconLayers.append(l)
        }

        let size = geometry.iconSize(radius: iconRadius, maxSize: Self.maxIconSize)
        for (i, l) in iconLayers.enumerated() {
            guard i < newItems.count else { l.isHidden = true; l.contents = nil; continue }
            let p = geometry.iconCenter(of: i, radius: iconRadius)
            l.isHidden = false
            l.contents = newItems[i].icon
            l.contentsScale = scale
            l.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            l.position = CGPoint(x: center.x + p.x, y: center.y + p.y)
            l.transform = CATransform3DIdentity
        }

        labelLayer.contentsScale = scale
        labelLayer.string = newItems.isEmpty ? "No apps" : ""
        highlightLayer.opacity = 0
        applyColors()
        layoutStaticLayers()
        CATransaction.commit()
    }

    /// Updates the highlighted slice. Returns true if the selection changed.
    @discardableResult
    func select(_ index: Int?) -> Bool {
        guard index != selectedIndex else { return false }
        let previous = selectedIndex
        selectedIndex = index

        CATransaction.begin()
        CATransaction.setAnimationDuration(0.12)
        if let previous, previous < iconLayers.count {
            iconLayers[previous].transform = CATransform3DIdentity
        }
        if let index, index < items.count {
            iconLayers[index].transform = CATransform3DMakeScale(1.18, 1.18, 1)
            // Path swaps are instant; only the fade/scale animate.
            CATransaction.setDisableActions(true)
            highlightLayer.path = wedgePath(for: index)
            CATransaction.setDisableActions(false)
            highlightLayer.opacity = 1
            labelLayer.string = items[index].title
        } else {
            highlightLayer.opacity = 0
            labelLayer.string = items.isEmpty ? "No apps" : ""
        }
        CATransaction.commit()
        return true
    }

    // MARK: - Drawing helpers

    private func layoutStaticLayers() {
        let c = center
        let R = Self.outerRadius, r = Self.innerRadius
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for l in [discLayer, hubLayer, highlightLayer] { l.frame = bounds }
        discLayer.path = CGPath(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R), transform: nil)
        hubLayer.path = CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), transform: nil)
        let labelHeight: CGFloat = 16
        labelLayer.frame = CGRect(x: c.x - r + 6, y: c.y - labelHeight / 2 - 1, width: 2 * r - 12, height: labelHeight)
        CATransaction.commit()
    }

    private func wedgePath(for index: Int) -> CGPath {
        let c = center
        let R = Self.outerRadius - 4, r = Self.innerRadius + 4
        let mid = geometry.centerAngle(of: index)
        let half = geometry.sliceAngle / 2
        // Convert "clockwise from 12 o'clock" to Core Graphics angles (counter-clockwise from 3 o'clock).
        let start = .pi / 2 - (mid - half)
        let end = .pi / 2 - (mid + half)
        let path = CGMutablePath()
        path.addArc(center: c, radius: R, startAngle: start, endAngle: end, clockwise: true)
        path.addArc(center: c, radius: r, startAngle: end, endAngle: start, clockwise: false)
        path.closeSubpath()
        return path
    }

    private func applyColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            discLayer.fillColor = NSColor.windowBackgroundColor.withAlphaComponent(0.92).cgColor
            discLayer.strokeColor = NSColor.separatorColor.cgColor
            discLayer.lineWidth = 1
            discLayer.shadowColor = NSColor.black.cgColor
            discLayer.shadowOpacity = 0.25
            discLayer.shadowRadius = 10
            discLayer.shadowOffset = CGSize(width: 0, height: -3)
            hubLayer.fillColor = NSColor.controlBackgroundColor.cgColor
            highlightLayer.fillColor = NSColor.controlAccentColor.withAlphaComponent(0.35).cgColor
            labelLayer.foregroundColor = NSColor.labelColor.cgColor
        }
        // Cheap shadow: give Core Animation the shape so it doesn't rasterize alpha.
        discLayer.shadowPath = discLayer.path
    }
}
