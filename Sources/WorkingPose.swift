import CoreGraphics
import Foundation
import simd

/// Camera coordinates are illustration points in X/Y, positive Z towards
/// the viewer. The desk comes forward with each row. Each paw has a frame
/// (forward, side and top) independent of the elbow. Only the shoulder
/// blade may slide to accommodate a wide chord. Neither bone scales.
struct Foreleg {
  let shoulder, elbow, wrist, knuckle, root: Point3
  let forward, across, top: Point3
  let side, lift, contact: Double
  private let mouseReach: Double
  static let upper = 134.0, lower = 144.0

  static func keyboardSlide(_ motion: TypingBodyMotion, left: Bool) -> Double {
    let paw = left ? motion.leftPad : motion.rightPad
    let x = (left ? 360.0 : 540.0) + motion.shift.x + 32 * motion.mouseLeanWeight
    let y = 328 + motion.shift.y * 0.86
    let excess = hypot(paw.x - x, paw.y - y) - (upper + lower)
    return min(1, max(0, excess / 100))
  }

  init(_ motion: TypingBodyMotion, left: Bool) {
    let sign = left ? -1.0 : 1.0
    side = sign
    let p = left ? motion.leftPad : motion.rightPad
    lift = left ? motion.leftLift : motion.rightLift
    contact = left ? motion.leftDown : motion.rightDown
    let mouse = left ? motion.mouseAmount : 0
    mouseReach = mouse
    let yaw = left ? motion.leftYaw : motion.rightYaw
    let pitch = 0.585 + 0.19 * lift - 0.115 * contact - mouse * 0.035 + mouse * motion.scroll * 0.21
    let f = Point3(-sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
    let a = Point3(cos(yaw), 0, sin(yaw))
    let up = simd_cross(a, f)
    forward = f
    across = a
    top = up
    let z = 70 + max(0, p.y - 560) * 0.72 + 28 * mouse - 10 * lift
    let knuckle = Point3(p.x, p.y - 3, z)
    self.knuckle = knuckle
    let wrist = knuckle - 20 * f + 3 * up
    self.wrist = wrist
    let m = motion.mouseLeanWeight
    let shift = motion.shift
    // Only a wide chord opens both shoulders. The mouse is reached with
    // one scapula, while the other foreleg remains under the chest.
    let spread = max(0, abs(motion.rightPad.x - motion.leftPad.x) - 275)
    let opening = min(1, spread / 240) * (1 - motion.mouseAmount)
    // The reaching scapula slides forward independently. Keep the other
    // shoulder high so the dog's whole chest doesn't follow the mouse down.
    let socketX = 450 + shift.x + sign * (90 + 24 * opening) + 32 * m - 52 * mouse
    let socketY = 328 + shift.y * 0.86 - sign * m * 8 + 7 * opening
    let socket = Point3(socketX, socketY + 43 * mouse, 17 + 32 * motion.bend - sign * m * 26 + 19 * mouse)
    let slide = left ? motion.leftShoulder : motion.rightShoulder
    root = Point3(450 + shift.x + 15 * m + sign * (73 + 5 * m), socketY - 37 + 44 * slide, 12)
    let axis = simd_normalize(wrist - socket)
    // Retain a little bend at the elbow as the shoulder comes forward.
    let span = min(Self.upper + Self.lower - 2 - 10 * slide, simd_distance(wrist, socket))
    let shoulder = wrist - axis * span
    self.shoulder = shoulder
    let along = (Self.upper * Self.upper - Self.lower * Self.lower + span * span) / (2 * span)
    let radius = sqrt(max(0, Self.upper * Self.upper - along * along))
    let outside = min(1, max(0, (p.x - socketX) * sign / 105))
    let pole = Point3(sign * (-0.12 + 0.38 * motion.bend - 0.62 * outside - 0.23 * mouse),
                      0.12 + 0.48 * outside, -1)
    let orthogonal = pole - axis * simd_dot(pole, axis)
    let direction =
      simd_length_squared(orthogonal) > 0.0001 ? simd_normalize(orthogonal) : Point3(sign, 0, 0)
    elbow = shoulder + axis * along + direction * radius
  }

  func center(_ t: Double) -> Point3 {
    let u = 1 - t
    let near = 0.13 * shoulder + 0.87 * elbow
    let far = 0.64 * elbow + 0.36 * wrist
    return shoulder * (u * u * u) + near * (3 * u * u * t) + far * (3 * u * t * t) + wrist
      * (t * t * t)
  }

  /// Sweep a tapered circular section along the elbow arc. Its projection
  /// has round ends even when the forearm points straight into the camera.
  func silhouette() -> CGPath {
    let tube = CGMutablePath()
    // Trace the two tangents of a continuous tube. Individual overlapping
    // circles leave a scalloped edge when the paw is far from the shoulder.
    let join = center(0.1875)
    var samples: [Point3] = []
    for i in 0..<10 {
      let t = Double(i) / 10
      let u = 1 - t
      samples.append(root * (u * u) + shoulder * (2 * u * t) + join * (t * t))
    }
    for i in 6...32 { samples.append(center(Double(i) / 32)) }
    var other: [CGPoint] = []
    for i in samples.indices {
      let t = Double(max(0, i - 4)) / 32
      let p = samples[i]
      let d = samples[min(i + 1, samples.count - 1)] - samples[max(i - 1, 0)]
      let angle = atan2(d.y, d.x) + .pi / 2
      let taper = 39.0 - 15.5 * t + (0.5 - 4.5 * mouseReach) * sin(t * Double.pi)
      let r = taper * (1 + p.z / 2200)
      let dx = r * cos(angle), dy = r * sin(angle)
      let q = CGPoint(x: p.x, y: p.y)
      if i == 0 {
        tube.addArc(center: q, radius: r, startAngle: angle + .pi, endAngle: angle, clockwise: true)
      } else {
        tube.addLine(to: CGPoint(x: p.x + dx, y: p.y + dy))
      }
      if i == samples.count - 1 {
        tube.addArc(center: q, radius: r, startAngle: angle, endAngle: angle - .pi, clockwise: true)
      } else {
        other.append(CGPoint(x: p.x - dx, y: p.y - dy))
      }
    }
    for point in other.reversed() { tube.addLine(to: point) }
    tube.closeSubpath()
    return tube
  }

  func draw(in c: CGContext, tube: CGPath, reach: Double) {
    c.saveGState()
    c.setShadow(
      offset: CGSize(width: side * 1.5, height: -2), blur: 3, color: Coat.ink(0x783817, 0.26))
    Coat.fill(tube, c, 0xE99B34)
    c.restoreGState()
    Coat.wash(tube, c, 0xE99D36, 0xF0AC49)
    // The three toes sit on the end of a single cream mitten. Their
    // separation lines rotate and foreshorten with the sole.
    func local(_ x: Double, _ z: Double, _ h: Double) -> CGPoint {
      let v = knuckle + across * x + forward * z + top * h
      // The paw faces the desk at rest. Keep its contact point fixed while
      // the visible toes roll forward with the wrist.
      return CGPoint(x: knuckle.x + (v.x - knuckle.x) * (0.78 + 0.22 * reach),
                     y: knuckle.y + (v.y - knuckle.y) * (0.59 + 0.41 * reach))
    }
    let pad = CGMutablePath()
    pad.move(to: local(-25, -19, 1))
    pad.addCurve(to: local(25, -19, 1), control1: local(-17, -16, 19), control2: local(17, -16, 19))
    pad.addCurve(to: local(30, 20, 0), control1: local(33, -13, 1), control2: local(36, 12, -1))
    pad.addCurve(to: local(-30, 20, 0), control1: local(21, 33, -3), control2: local(-21, 33, -3))
    pad.addCurve(to: local(-25, -19, 1), control1: local(-36, 12, -1), control2: local(-33, -13, 1))
    pad.closeSubpath()
    Coat.wash(pad, c, 0xFFF2DD, 0xFBE0C8, edge: 0xD89D5A, width: 1.3)
    for x in [-10.7, 10.7] {
      let toe = CGMutablePath()
      toe.move(to: local(x, 28, -1))
      toe.addQuadCurve(to: local(x * 0.84, 13, 4), control: local(x * 1.12, 19, 1))
      Coat.stroke(toe, c, 0xDFAD82, width: 2.3)
    }
  }
}

struct WorkingPose {
  let context: CGContext
  let motion: TypingBodyMotion
  let ribCage: CGPath
  private let left, right: Foreleg
  private let leftTube, rightTube: CGPath
  init(context: CGContext, motion: TypingBodyMotion) {
    self.context = context
    self.motion = motion
    ribCage = Self.ribCage(for: motion)
    left = Foreleg(motion, left: true)
    right = Foreleg(motion, left: false)
    leftTube = left.silhouette()
    rightTube = right.silhouette()
  }
  func rim() {
    Coat.stroke(ribCage, context, 0xFFF9F2, width: 7)
    Coat.stroke(Self.seat, context, 0xFFF9F2, width: 7)
    for tube in [leftTube, rightTube] {
      Coat.stroke(tube, context, 0xFFFBF3, width: 7)
    }
  }
  // Project the two tufts and the rounded lower edge from the same chest
  // landmarks at every pose. The neck travels with the shoulder girdle,
  // the lower part stays near the ribs as the dog leans over the desk.
  private func ruff(shouldersOnly: Bool) -> CGPath {
    let shift = motion.shift
    let turn = motion.mouseLeanWeight
    func fur(_ x: Double, _ y: Double) -> CGPoint {
      let depth = min(1, max(0, (y - 320) / 206))
      return CGPoint(
        x: x + shift.x * (1 - 0.41 * depth) + (12 + 23 * depth) * turn - (x - 450) * 0.11 * turn,
        y: y + shift.y * (0.97 - 0.77 * depth) - (x - 450) * 0.12 * turn)
    }
    let path = CGMutablePath()
    path.move(to: fur(384, 255))
    path.addQuadCurve(to: fur(415, 341), control: fur(391, 304))
    path.addQuadCurve(to: fur(382, 326), control: fur(396, 337))
    path.addQuadCurve(to: fur(378, 337), control: fur(379, 324))
    path.addCurve(to: fur(411, 430), control1: fur(372, 378), control2: fur(412, 385))
    if shouldersOnly {
      // The tufts overlap the roots of the forelegs. The lower bib can be
      // occluded by either wrist, particularly when a paw crosses the chest.
      path.addQuadCurve(to: fur(489, 430), control: fur(450, 450))
    } else {
      path.addCurve(to: fur(447, 526), control1: fur(408, 468), control2: fur(400, 524))
      path.addCurve(to: fur(489, 430), control1: fur(494, 526), control2: fur(486, 471))
    }
    path.addCurve(to: fur(530, 337), control1: fur(488, 389), control2: fur(536, 378))
    path.addQuadCurve(to: fur(525, 326), control: fur(529, 322))
    path.addQuadCurve(to: fur(494, 341), control: fur(512, 337))
    path.addQuadCurve(to: fur(523, 255), control: fur(516, 308))
    path.closeSubpath()
    return path
  }

