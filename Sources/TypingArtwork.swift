import CoreGraphics
import Foundation
import ImageIO


struct TypingArtwork {
    static let size = CGSize(width: 840, height: 752)
    static let paperBounds = CGRect(x: 92, y: 480, width: 84, height: 79)

    private let torso: CGImage
    private let props: CGImage
    private let deskMouse: MousePropMotion
    private let deck: CGImage

    init?(bundle: Bundle = .main) {
        func load(_ name: String) -> CGImage? {
            let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
            guard let url = bundle.url(forResource: name, withExtension: "png"),
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, options),
                  image.width == Int(Self.size.width), image.height == Int(Self.size.height) else { return nil }
            return image
        }
        guard let torso = load("torso"),
              let props = load("props"), let deskMouse = MousePropMotion(props: props), let deck = load("deck")
        else { return nil }
        self.torso = torso
        self.props = props
        self.deskMouse = deskMouse
        self.deck = deck
    }

    func draw(in bounds: CGRect, context: CGContext, pose: TypingPlayback.Pose, motion: TypingBodyMotion,
              paperOpacity: CGFloat = 1) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: bounds.minX, y: bounds.minY)
        context.scaleBy(x: bounds.width / Self.size.width, y: bounds.height / Self.size.height)
        let canvas = CGRect(origin: .zero, size: Self.size)
        let seated = WorkingPose(context: context, motion: motion)
        let head = ShibaHead(motion: motion)
        head.rim(context: context)
        seated.rim()
        drawTail(canvas: canvas, tailAngle: motion.tailAngle, context: context)
        seated.chest()
        if deskMouse.needsMotion(offset: motion.mouseOffset, pressure: motion.mousePressure) {
            context.saveGState()
            deskMouse.clipOutMovingPart(of: canvas, context: context)
            drawPaperLayer(props, in: canvas, opacity: paperOpacity, context: context)
            context.restoreGState()
            deskMouse.draw(offset: motion.mouseOffset, pressure: motion.mousePressure, context: context)
        } else {
            drawPaperLayer(props, in: canvas, opacity: paperOpacity, context: context)
        }
        Self.draw(deck, in: canvas, context: context)
        for light in pose.lights { drawKey(light.key, pressure: light.intensity, context: context) }
        seated.paws()
        head.draw(context: context)
    }

    // Inner edge of the cream tail tip in the original 840 x 752 artwork.
    // The overlap with the haunch is shaded only on the gold fur.
    private static let goldCurl: CGPath = {
        let gold = CGMutablePath()
        gold.move(to: CGPoint(x: 575, y: 442))
        gold.addCurve(to: CGPoint(x: 615, y: 406),
                      control1: CGPoint(x: 578, y: 420), control2: CGPoint(x: 595, y: 406))
        gold.addCurve(to: CGPoint(x: 667, y: 457),
                      control1: CGPoint(x: 645, y: 406), control2: CGPoint(x: 667, y: 429))
        gold.addCurve(to: CGPoint(x: 618, y: 523),
                      control1: CGPoint(x: 667, y: 489), control2: CGPoint(x: 646, y: 514))
        gold.addLine(to: CGPoint(x: 574, y: 510))
        gold.closeSubpath()
        return gold
    }()

    private func drawTail(canvas: CGRect, tailAngle: CGFloat, context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        // Only sample the curl from the old seated illustration. Complete
        // the inner edge hidden behind the back in the original drawing.
        let pivot = CGPoint(x: 596, y: 507)
        let wag = CGAffineTransform(translationX: pivot.x, y: pivot.y)
            .rotated(by: tailAngle).translatedBy(x: -pivot.x, y: -pivot.y)
        context.concatenate(wag)
        let mask = CGMutablePath()
        mask.move(to: CGPoint(x: 606, y: 371))
        mask.addCurve(to: CGPoint(x: 573, y: 442),
                      control1: CGPoint(x: 582, y: 378),
                      control2: CGPoint(x: 570, y: 407))
        Coat.stroke(mask, context, 0xFFF9F2, width: 7)
        mask.addLine(to: CGPoint(x: 566, y: 492))
        mask.addLine(to: CGPoint(x: 645, y: 546))
        mask.addLine(to: CGPoint(x: 746, y: 546))
        mask.addLine(to: CGPoint(x: 746, y: 340))
        mask.addLine(to: CGPoint(x: 606, y: 340))
        mask.closeSubpath()
        context.addPath(mask)
        context.clip()
        Self.draw(torso, in: canvas, context: context)

        // The clip follows the curl, but the leg casting the shadow stays seated.
        context.addPath(Self.goldCurl)
        context.clip()
        context.concatenate(wag.inverted())
        WorkingPose.drawKneeShadow(in: context)
    }

    private func drawPaperLayer(_ image: CGImage, in canvas: CGRect, opacity: CGFloat, context: CGContext) {
        if opacity >= 0.999 {
            Self.draw(image, in: canvas, context: context)
            return
        }
        context.saveGState()
        context.addRect(canvas)
        context.addRect(Self.paperBounds)
        context.clip(using: .evenOdd)
        Self.draw(image, in: canvas, context: context)
        context.restoreGState()

        if opacity > 0.001 {
            context.saveGState()
            context.clip(to: Self.paperBounds)
            context.setAlpha(opacity)
            Self.draw(image, in: canvas, context: context)
            context.restoreGState()
        }
    }

    private func drawKey(_ key: TypingKey?, pressure: Double, context: CGContext) {
        guard pressure > 0.005, let key, let first = key.corners.first else { return }
        let path = CGMutablePath()
        path.move(to: first)
        for corner in key.corners.dropFirst() { path.addLine(to: corner) }
        path.closeSubpath()
        context.saveGState()
        context.setAlpha(pressure)
        context.setFillColor(red: 1, green: 0.71, blue: 0.075, alpha: 1)
        context.addPath(path)
        context.fillPath()
        context.setLineWidth(3.5)
        context.setStrokeColor(red: 0.90, green: 0.40, blue: 0.04, alpha: 1)
        context.move(to: key.corners[2])
        context.addLine(to: key.corners[3])
        context.strokePath()
        context.restoreGState()
    }

    // Core Graphics draws decoded images bottom-up in the top-down pet canvas.
    static func draw(_ image: CGImage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }
}
