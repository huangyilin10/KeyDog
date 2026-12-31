import CoreGraphics
import Foundation
import ImageIO

/// A native clip of the authored turn, crouch, sniff and nose nudge. At either
/// end it blends into the same seated artwork as the live skeletal rig.
struct PaperPlay {
    private static let returnFade: TimeInterval = 0.38
    private static let canvas = CGRect(x: 0, y: 0, width: 840, height: 752)
    private static let paperBounds = CGRect(x: 92, y: 480, width: 84, height: 80)

    private let clip: PaperClip
    private let idle: CGImage
    private let props: CGImage
    private let deck: CGImage
    private let buffer: CGContext
    private var started: TimeInterval?
    private var recovery: Recovery?

    // Sample a single authored pose at a time. Cross-fading the crouch into
    // the upright rig would show two heads, especially on a dark desktop.
    private struct Recovery {
        let began: TimeInterval
        let elapsed: TimeInterval
        let keepsPaper: Bool
        let end: TimeInterval

        func sample(at now: TimeInterval) -> TimeInterval {
            guard now > began else { return elapsed }
            let progress = (now - began) / (end - began)
            if keepsPaper {
                // Before the exit, reverse the approach. Skip the repeated
                // sniffs, but let a partially rolled ball travel back first.
                let rollStart = 3.85
                let rollFraction = elapsed > rollStart ? 0.20 : 0.0
                if progress < rollFraction {
                    return elapsed + (rollStart - elapsed) * progress / rollFraction
                }
                let crouch = min(elapsed, 2.35)
                let seated = min(crouch, 0.36)
                return crouch + (seated - crouch) * (progress - rollFraction) / (1 - rollFraction)
            }
            // After the exit only the forward sit-up frames are ball-free.
            let rise = max(5.40, elapsed)
            return rise + (max(6.92, rise) - rise) * progress
        }
    }

