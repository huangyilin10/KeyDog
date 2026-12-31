import CoreGraphics
import Foundation

/// A step changes the target, not the existing velocity. This matters when a
/// drag reverses, a chord loses a finger, or another key arrives mid-flight.
struct DampedAxis: Equatable {
  private(set) var value = 0.0
  private(set) var speed = 0.0

  mutating func track(_ target: Double, hz: Double, damping: Double, dt: Double) {
    let w = 2 * Double.pi * hz
    let k = w * damping
    let f = sqrt(w * w - k * k)
    let displacement = value - target
    let attenuation = exp(-k * dt)
    let a = cos(f * dt) * attenuation
    let b = sin(f * dt) * attenuation / f
    value = target + a * displacement + b * (speed + k * displacement)
    speed = a * speed - b * (k * speed + w * w * displacement)
    if abs(value - target) + abs(speed) / w < 0.0001 {
      value = target
      speed = 0
    }
  }
}

struct TypingBodyMotion: Equatable {
  private static let leftRest = CGPoint(x: 382, y: 583)
  private static let rightRest = CGPoint(x: 510, y: 583)
  private var torso = DampedAxis(), crouchAxis = DampedAxis(), turn = DampedAxis()
  private var nod = DampedAxis(), bank = DampedAxis(), eyesX = DampedAxis(), eyesY = DampedAxis()
  private var leanToMouse = DampedAxis(), ear = DampedAxis(), touch = DampedAxis()
  private var pressure = DampedAxis(), wheelAxis = DampedAxis(), step = DampedAxis()
  private var offsetX = DampedAxis(), offsetY = DampedAxis()
  private var leftDirection = DampedAxis(), rightDirection = DampedAxis()
  private var leftSlide = DampedAxis(), rightSlide = DampedAxis()
  private var tailEnergy = 0.0, tailPhase = 0.0, impact = 0.0
  private var mixed = 0.0
  private var mouseRelease = 0.0
  private var handoff = 0.0
  private var sideOnMouse = false
  private var chordGuard = 0.0
  private var startsLeft = Self.leftRest, startsRight = Self.rightRest
  private(set) var leftPad = Self.leftRest
  private(set) var rightPad = Self.rightRest
  private(set) var eyeClosure = 0.0
  private(set) var tailAngle = 0.0
  private(set) var leftLift = 0.0, rightLift = 0.0
  private(set) var leftDown = 0.0, rightDown = 0.0

  var lean: Double { torso.value }
  var bend: Double { min(1, max(0, crouchAxis.value)) }
  var mouseAmount: Double { min(1, max(0, step.value)) }
  var mouseLeanWeight: Double { min(1, max(0, leanToMouse.value)) }
  var mousePressure: Double { min(1, max(0, pressure.value)) }
  var mouseOffset: CGPoint { CGPoint(x: offsetX.value, y: offsetY.value) }
  var scroll: Double { wheelAxis.value }
  var leftYaw: Double { leftDirection.value }
  var rightYaw: Double { rightDirection.value }
  var leftShoulder: Double { min(1, max(0, leftSlide.value)) }
  var rightShoulder: Double { min(1, max(0, rightSlide.value)) }
  var headLean: Double { turn.value }
  var headDip: Double { nod.value }
  var gaze: CGPoint { CGPoint(x: eyesX.value, y: eyesY.value) }
  var nestle: Double { touch.value }
  var earAngle: Double { ear.value }
  var shift: CGPoint {
    let m = mouseLeanWeight
    return CGPoint(x: -96 * m + 47 * lean, y: 140 * bend)
  }
  var face: CGAffineTransform {
    let h = shift
    let x = 453 + h.x + 14 * mouseLeanWeight + 12 * turn.value
    let y = 195 + h.y - 8 * mouseLeanWeight + 12 * nod.value + 8 * nestle + impact * 3.5
    return CGAffineTransform(translationX: x, y: y).rotated(by: bank.value)
      .translatedBy(x: -453, y: -195)
  }
  var amount: Double {
    let l = hypot(leftPad.x - 382, leftPad.y - 583)
    let r = hypot(rightPad.x - 510, rightPad.y - 583)
    return max(
      abs(lean), abs(crouchAxis.value), abs(headLean), abs(headDip), mouseAmount,
      mouseLeanWeight, eyeClosure, nestle, tailEnergy, impact, max(l, r) / 185,
      abs(bank.value), abs(earAngle), abs(offsetX.value) / 22, abs(offsetY.value) / 14,
      leftShoulder, rightShoulder)
  }
  // Runtime snaps to the neutral pose on the last tick. Let the remaining
  // chest displacement decay below half an illustration point first.
  var isStill: Bool { amount < 0.0035 }
  mutating func strike() { impact = 1 }

