import CoreGraphics

/// The mouse's drawn home stays at the original plate location. Only the
/// close section of cable bends when the physical pointer moves.
struct MousePropMotion {
    private static let body = CGRect(x: 59, y: 616, width: 86, height: 77)
    private static let movingPart = CGRect(x: 24, y: 610, width: 135, height: 108)
    private let image: CGImage

    init?(props: CGImage) {
        guard let image = props.cropping(to: Self.body) else { return nil }
        self.image = image
    }

    func needsMotion(offset: CGPoint, pressure: Double) -> Bool {
        hypot(offset.x, offset.y) > 0.35 || pressure > 0.08
    }

    func clipOutMovingPart(of canvas: CGRect, context: CGContext) {
        context.addRect(canvas)
        context.addRect(Self.movingPart)
        context.clip(using: .evenOdd)
    }

    func draw(offset: CGPoint, pressure: Double, context: CGContext) {
        let y = offset.y + 2.2 * pressure
        context.saveGState()
        context.setStrokeColor(red: 0.43, green: 0.43, blue: 0.40, alpha: 0.85)
        context.setLineWidth(2.1)
        context.setLineCap(.round)
        context.move(to: CGPoint(x: 64, y: 718))
        context.addCurve(to: CGPoint(x: 85 + offset.x, y: 690 + y),
                         control1: CGPoint(x: 76, y: 712),
                         control2: CGPoint(x: 81 + 0.75 * offset.x, y: 701 + y))
        context.strokePath()
        TypingArtwork.draw(image, in: Self.body.offsetBy(dx: offset.x, dy: y), context: context)
        context.restoreGState()
    }
}