    init?(artwork: TypingArtwork, bundle: Bundle = .main) {
        func load(_ name: String) -> CGImage? {
            guard let url = bundle.url(forResource: name, withExtension: "png"),
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  image.width == Int(Self.canvas.width), image.height == Int(Self.canvas.height)
            else { return nil }
            return image
        }
        guard let clip = PaperClip(bundle: bundle),
              let props = load("props"), let deck = load("deck"),
              let buffer = CGContext(data: nil, width: Int(Self.canvas.width), height: Int(Self.canvas.height),
                                     bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        // The two clip endpoints must match the pose rendered on the next
        // display tick. Cache that pose once, including its chest and paws.
        buffer.saveGState()
        buffer.translateBy(x: 0, y: Self.canvas.height)
        buffer.scaleBy(x: 1, y: -1)
        buffer.interpolationQuality = .high
        artwork.draw(in: Self.canvas, context: buffer, pose: .idle, motion: TypingBodyMotion())
        buffer.restoreGState()
        guard let idle = buffer.makeImage() else { return nil }
        self.clip = clip
        self.idle = idle
        self.props = props
        self.deck = deck
        self.buffer = buffer
    }

    @discardableResult
    mutating func start(at now: TimeInterval) -> Bool {
        guard canStart(at: now) else { return false }
        recovery = nil
        started = now
        return true
    }

    mutating func interrupt(at now: TimeInterval) {
        guard recovery == nil, let started, isActive(at: now) else { return }
        let elapsed = now - started
        let alreadySeated = elapsed <= clip.transitionDuration
            || elapsed >= clip.duration - clip.transitionDuration - clip.frameDuration
        recovery = Recovery(began: now, elapsed: elapsed, keepsPaper: elapsed < clip.paperExit,
                            end: alreadySeated ? now : now + 0.12)
    }

    func canStart(at now: TimeInterval) -> Bool {
        !needsUpdate(at: now)
    }

    func needsUpdate(at now: TimeInterval) -> Bool {
        guard let started else { return false }
        if let recovery, recovery.keepsPaper { return now < recovery.end }
        return now - started < clip.paperReturn + Self.returnFade
    }

    func isActive(at now: TimeInterval) -> Bool {
        guard let started else { return false }
        if let recovery { return now < recovery.end }
        let elapsed = now - started
        return elapsed >= 0 && elapsed < clip.duration
    }

    func paperOpacity(at now: TimeInterval) -> CGFloat {
        guard let started else { return 1 }
        if recovery?.keepsPaper == true { return 1 }
        return Self.ease((now - started - clip.paperReturn) / Self.returnFade)
    }

    private func frameIndex(at now: TimeInterval) -> Int? {
        guard let started, isActive(at: now) else { return nil }
        return clip.frameIndex(at: recovery?.sample(at: now) ?? (now - started))
    }

    // Ear-to-chin bounds in the same 840 × 752 coordinates as the live rig.
    // These indices include the seven seated frames at the start of the clip.
    private static let headTrack: [(frame: Int, bounds: CGRect)] = [
        (  0, CGRect(x: 318, y:  20, width: 277, height: 298)),
        ( 12, CGRect(x: 318, y:  20, width: 277, height: 298)),
        ( 23, CGRect(x: 292, y:  30, width: 265, height: 286)),
        ( 31, CGRect(x: 269, y:  36, width: 269, height: 278)),
        ( 38, CGRect(x: 269, y:  38, width: 269, height: 278)),
        ( 43, CGRect(x: 238, y:  80, width: 254, height: 276)),
        ( 54, CGRect(x: 196, y: 159, width: 247, height: 275)),
        ( 63, CGRect(x: 158, y: 220, width: 242, height: 277)),
        ( 70, CGRect(x: 161, y: 241, width: 228, height: 280)),
        (111, CGRect(x: 161, y: 241, width: 228, height: 280)),
        (117, CGRect(x: 132, y: 241, width: 228, height: 280)),
        (121, CGRect(x: 127, y: 241, width: 228, height: 280)),
        (126, CGRect(x: 161, y: 241, width: 228, height: 280)),
        (162, CGRect(x: 161, y: 241, width: 228, height: 280)),
        (171, CGRect(x: 194, y: 158, width: 245, height: 279)),
        (180, CGRect(x: 230, y:  80, width: 259, height: 275)),
        (186, CGRect(x: 257, y:  39, width: 263, height: 278)),
        (192, CGRect(x: 269, y:  36, width: 269, height: 278)),
        (199, CGRect(x: 292, y:  30, width: 265, height: 286)),
        (207, CGRect(x: 318, y:  20, width: 277, height: 298))
    ]

    func headBounds(at now: TimeInterval) -> CGRect? {
        guard let index = frameIndex(at: now) else { return nil }
        let track = Self.headTrack
        guard let next = track.firstIndex(where: { $0.frame > index }) else { return track.last?.bounds }
        let a = track[next - 1], b = track[next]
        let t = CGFloat(index - a.frame) / CGFloat(b.frame - a.frame)
        func mix(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }
        return CGRect(x: mix(a.bounds.minX, b.bounds.minX), y: mix(a.bounds.minY, b.bounds.minY),
                      width: mix(a.bounds.width, b.bounds.width), height: mix(a.bounds.height, b.bounds.height))
    }

    func frame(at now: TimeInterval) -> CGImage? {
        guard let index = frameIndex(at: now) else { return nil }
        if let cached = clip.image, cached.index == index { return cached.frame }
        guard let overlay = clip.overlay(at: index) else { return nil }
        let elapsed = clip.time(at: index)
        let animated = Self.ease(elapsed / clip.transitionDuration)
            * Self.ease((clip.duration - elapsed - clip.frameDuration) / clip.transitionDuration)

        buffer.clear(Self.canvas)
        buffer.saveGState()
        defer { buffer.restoreGState() }
        buffer.translateBy(x: 0, y: Self.canvas.height)
        buffer.scaleBy(x: 1, y: -1)
        buffer.interpolationQuality = .high
        if animated < 1 {
            buffer.setAlpha(1 - animated)
            if elapsed < clip.paperExit {
                Self.draw(idle, in: Self.canvas, context: buffer)
            } else {
                drawWithoutPaper(idle)
            }
            buffer.setAlpha(animated)
            buffer.setBlendMode(.plusLighter)
            buffer.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        drawWithoutPaper(props)
        Self.draw(deck, in: Self.canvas, context: buffer)
        Self.draw(overlay, in: clip.destination, context: buffer)
        if animated < 1 { buffer.endTransparencyLayer() }
        guard let composed = buffer.makeImage() else { return nil }
        clip.image = (index, composed)
        return composed
    }

    private func drawWithoutPaper(_ image: CGImage) {
        buffer.saveGState()
        buffer.addRect(Self.canvas)
        buffer.addRect(Self.paperBounds)
        buffer.clip(using: .evenOdd)
        Self.draw(image, in: Self.canvas, context: buffer)
        buffer.restoreGState()
    }

    private static func draw(_ image: CGImage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    private static func ease(_ value: TimeInterval) -> CGFloat {
        let progress = min(1, max(0, value))
        return CGFloat(progress * progress * (3 - 2 * progress))
    }
}

private final class PaperClip {
    private struct Manifest: Decodable {
        let framesPerSecond: Double
        let frames: Int
        let columns: Int
        let rows: Int
        let width: Int
        let height: Int
        let x: Int
        let y: Int
        let paperExit: TimeInterval
    }

    private let manifest: Manifest
    private let sheets: [URL]
    private var cachedSheet: (index: Int, image: CGImage)?
    var image: (index: Int, frame: CGImage)?

    private static let transitionFrames = 7
    var duration: TimeInterval { Double(frameCount) * frameDuration }
    var frameDuration: TimeInterval { 1 / manifest.framesPerSecond }
    var transitionDuration: TimeInterval { Double(Self.transitionFrames) * frameDuration }
    var paperExit: TimeInterval { manifest.paperExit + transitionDuration }
    var paperReturn: TimeInterval { paperExit + 10 }
    var destination: CGRect {
        CGRect(x: manifest.x * 2, y: manifest.y * 2, width: manifest.width * 2, height: manifest.height * 2)
    }
    private var capacity: Int { manifest.columns * manifest.rows }
    private var frameCount: Int { manifest.frames + 2 * Self.transitionFrames }

    init?(bundle: Bundle) {
        guard let url = bundle.url(forResource: "paper-play", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
              (1...60).contains(manifest.framesPerSecond), (1...900).contains(manifest.frames),
              (1...8).contains(manifest.columns), (1...8).contains(manifest.rows),
              (1...420).contains(manifest.width), (1...376).contains(manifest.height),
              (0...419).contains(manifest.x), manifest.x + manifest.width <= 420,
              (0...375).contains(manifest.y), manifest.y + manifest.height <= 376,
              manifest.paperExit >= 0, manifest.paperExit < Double(manifest.frames) / manifest.framesPerSecond
        else { return nil }
        self.manifest = manifest
        let capacity = manifest.columns * manifest.rows
        let count = (manifest.frames + capacity - 1) / capacity
        let assets = (0..<count).compactMap { index in
            bundle.url(forResource: String(format: "paper-play-%02d", index), withExtension: "png")
        }
        guard assets.count == count else { return nil }
        self.sheets = assets
    }

    func time(at frame: Int) -> TimeInterval { Double(frame) / manifest.framesPerSecond }

    func frameIndex(at time: TimeInterval) -> Int {
        min(frameCount - 1, Int(time * manifest.framesPerSecond))
    }

    func overlay(at index: Int) -> CGImage? {
        // Keep the entrance and exit blends on a fully seated frame so the
        // two poses do not compete while the head turns.
        let animationIndex = min(manifest.frames - 1, max(0, index - Self.transitionFrames))
        let group = animationIndex / capacity
        if cachedSheet?.index != group {
            guard let file = CGImageSourceCreateWithURL(sheets[group] as CFURL, nil),
                  let sheet = CGImageSourceCreateImageAtIndex(
                    file, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
                  sheet.width == manifest.width * manifest.columns,
                  sheet.height == manifest.height * manifest.rows,
                  let atlas = CGContext(data: nil, width: sheet.width, height: sheet.height,
                                        bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            // Cropping a lazy PNG provider can decode an entire sheet for
            // every cell draw. Store one bitmap-backed atlas per group.
            atlas.setBlendMode(.copy)
            atlas.draw(sheet, in: CGRect(x: 0, y: 0, width: sheet.width, height: sheet.height))
            guard let unpacked = atlas.makeImage() else { return nil }
            cachedSheet = (group, unpacked)
        }
        let cell = animationIndex % capacity
        return cachedSheet?.image.cropping(to: CGRect(
            x: cell % manifest.columns * manifest.width,
            y: cell / manifest.columns * manifest.height,
            width: manifest.width,
            height: manifest.height
        ))
    }
}