  // On a very short tap the paw must arrive before the key starts to rebound.
  // The trip back from the mouse takes longer than a normal keystroke.
  private static let mouseToKey = 0.158
  func minimumKeyHold(interruptsPaper: Bool, dragging: Bool) -> Double {
    if interruptsPaper { return 0.235 }
    if !dragging && (sideOnMouse || handoff > 0) { return Self.mouseToKey + 0.045 }
    return 0.055
  }

  private static func smooth(_ x: Double) -> Double {
    let x = max(0, min(1, x))
    return x * x * (3 - 2 * x)
  }
  private static func between(_ a: CGPoint, _ b: CGPoint, _ t: Double, arc: Double = 0) -> CGPoint {
    CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t - arc * sin(.pi * t))
  }

  mutating func advance(
    pose: TypingPlayback.Pose, by delta: Double, focus: CGPoint? = nil,
    mouse: Bool = false, petting: Bool = false, mousePress: Bool = false,
    mouseOffset: CGPoint = .zero, pointerGaze: CGPoint = .zero,
    blink: Double = 0, resting: Bool = false, wheel: Double = 0
  ) {
    let dt = min(0.1, max(0, delta))
    // Do not keep swapping hands during fast alternating taps. Key
    // highlights fade independently and do not imply a held chord.
    if pose.chordHeld || (pose.aPressure > 0.15 && pose.pPressure > 0.15) {
      chordGuard = 0.29
    } else {
      chordGuard = max(0, chordGuard - dt)
    }
    let usingMouse = mouse && !petting && chordGuard == 0
    let typing = focus != nil || max(pose.a, pose.p) > 0.22
    if usingMouse != sideOnMouse {
      sideOnMouse = usingMouse
      startsLeft = leftPad
      startsRight = rightPad
      handoff = 1
      mouseRelease = typing ? Self.mouseToKey : 0.30
    } else if !usingMouse && typing && handoff > 0 {
      mouseRelease = Self.mouseToKey
    }
    if mouse && typing { mixed = 1 } else { mixed = max(0, mixed - dt * 4) }
    // Maintain the tracking velocity independently of prop displacement.
    let keyX = Double(max(-1, min(1, ((focus?.x ?? 456) - 456) / 217)))
    let keyY = Double(max(0.68, min(1, ((focus?.y ?? 175) - 175) / 497)))
    let lookX = focus != nil ? keyX : usingMouse ? 0.82 * pointerGaze.x - 0.14 : 0
    let lookY = focus != nil ? keyY : usingMouse ? 0.29 + 0.58 * pointerGaze.y : resting ? 0.86 : 0
    let left = (pose.pTarget?.x ?? 456) - 456
    let right = (pose.aTarget?.x ?? 456) - 456
    let center = (left * pose.p + right * pose.a) / max(1, pose.a + pose.p)
    let keyLean = min(1, max(-1, center / 197))
    // The gaze can linger after a stroke. Drive the chest from actual paw
    // travel, so looking at a key never folds the body into a resting pose.
    // Use the farther paw for a chord, even when the two targets balance.
    func travel(_ target: CGPoint?, from home: CGPoint, reach: Double) -> Double {
      guard let target else { return 0 }
      return reach * min(1, hypot(target.x - home.x, target.y - home.y) / 225)
    }
    let travelAmount = max(
      travel(pose.pTarget, from: Self.leftRest, reach: pose.p),
      travel(pose.aTarget, from: Self.rightRest, reach: pose.a))
    let hunch: Double
    if resting { hunch = 0.82 }
    else if usingMouse {
      hunch = 0.23 + 0.04 * travelAmount
    } else {
      // Hands can stay poised while the torso rises back over the hips.
      hunch = 0.065 * pose.ready + 0.105 * max(pose.p, pose.a) + 0.08 * travelAmount
    }
    torso.track(keyLean * (usingMouse ? 0.33 : 1), hz: 2.1, damping: 0.81, dt: dt)
    // Let the paw come back under the dog before completing the last
    // few points of the rise. A real keypress takes priority immediately.
    let releaseRate = handoff > 0 ? 1.08 : 1.65
    let chestRate = typing ? 2.75 : (usingMouse ? 2.15 : releaseRate)
    crouchAxis.track(petting ? 0 : hunch, hz: chestRate, damping: 0.85, dt: dt)
    let m = usingMouse ? 1.0 - 0.41 * mixed : 0
    leanToMouse.track(m, hz: usingMouse ? 2.1 : typing ? 4.5 : 1.72, damping: 0.90, dt: dt)
    step.track(usingMouse ? 1 : 0, hz: typing ? 5 : 3.4, damping: 0.86, dt: dt)
    pressure.track(usingMouse && mousePress ? 1 : 0, hz: 9, damping: 0.80, dt: dt)
    wheelAxis.track(usingMouse ? wheel : 0, hz: 8.5, damping: 0.62, dt: dt)
    let active = usingMouse && mouseAmount > 0.75
    let x = active ? min(22, max(-22, mouseOffset.x)) : 0
    let y = active ? min(14, max(-14, mouseOffset.y)) : 0
    offsetX.track(x, hz: 7.4, damping: 0.94, dt: dt)
    offsetY.track(y, hz: 7.4, damping: 0.94, dt: dt)
    eyesX.track(lookX, hz: 7, damping: 0.90, dt: dt)
    eyesY.track(lookY, hz: 7, damping: 0.90, dt: dt)
    turn.track(lookX, hz: 2.6, damping: 0.74, dt: dt)
    nod.track(lookY + impact * 0.12, hz: 2.4, damping: 0.72, dt: dt)
    bank.track(0.058 * lookX + 0.035 * m + (petting ? 0.12 : 0), hz: 2.2, damping: 0.67, dt: dt)
    ear.track(0.078 * impact + (petting ? 0.17 : 0) - 0.03 * m, hz: 5, damping: 0.41, dt: dt)
    touch.track(petting ? 1 : 0, hz: 3, damping: 0.86, dt: dt)

    // The paw on the mouse stays registered to the shell. During mixed
    // input the free paw is responsible for a single key on either side.
    let freeLeft = CGPoint(x: 382 - 28 * pose.ready, y: 583 - 39 * pose.ready)
    let freeRight = CGPoint(x: 510 + 30 * pose.ready, y: 583 - 39 * pose.ready)
    var l = Self.keyTarget(freeLeft, pose.pTarget, pose.p, pose.pPressure, pose.pLift)
    var r = Self.keyTarget(freeRight, pose.aTarget, pose.a, pose.aPressure, pose.aLift)
    var lp = pose.pPressure
    var rp = pose.aPressure
    var rLift = max(pose.aLift, (1 - pose.a) * pose.ready)
    if usingMouse {
      l = CGPoint(x: 115 + offsetX.value, y: 638 + offsetY.value + 5 * mousePressure - 3 * scroll)
      // Keep the supporting paw under the shoulder as the chest follows the reach.
      let support = CGPoint(x: Self.rightRest.x - 52 * mouseLeanWeight, y: Self.rightRest.y)
      let other =
        pose.p > 0
        && (pose.a == 0 || pose.pPressure > pose.aPressure
          || (pose.pPressure == pose.aPressure && pose.pKey?.center == focus))
      r =
        other
        ? Self.keyTarget(support, pose.pTarget, pose.p, pose.pPressure, pose.pLift)
        : Self.keyTarget(support, pose.aTarget, pose.a, pose.aPressure, pose.aLift)
      lp = mousePressure
      rp = other ? pose.pPressure : pose.aPressure
      rLift = other ? pose.pLift : pose.aLift
    }
    var t = 1.0
    if handoff > 0 {
      let duration = usingMouse ? 0.245 : mouseRelease
      handoff = max(0, handoff - dt / duration)
      t = Self.smooth(1 - handoff)
      l = Self.between(startsLeft, l, t, arc: 48)
      let rightT = typing ? Self.smooth((1 - handoff) * duration / 0.097) : t
      r = Self.between(startsRight, r, rightT, arc: typing ? 24 : 13)
    }
    let gap = max(0, 73 - (r.x - l.x))
    let share = usingMouse ? 0 : (1 + pose.a - pose.p) * 0.5
    l.x -= gap * share
    r.x += gap * (1 - share)
    let blend = 1 - exp(-dt / (typing ? 0.009 : 0.021))
    // The travel arc already eases. Do not lag behind the lit key once
    // the toes land, especially on a long jump at high typing speed.
    // Apply one coefficient to the pair so the gap constraint survives interpolation.
    let approach = usingMouse ? blend : max(blend, max(lp, rp) * t)
    leftPad = usingMouse && handoff == 0 ? l : Self.between(leftPad, l, approach)
    rightPad = Self.between(rightPad, r, approach)
    leftLift = max(sin(.pi * t), usingMouse ? 0 : max(pose.pLift, (1 - pose.p) * pose.ready))
    rightLift = max(0.5 * sin(.pi * t), rLift)
    leftDown = lp * t
    rightDown = rp * t
    // A distant cap draws its shoulder forward independently. Follow the
    // reach more slowly than the wrist, especially on adjacent fast taps.
    let reach = max(pose.a, pose.p)
    let lSlide = usingMouse ? 0 : Foreleg.keyboardSlide(self, left: true) * pose.p
    let rSlide = Foreleg.keyboardSlide(self, left: false) * (usingMouse ? reach : pose.a)
    leftSlide.track(lSlide, hz: 4, damping: 0.9, dt: dt)
    rightSlide.track(rSlide, hz: 4, damping: 0.9, dt: dt)
    leftDirection.track(usingMouse ? 0.33 : (380 - leftPad.x) / 450, hz: 5.5, damping: 0.84, dt: dt)
    rightDirection.track((510 - rightPad.x) / 450, hz: 5.5, damping: 0.84, dt: dt)
    eyeClosure =
      petting || resting ? min(1, eyeClosure + dt / 0.11) : max(blink, eyeClosure - dt / 0.13)
    impact *= exp(-dt / 0.064)
    tailEnergy += ((petting ? 1.0 : 0) - tailEnergy) * (1 - exp(-dt / (petting ? 0.10 : 0.24)))
    tailPhase = (tailPhase + 2 * .pi * 3.4 * dt).truncatingRemainder(dividingBy: 2 * .pi)
    tailAngle = tailEnergy * 0.125 * sin(tailPhase)
  }
  private static func keyTarget(
    _ rest: CGPoint, _ key: CGPoint?, _ reach: Double,
    _ down: Double, _ lift: Double
  ) -> CGPoint {
    guard let key else { return rest }
    let x = min(762, max(208, key.x))
    let y = min(687, key.y - 11)
    let arc = min(43, 16 + 0.095 * hypot(x - rest.x, y - rest.y))
    return CGPoint(
      x: rest.x + (x - rest.x) * reach,
      y: rest.y + (y - rest.y) * reach - lift * arc - 28 * reach * (1 - down))
  }
}

