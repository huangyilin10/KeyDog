import AppKit

@main
struct KeyDog {
    @MainActor
    static func main() {
        if CommandLine.arguments.dropFirst() == ["--check-install"] {
            let success = checkInstall()
            print(success ? "KeyDog assets and animation are ready." : "KeyDog installation is incomplete.")
            exit(success ? EXIT_SUCCESS : EXIT_FAILURE)
        }
        let app = NSApplication.shared
        let controller = PetController()
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }

    private static func checkInstall() -> Bool {
        guard let artwork = TypingArtwork(), var paper = PaperPlay(artwork: artwork),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 280, height: 251, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return false }
        let bounds = CGRect(x: 0, y: 0, width: context.width, height: context.height)
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        var input = TypingPlayback()
        var motion = TypingBodyMotion()
        input.press(.a, at: 1)
        input.press(.p, at: 1.04)
        let pose = input.pose(at: 1.2)
        guard pose.aPressure == 1, pose.pPressure == 1 else { return false }
        motion.advance(pose: pose, by: 0.045, focus: input.focus(at: 1.2))
        artwork.draw(in: bounds, context: context, pose: pose, motion: motion)
        guard context.makeImage() != nil else { return false }
        var mouseMotion = TypingBodyMotion()
        for _ in 0..<25 {
            mouseMotion.advance(pose: .idle, by: 1 / 60, mouse: true, mouseOffset: CGPoint(x: 18, y: -8))
        }
        guard mouseMotion.mouseOffset.x > 16, mouseMotion.mouseOffset.y < -7,
              abs(mouseMotion.leftPad.x - 115 - mouseMotion.mouseOffset.x) < 1,
              abs(mouseMotion.rightPad.x - 458) < 1 else { return false }
        context.clear(bounds)
        artwork.draw(in: bounds, context: context, pose: .idle, motion: mouseMotion)
        return context.makeImage() != nil && paper.start(at: 2)
            && paper.frame(at: 3.5) != nil && paper.frame(at: 7) != nil
    }
}
