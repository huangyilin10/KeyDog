import CoreGraphics
import Foundation
import simd

typealias Point3 = SIMD3<Double>

enum Coat {
  static func ink(_ value: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
      srgbRed: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255,
      blue: CGFloat(value & 255) / 255, alpha: alpha)
  }
  static func wash(
    _ path: CGPath, _ c: CGContext, _ light: UInt32, _ shadow: UInt32,
    edge: UInt32? = nil, width: CGFloat = 3.6
  ) {
    let b = path.boundingBoxOfPath
    c.saveGState()
    defer { c.restoreGState() }
    if let edge {
      c.setLineJoin(.round)
      c.setLineWidth(2 * width)
      c.setStrokeColor(ink(edge))
      c.addPath(path)
      c.strokePath()
    }
    c.addPath(path)
    c.clip()
    let gradient = CGGradient(
      colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
      colors: [ink(light), ink(shadow)] as CFArray, locations: nil)!
    c.drawLinearGradient(
      gradient, start: CGPoint(x: b.midX - b.width * 0.3, y: b.minY),
      end: CGPoint(x: b.midX + b.width * 0.32, y: b.maxY),
      options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
  }

  static func fill(_ path: CGPath, _ c: CGContext, _ value: UInt32, _ alpha: CGFloat = 1) {
    c.setFillColor(ink(value, alpha))
    c.addPath(path)
    c.fillPath()
  }
  static func stroke(
    _ path: CGPath, _ c: CGContext, _ value: UInt32, width: CGFloat, alpha: CGFloat = 1
  ) {
    c.setLineWidth(width)
    c.setLineCap(.round)
    c.setLineJoin(.round)
    c.setStrokeColor(ink(value, alpha))
    c.addPath(path)
    c.strokePath()
  }
}