/// Relative motion drives the mouse; the cursor's absolute position drives gaze.
/// Hold the last device position for the whole gesture, including a stationary drag.
struct DeskPointer {
  private(set) var offset = CGPoint.zero
  private(set) var buttons: UInt = 0
  private static let linger = 1.4
  private var activeUntil = 0.0
  private var pendingTapUntil = 0.0
  private var pressUntil = 0.0
  private var pendingWheel = 0.0
  private var pendingWheelUntil = 0.0
  private var wheel = 0.0
  private var wheelUntil = 0.0
  private var typingUntil = 0.0

  func active(at now: Double) -> Bool { buttons != 0 || now < activeUntil }

  mutating func beginTyping(at now: Double) {
    guard buttons == 0 else { return }
    self = DeskPointer()
    typingUntil = now + 0.18
  }

  mutating func move(by delta: CGPoint, at now: Double) {
    if buttons == 0 && now < typingUntil && hypot(delta.x, delta.y) < 4 { return }
    typingUntil = 0
    if !active(at: now) { offset = .zero }
    // The mouse reaches the edge of its little pad after 40 x 30 points.
    // Accumulate the clipped position so a reversal moves it immediately.
    offset.x = min(22, max(-22, offset.x + delta.x * 22 / 40))
    offset.y = min(14, max(-14, offset.y + delta.y * 14 / 30))
    activeUntil = now + Self.linger
  }