  // The neck follows the head, the ribs turn over a stationary pelvis.
  // In particular, never use a reaching elbow to size the rib cage.
  private static func ribCage(for motion: TypingBodyMotion) -> CGPath {
    let dx = motion.shift.x
    let dy = motion.shift.y
    let m = motion.mouseLeanWeight

    let spine = CGMutablePath()
    let chestX = 450 + dx
    let chestY = 323 + dy * 0.86
    let near = chestX - 112 + 51 * m
    let far = chestX + 105
    let p = CGPoint(x: chestX + 14 * m, y: chestY - 110)
    spine.move(to: p)
    spine.addCurve(
      to: CGPoint(x: near, y: chestY + 38),
      control1: CGPoint(x: chestX - 75 + 32 * m, y: chestY - 104),
      control2: CGPoint(x: near - 23 - 8 * m, y: chestY - 23))
    spine.addCurve(
      to: CGPoint(x: 389, y: 582),
      control1: CGPoint(x: near + 12 + 16 * m, y: chestY + 95), control2: CGPoint(x: 312 + 44 * m, y: 578 - 58 * m))
    spine.addLine(to: CGPoint(x: 534, y: 582))
    spine.addCurve(
      to: CGPoint(x: 570 - 24 * m, y: 442),
      control1: CGPoint(x: 540, y: 505), control2: CGPoint(x: 559 - 10 * m, y: 457))
    spine.addCurve(
      to: p, control1: CGPoint(x: far + 32 + 36 * m, y: 350 + 15 * m),
      control2: CGPoint(x: chestX + 111 + 10 * m, y: chestY - 98 + 20 * m))
    spine.closeSubpath()
    return spine
  }