/// The face is drawn on an ellipsoid. Ears sit behind the skull, the nose
/// stands proud of the cheeks and the pupils can lead the skull's rotation.
/// Coordinates refer to the approved 840 pt illustration, not a texture.
struct ShibaHead {
  let motion: TypingBodyMotion
  private var rotation: simd_quatd {
    let yaw = simd_quatd(angle: 0.385 * motion.headLean, axis: Point3(0, 1, 0))
    let pitch = simd_quatd(angle: -0.242 * motion.headDip, axis: Point3(1, 0, 0))
    return yaw * pitch
  }
  private let center = CGPoint(x: 453, y: 195)
  private var head: CGPath {
    let rot = rotation
    // Project the covariance of the skull into the camera plane. This
    // silhouette stays continuous even when the far cheek turns away.
    let ex = rot.act(Point3(136, 0, 0))
    let ey = rot.act(Point3(0, 116, 0))
    let ez = rot.act(Point3(0, 0, 106))
    let rx = sqrt(ex.x * ex.x + ey.x * ey.x + ez.x * ez.x)
    let shear = (ex.x * ex.y + ey.x * ey.y + ez.x * ez.y) / rx
    let ry = sqrt(ex.y * ex.y + ey.y * ey.y + ez.y * ez.y - shear * shear)
    var transform = CGAffineTransform(a: rx, b: shear, c: 0, d: ry, tx: 453, ty: 195)
    return CGPath(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2), transform: &transform)
  }

  // Put the rim behind the body and ears so the visible contour follows
  // the projected silhouette through every head tilt.
  func rim(context c: CGContext) {
    c.saveGState()
    c.concatenate(motion.face)
    Coat.stroke(head, c, 0xFFFBF3, width: 7)
    c.restoreGState()
  }

  func draw(context c: CGContext) {
    let rot = rotation
    let head = self.head
    func project(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
      let v = rot.act(Point3(x, y, z))
      return CGPoint(x: center.x + v.x, y: center.y + v.y)
    }
    func surface(_ x: Double, _ y: Double, _ lift: Double = 0) -> CGPoint {
      let z = 106 * sqrt(max(0, 1 - x * x / 18496 - y * y / 13456))
      return project(x, y, z + lift)
    }
    c.saveGState()
    defer { c.restoreGState() }
    c.concatenate(motion.face)
    for side in [-1.0, 1.0] {
      // The top of each ear has its own pivot and a small follow-through.
      let tilt = motion.earAngle * (1 + side * 0.18)
      func ear(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
        let dx = x - 87
        let dy = y + 86
        return project(
          side * (87 + dx * cos(tilt) - dy * sin(tilt)), -86 + dy * cos(tilt) + dx * sin(tilt), z)
      }
      let outer = CGMutablePath()
      outer.move(to: ear(38, -101, -12))
      outer.addCurve(
        to: ear(105, -167, -30), control1: ear(55, -128, -18), control2: ear(88, -176, -27))
      outer.addCurve(
        to: ear(119, -30, -12), control1: ear(131, -153, -21), control2: ear(133, -77, -17))
      outer.closeSubpath()
      Coat.wash(outer, c, 0xF4AE45, 0xE39332, edge: 0xFFFBF3)
      let inset = CGMutablePath()
      inset.move(to: ear(60, -101, 0))
      inset.addCurve(
        to: ear(101, -137, -16), control1: ear(72, -120, -5), control2: ear(90, -147, -13))
      inset.addQuadCurve(to: ear(111, -63, 1), control: ear(114, -121, -5))
      inset.addQuadCurve(to: ear(84, -91, 2), control: ear(95, -87, 3))
      inset.addLine(to: ear(76, -74, 3))
      inset.closeSubpath()
      Coat.wash(inset, c, 0xFFEDD8, 0xFFDCBD)
    }

    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -4), blur: 4, color: Coat.ink(0x9C5327, 0.14))
    Coat.fill(head, c, 0xEFA33C)
    c.restoreGState()
    Coat.wash(head, c, 0xF4AD42, 0xE89A38)
    c.addPath(head)
    c.clip()
    let cream = CGMutablePath()
    cream.move(to: CGPoint(x: 300, y: 235))
    cream.addCurve(to: surface(-69, -4), control1: surface(-130, -22), control2: surface(-86, -24))
    cream.addQuadCurve(to: surface(-28, 10), control: surface(-47, 26))
    cream.addQuadCurve(to: surface(28, 10), control: surface(0, -2, 19))
    cream.addQuadCurve(to: surface(69, -4), control: surface(47, 26))
    cream.addCurve(
      to: CGPoint(x: 606, y: 235), control1: surface(86, -24), control2: surface(130, -22))
    cream.addLine(to: CGPoint(x: 606, y: 330))
    cream.addLine(to: CGPoint(x: 300, y: 330))
    cream.closeSubpath()
    Coat.wash(cream, c, 0xFFF0DC, 0xF9E3CD)
    for side in [-1.0, 1.0] {
      let brow = surface(51 * side, -50, 0)
      let eye = surface(52 * side, -17, 1)
      let u = surface(52 * side + 1, -17, 1)
      let v = surface(52 * side, -16, 1)
      let basis = CGAffineTransform(
        a: u.x - eye.x, b: u.y - eye.y, c: v.x - eye.x, d: v.y - eye.y, tx: 0, ty: 0)
      c.saveGState()
      c.translateBy(x: brow.x, y: brow.y)
      c.concatenate(basis)
      c.rotate(by: -0.48 * side)
      c.setFillColor(Coat.ink(0xFFEDD8))
      c.fillEllipse(in: CGRect(x: -16, y: -10.5, width: 32, height: 21))
      c.restoreGState()
      c.saveGState()
      c.translateBy(x: eye.x, y: eye.y)
      c.concatenate(basis)
      c.scaleBy(x: side, y: 1)
      let closed = motion.eyeClosure
      let lid = CGMutablePath()
      lid.move(to: CGPoint(x: -21, y: 12 - 11 * closed))
      lid.addCurve(
        to: CGPoint(x: 21, y: -9 + 10 * closed), control1: CGPoint(x: -17, y: -20 + 7 * closed),
        control2: CGPoint(x: 7, y: -17 + 4 * closed))
      let aperture = lid.mutableCopy()!
      aperture.addCurve(
        to: CGPoint(x: -21, y: 12 - 11 * closed), control1: CGPoint(x: 18, y: 11 - 24 * closed),
        control2: CGPoint(x: 6, y: 20 - 33 * closed))
      aperture.closeSubpath()
      if closed < 0.96 {
        c.saveGState()
        c.addPath(aperture)
        c.clip()
        c.setFillColor(Coat.ink(0xFFF7EC))
        c.fill(CGRect(x: -28, y: -28, width: 56, height: 56))
        let dx = -2.0 + 4.4 * motion.gaze.x * side
        let dy = -0.3 + 3.9 * motion.gaze.y
        c.setFillColor(Coat.ink(0x39261B))
        c.fillEllipse(in: CGRect(x: dx - 18, y: dy - 19, width: 36, height: 39))
        c.setFillColor(Coat.ink(0x251914))
        c.fillEllipse(in: CGRect(x: dx - 13, y: dy - 16, width: 26, height: 30))
        c.setFillColor(Coat.ink(0xFFFDF5))
        c.fillEllipse(in: CGRect(x: dx - 4 - 5 * side, y: dy - 11, width: 8.4, height: 8.4))
        c.restoreGState()
      }
      Coat.stroke(lid, c, 0x302019, width: 4.6)
      c.restoreGState()
    }
    let lip = CGMutablePath()
    lip.move(to: surface(0, 38, 23))
    lip.addLine(to: surface(0, 47, 18))
    for side in [-1.0, 1.0] {
      lip.move(to: surface(0, 47, 18))
      lip.addCurve(
        to: surface(side * 48, 43, 9), control1: surface(side * 15, 60, 13),
        control2: surface(side * 37, 61, 10))
    }
    Coat.stroke(lip, c, 0x422722, width: 3.9)
    let nose = CGMutablePath()
    nose.move(to: surface(0, 41, 24))
    nose.addCurve(
      to: surface(-21, 20, 29), control1: surface(-8, 41, 24), control2: surface(-22, 32, 27))
    nose.addCurve(
      to: surface(21, 20, 29), control1: surface(-24, 7, 26), control2: surface(24, 7, 26))
    nose.addCurve(
      to: surface(0, 41, 24), control1: surface(22, 32, 27), control2: surface(8, 41, 24))
    Coat.wash(nose, c, 0x41332D, 0x281D1A)
  }
}