  mutating func press(_ mask: UInt, at now: Double) {
    if !active(at: now) { offset = .zero }
    buttons |= mask
    pendingTapUntil = now + 0.6
    activeUntil = now + Self.linger
  }

  mutating func release(_ mask: UInt, at now: Double) {
    guard buttons & mask != 0 else { return }
    buttons &= ~mask
    if buttons == 0 { activeUntil = now + Self.linger }
  }

  mutating func scroll(_ impulse: Double, at now: Double) {
    if !active(at: now) { offset = .zero }
    pendingWheel = min(1, max(-1, impulse))
    pendingWheelUntil = now + 0.6
    activeUntil = now + Self.linger
  }

  mutating func sample(at now: Double, touching: Bool) -> (press: Bool, wheel: Double) {
    guard active(at: now) else {
      if activeUntil != 0 { self = DeskPointer() }
      return (false, 0)
    }
    // A short click or tick can end while the dog is still reaching.
    // Deliver it once on contact. A drag keeps pressure until button-up.
    if touching && now < pendingTapUntil {
      pressUntil = now + 0.10
      pendingTapUntil = 0
    }
    if touching && now < pendingWheelUntil {
      wheel = pendingWheel
      wheelUntil = now + 0.145
      pendingWheelUntil = 0
    }
    let decay = min(1, max(0, (wheelUntil - now) / 0.12))
    return (touching && (buttons != 0 || now < pressUntil), touching ? wheel * decay : 0)
  }

  static let demoDuration = 2.65
  static func demo(at t: Double) -> (offset: CGPoint, press: Bool, wheel: Double) {
    func glide(from start: Double, to end: Double) -> Double {
      let f = min(1, max(0, (t - start) / (end - start)))
      return f * f * (3 - 2 * f)
    }
    let out = glide(from: 0.40, to: 0.87)
    let back = glide(from: 1.08, to: 1.72)
    let home = glide(from: 2.11, to: 2.54)
    let at = CGPoint(
      x: -21 * out + 42 * back - 21 * home,
      y: 12 * out - 24 * back + 12 * home)
    return (at, (0.90..<1.76).contains(t), max(0, 1 - abs(t - 1.99) / 0.11))
  }
}