  // A single closed seat carries the silhouette between the two knees.
  // It remains visible when the turned ribs uncover the base of the tail.
  private static let seat: CGPath = {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 326, y: 438))
    path.addCurve(to: CGPoint(x: 569, y: 438),
                  control1: CGPoint(x: 373, y: 442), control2: CGPoint(x: 514, y: 460))
    path.addCurve(to: CGPoint(x: 577, y: 581),
                  control1: CGPoint(x: 624, y: 444), control2: CGPoint(x: 652, y: 537))
    path.addLine(to: CGPoint(x: 318, y: 581))
    path.addCurve(to: CGPoint(x: 326, y: 438),
                  control1: CGPoint(x: 243, y: 537), control2: CGPoint(x: 271, y: 444))
    path.closeSubpath()
    return path
  }()

  static func drawKneeShadow(in c: CGContext) {
    c.saveGState()
    defer { c.restoreGState() }
    // Shadow blur is measured in device pixels, unlike the stroke width.
    let blur = abs(c.convertToDeviceSpace(CGSize(width: 14, height: 0)).width)
    c.setShadow(offset: .zero, blur: blur, color: Coat.ink(0x8C370A, 0.52))
    Coat.stroke(seat, c, 0xAE541B, width: 10, alpha: 0.46)
  }

  func chest() {
    let c = context
    let m = motion.mouseLeanWeight
    let chestX = 450 + motion.shift.x + 25 * m
    let chestY = 323 + motion.shift.y * 0.86
    Coat.wash(Self.seat, c, 0xEFA33B, 0xE49A36)
    c.saveGState()
    // Keep the near edge of each haunch visible in front of the ribs.
    c.addRect(CGRect(origin: .zero, size: TypingArtwork.size))
    c.addPath(Self.knees)
    c.clip(using: .evenOdd)
    Coat.wash(ribCage, c, 0xF1A93C, 0xE5972F)
    c.addPath(ribCage)
    c.clip()
    let belly = CGMutablePath()
    belly.move(to: CGPoint(x: chestX, y: chestY + 33))
    belly.addCurve(to: CGPoint(x: 378, y: 586),
                   control1: CGPoint(x: chestX - 69, y: chestY + 50),
                   control2: CGPoint(x: 356 - 8 * m, y: 517 + 16 * m))
    belly.addLine(to: CGPoint(x: 516, y: 586))
    belly.addCurve(to: CGPoint(x: chestX, y: chestY + 33),
                   control1: CGPoint(x: 544 - 32 * m, y: 470 + 43 * m),
                   control2: CGPoint(x: chestX + 82, y: chestY + 52))
    belly.closeSubpath()
    Coat.wash(belly, c, 0xF3DCC7, 0xEBD1B9)
    let bib = ruff(shouldersOnly: false)
    Coat.wash(bib, c, 0xFFECD9, 0xFAE5CF)
    c.addPath(bib)
    c.clip()
    c.concatenate(motion.face)
    c.setFillColor(Coat.ink(0xA45822, 0.12))
    c.fillEllipse(in: CGRect(x: 325, y: 122, width: 262, height: 205))
    c.restoreGState()
    Coat.stroke(Self.folds, c, 0xB96F26, width: 4, alpha: 0.42)
  }

  private static let knees = haunches(closed: true)
  private static let folds = haunches(closed: false)

  private static func haunches(closed: Bool) -> CGPath {
    let pair = CGMutablePath()
    for sign: CGFloat in [-1, 1] {
      func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: 447.5 + sign * x, y: y)
      }
      pair.move(to: point(121.5, 441))
      pair.addCurve(to: point(81.5, 566), control1: point(88.5, 437), control2: point(83.5, 522))
      if closed {
        pair.addLine(to: point(81, 582))
        pair.addLine(to: point(175, 582))
        pair.addLine(to: point(175, 441))
        pair.closeSubpath()
      }
    }
    return pair
  }
  func paws() {
    for leg in [left, right] {
      let k = leg.knuckle
      context.setFillColor(Coat.ink(0x552E10, (0.18 + 0.13 * leg.contact) * (1 - leg.lift)))
      context.fillEllipse(in: CGRect(x: k.x - 31, y: k.y + 5, width: 63, height: 16))
    }
    let first = left.knuckle.z < right.knuckle.z ? left : right
    let last = first.side < 0 ? right : left
    let collar = ruff(shouldersOnly: true)
    for leg in [first, last] {
      context.saveGState()
      // Roll the shoulder in front of the ruff when the paw crosses
      // the body. A fixed cutout would bite into the raised forearm.
      let inward = (leg.shoulder.x - leg.knuckle.x) * leg.side
      let width = min(1, max(0, (125 - inward) / 76))
      if width > 0 {
        let mid = collar.boundingBoxOfPath.midX
        var transform = CGAffineTransform(a: width, b: 0, c: 0, d: 1, tx: mid * (1 - width), ty: 0)
        context.addRect(CGRect(origin: .zero, size: TypingArtwork.size))
        context.addPath(width == 1 ? collar : collar.copy(using: &transform) ?? collar)
        context.clip(using: .evenOdd)
      }
      let extensionY = abs(leg.knuckle.y - 580) / 45
      let reach = min(1, max(extensionY, leg.lift, leg.contact, leg.side < 0 ? motion.mouseAmount : 0))
      leg.draw(in: context, tube: leg.side < 0 ? leftTube : rightTube, reach: reach)
      context.restoreGState()
    }
  }
}
