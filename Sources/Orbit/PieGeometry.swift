import CoreGraphics
import Foundation

/// Pure math for the pie: which slice a point falls in, and where slices sit.
/// Slice 0 is centred at 12 o'clock; indices grow clockwise.
struct PieGeometry {
    var count: Int
    var outerRadius: CGFloat
    var deadZoneRadius: CGFloat

    var sliceAngle: CGFloat { count > 0 ? (2 * .pi) / CGFloat(count) : 0 }

    /// Index of the slice under `offset` (point relative to the centre, y up),
    /// or nil inside the dead zone. Points beyond the outer radius still select,
    /// so a fast flick in a direction always works.
    func sliceIndex(at offset: CGPoint) -> Int? {
        guard count > 0 else { return nil }
        let distance = hypot(offset.x, offset.y)
        guard distance >= deadZoneRadius else { return nil }
        // Angle measured clockwise from 12 o'clock, in [0, 2π).
        var angle = atan2(offset.x, offset.y)
        if angle < 0 { angle += 2 * .pi }
        let shifted = angle + sliceAngle / 2
        return Int(shifted / sliceAngle) % count
    }

    /// Centre angle of a slice, clockwise from 12 o'clock.
    func centerAngle(of index: Int) -> CGFloat { CGFloat(index) * sliceAngle }

    /// Position of a slice's icon relative to the pie centre (y up).
    func iconCenter(of index: Int, radius: CGFloat) -> CGPoint {
        let a = centerAngle(of: index)
        return CGPoint(x: sin(a) * radius, y: cos(a) * radius)
    }

    /// Largest icon that fits in a slice at `radius`, capped at `maxSize`.
    func iconSize(radius: CGFloat, maxSize: CGFloat) -> CGFloat {
        guard count > 1 else { return maxSize }
        let chord = 2 * radius * sin(sliceAngle / 2)
        return max(20, min(maxSize, chord * 0.78))
    }
}
