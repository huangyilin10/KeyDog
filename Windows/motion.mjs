// Positions and timing use the same 840 × 752 art coordinates and monotonic
// seconds as the Mac rig. The keyboard faces the dog, hence P on our left.
import { keyboardSlide } from './body.mjs'

const { abs, cos, exp, hypot, max, min, PI, sin, sqrt } = Math
const P = (x = 0, y = 0) => ({ x, y })
const leftHome = P(382, 583), rightHome = P(510, 583)
const clamp = (x, low = 0, high = 1) => max(low, min(high, x))
const smooth = x => { const t = clamp(x); return t * t * (3 - 2 * t) }
const mix = (a, b, t) => a + (b - a) * t
const between = (a, b, t, arc = 0) => P(mix(a.x, b.x, t), mix(a.y, b.y, t) - arc * sin(PI * t))
const distance = (a, b) => hypot(a.x - b.x, a.y - b.y)

const caps = new Map()
function row(top, bottom, leftCount, keys) {
  keys.forEach(([vk, x0, x1], index) => {
    const center = P((x0 + x1) / 2, (top + bottom) / 2)
    const skew = (center.x - 488) * 0.012
    const l = x0 + 1.5, r = x1 - 1.5
    const corners = [P(l - skew, top + 1), P(r - skew, top + 1),
      P(r + skew, bottom - 1), P(l + skew, bottom - 1)]
    caps.set(vk, { center, corners, left: index < leftCount })
  })
}
// Only the physical positions that exist in the illustration. No text,
// keyboard layout, window title, or application identity is needed.
row(591, 608, 3, [[39,236,270],[40,275,308],[37,314,347],[32,392,627]])
row(613, 633, 6, [[38,194,228],[191,301,336],[190,340,375],[188,380,414],
  [77,419,453],[78,459,492],[66,498,532],[86,537,571],[67,576,611],[88,615,650],[90,654,689]])
row(636, 658, 7, [[13,190,274],[222,279,314],[186,319,354],[76,358,394],
  [75,398,433],[74,438,473],[72,478,513],[71,518,552],[70,557,592],
  [68,597,632],[83,637,672],[65,676,712]])
row(661, 685, 8, [[220,184,242],[221,245,282],[219,286,322],[80,326,362],
  [79,367,402],[73,407,442],[85,448,483],[89,488,523],[84,528,564],
  [82,568,604],[69,609,645],[87,649,685],[81,689,726],[9,729,787]])
row(688, 715, 8, [[8,180,259],[187,262,300],[189,303,340],[48,345,381],
  [57,386,422],[56,427,462],[55,468,503],[54,509,544],[53,549,586],
  [52,590,627],[51,631,668],[50,671,709],[49,712,750],[192,753,790]])
export const supportedKeys = Object.freeze([...caps.keys()])

const rest = { reach: 0, pressure: 0, target: null, lift: 0 }
function interpolate({ from, to, start, duration, arc = 0 }, now) {
  const t = max(0, (now - start) / duration)
  if (t >= 1) return to
  const s = smooth(t), reach = mix(from.reach, to.reach, s)
  // Interpolate the wrist, not the target. This avoids a sideways jump
  // when a second cap interrupts the return from the previous one.
  const target = from.target && to.target && reach > 0
    ? between(from.target, to.target, s * to.reach / reach)
    : from.target ?? to.target
  let pressure = from.pressure * (1 - s), lift = from.lift * (1 - s)
  if (to.pressure > 0) {
    const edge = clamp((duration - 1 / 60) / 0.022, 0.04)
    pressure = from.pressure * (1 - smooth(t / (0.30 * edge))) + smooth(1 - (1 - t) / (0.38 * edge))
    lift = min(1, lift + (1 - from.lift) * arc * sin(PI * sqrt(s)))
  }
  return { reach, pressure, target, lift }
}

class Paw {
  held = new Set()
  path = []
  contact = rest
  landAt = -Infinity
  lastStrike = -Infinity
  resumeAt = Infinity

  sample(now) {
    for (let i = this.path.length - 1; i >= 0; i--) {
      if (this.path[i].start <= now) return interpolate(this.path[i], now)
    }
    return this.path[0]?.from ?? rest
  }
  position(now) {
    if (this.resumeAt <= now && this.held.size) {
      const at = this.resumeAt
      this.resumeAt = Infinity
      this.reach([...this.held].at(-1), at)
    }
    const result = this.sample(now)
    if (result === rest && !this.held.size) {
      this.path.length = 0
      this.contact = rest
    }
    return result
  }
  press(cap, now, minimum) {
    this.position(now)
    this.resumeAt = Infinity
    this.held.add(cap)
    this.reach(cap, now)
    this.visibleUntil = max(this.visibleUntil, now + minimum)
  }
  release(cap, now) {
    this.position(now)
    const wasCurrent = [...this.held].at(-1) === cap
    this.held.delete(cap)
    if (!wasCurrent) return now
    if (this.resumeAt !== Infinity) {
      if (!this.held.size) this.resumeAt = Infinity
      return now
    }
    const start = max(now, this.visibleUntil)
    const rebound = { ...rest, reach: 0.94, target: this.contact.target }
    const from = this.sample(start)
    this.path = this.path.filter(step => step.start < start)
    this.path.push({ from, to: rebound, start, duration: 0.078 },
      { from: rebound, to: rest, start: max(this.hoverUntil, start + 0.078), duration: 0.205 })
    if (this.held.size) this.resumeAt = max(now + 0.10, start + 0.025)
    return start
  }
  reach(cap, now) {
    const cadence = now - this.lastStrike
    this.lastStrike = now
    let from = this.sample(now), start = now
    const previous = this.path.findLast(step => step.to.pressure === 1)
    this.path.length = 0
    // Preserve at most one frame of an interrupted landing. A burst
    // should not queue a long playback after the user stops typing.
    const frame = 1 / 60
    if (now < this.landAt + frame) {
      const end = min(this.landAt, now + frame)
      if (end > now) this.path.push(previous && this.landAt <= end + 1e-5
        ? previous : { from, to: this.contact, start: now, duration: end - now })
      from = this.contact
      start = end + frame
    }
    const home = cap.left ? leftHome : rightHome
    const span = distance(cap.center, between(home, from.target ?? home, from.reach))
    const duration = min(0.085, 0.050 + span * 0.00016, max(frame, cadence - frame))
    this.contact = { reach: 1, pressure: 1, target: cap.center, lift: 0 }
    this.path.push({ from, to: this.contact, start, duration, arc: min(1, 0.36 + span / 225) })
    this.landAt = start + duration
    this.visibleUntil = this.landAt + 0.060
    this.hoverUntil = now + 0.45
  }
}

class Keyboard {
  left = new Paw()
  right = new Paw()
  held = new Set()
  lights = new Map()
  readyStart = -Infinity
  readyValue = 0
  readyUntil = -Infinity
  focusUntil = -Infinity
  ready(now) {
    if (!this.held.size && now >= this.readyUntil) return 1 - smooth((now - this.readyUntil) / 0.30)
    return mix(this.readyValue, 1, smooth((now - this.readyStart) / 0.14))
  }
  change(cap, down, now, minimum) {
    const paw = cap.left ? this.left : this.right
    if (down) {
      if (!this.held.size && now >= this.readyUntil) {
        this.readyValue = this.ready(now)
        this.readyStart = now
      }
      this.held.add(cap)
      this.readyUntil = now + 1.20
      this.lights.set(cap, Infinity)
      paw.press(cap, now, minimum)
    } else {
      this.held.delete(cap)
      this.readyUntil = max(this.readyUntil, now + 0.35)
      this.lights.set(cap, paw.release(cap, now) + 0.14)
    }
    this.focus = ([...this.held].at(-1) ?? cap).center
    this.focusUntil = now + 0.32
  }
  pose(now) {
    const left = this.left.position(now), right = this.right.position(now)
    const lights = []
    for (const [cap, end] of this.lights) {
      if (end <= now) this.lights.delete(cap)
      else lights.push({ corners: cap.corners, intensity: min(1, (end - now) / 0.09) })
    }
    if (!this.held.size && now >= this.focusUntil) this.focus = null
    return { left, right, ready: this.ready(now), focus: this.focus, lights,
      chord: this.left.held.size > 0 && this.right.held.size > 0 }
  }
}

class DeskPointer {
  offset = P()
  down = false
  activeUntil = -Infinity
  typingUntil = -Infinity
  pendingTap = -Infinity
  pressUntil = -Infinity
  pendingWheel = -Infinity
  wheelUntil = -Infinity
  impulse = 0
  active(now) { return this.down || now < this.activeUntil }
  move(dx, dy, down, now) {
    const changed = down !== this.down
    if (!changed && ((!dx && !dy) || (!down && now < this.typingUntil && hypot(dx, dy) < 4))) return false
    if (!this.active(now)) this.offset = P()
    if (changed && down) this.pendingTap = now + 0.6
    this.down = down
    this.typingUntil = -Infinity
    this.activeUntil = now + 1.4
    this.offset.x = clamp(this.offset.x + dx * 22 / 40, -22, 22)
    this.offset.y = clamp(this.offset.y + dy * 14 / 30, -14, 14)
    return true
  }
  scroll(impulse, now) {
    if (!this.active(now)) this.offset = P()
    this.pendingImpulse = clamp(impulse, -1, 1)
    this.pendingWheel = now + 0.6
    this.activeUntil = now + 1.4
  }
  sample(now, touching) {
    // A click may already have ended when the paw reaches the mouse.
    if (touching && now < this.pendingTap) {
      this.pressUntil = now + 0.10
      this.pendingTap = -Infinity
    }
    if (touching && now < this.pendingWheel) {
      this.impulse = this.pendingImpulse
      this.wheelUntil = now + 0.145
      this.pendingWheel = -Infinity
    }
    return { press: touching && (this.down || now < this.pressUntil),
      wheel: touching ? this.impulse * clamp((this.wheelUntil - now) / 0.12) : 0 }
  }
}

class Axis {
  value = 0
  speed = 0
  // Analytical underdamped spring. Changing targets mid-flight preserves
  // velocity, even if a window move delays one or two display ticks.
  track(target, hz, damping, dt) {
    const w = 2 * PI * hz, k = w * damping, f = sqrt(w * w - k * k)
    const displacement = this.value - target, attenuation = exp(-k * dt)
    const a = cos(f * dt) * attenuation, b = sin(f * dt) * attenuation / f
    this.value = target + a * displacement + b * (this.speed + k * displacement)
    this.speed = a * this.speed - b * (k * this.speed + w * w * displacement)
    if (abs(this.value - target) + abs(this.speed) / w < 0.0001) {
      this.value = target
      this.speed = 0
    }
    return this.value
  }
}

function keyTarget(home, { target, reach, pressure, lift }) {
  if (!target) return { ...home }
  const key = P(clamp(target.x, 208, 762), min(687, target.y - 11))
  return P(mix(home.x, key.x, reach),
    mix(home.y, key.y, reach) - lift * min(43, 16 + 0.095 * distance(home, key)) - 28 * reach * (1 - pressure))
}
const travel = (paw, home) => paw.target ? paw.reach * min(1, distance(paw.target, home) / 225) : 0
const mouseToKey = 0.158

class Rig {
  axes = new Map()
  leftPad = leftHome
  rightPad = rightHome
  leftLift = 0
  mouseAmount = 0
  tailEnergy = 0
  tailPhase = 0
  eyeClosure = 0
  impact = 0
  mixed = 0
  handoff = 0
  onMouse = false
  chordGuard = 0
  minimumHold(paper, dragging) {
    if (paper) return 0.235
    return !dragging && (this.onMouse || this.handoff > 0) ? mouseToKey + 0.045 : 0.055
  }
  advance(dt, pose, pointer, gaze, now, petting, blink, resting) {
    const { left, right, ready, focus } = pose
    const mouse = !petting && pointer.active(now)
    const sample = pointer.sample(now, mouse && this.mouseAmount >= 0.87 && this.leftLift < 0.075)
    this.chordGuard = pose.chord || min(left.pressure, right.pressure) > 0.15 ? 0.29 : max(0, this.chordGuard - dt)
    const usingMouse = mouse && this.chordGuard === 0
    const reach = max(left.reach, right.reach)
    const typing = !!focus || reach > 0.22
    if (usingMouse !== this.onMouse) {
      this.onMouse = usingMouse
      this.startLeft = this.leftPad
      this.startRight = this.rightPad
      this.handoff = 1
      this.mouseRelease = typing ? mouseToKey : 0.30
    } else if (!usingMouse && typing && this.handoff > 0) this.mouseRelease = mouseToKey
    this.mixed = mouse && typing ? 1 : max(0, this.mixed - dt * 4)

    const track = (name, target, hz, damping) => {
      if (!this.axes.has(name)) this.axes.set(name, new Axis())
      return this.axes.get(name).track(target, hz, damping, dt)
    }
    const lookX = focus ? clamp((focus.x - 456) / 217, -1) : usingMouse ? 0.82 * gaze.x - 0.14 : 0
    const lookY = focus ? clamp((focus.y - 175) / 497, 0.68) : usingMouse ? 0.29 + 0.58 * gaze.y : resting ? 0.86 : 0
    const center = (((left.target?.x ?? 456) - 456) * left.reach + ((right.target?.x ?? 456) - 456) * right.reach)
      / max(1, left.reach + right.reach)
    const lean = track('lean', clamp(center / 197, -1) * (usingMouse ? 0.33 : 1), 2.1, 0.81)
    const span = max(travel(left, leftHome), travel(right, rightHome))
    const hunch = resting ? 0.82 : usingMouse ? 0.23 + 0.04 * span : 0.065 * ready + 0.105 * reach + 0.08 * span
    const chestRate = typing ? 2.75 : usingMouse ? 2.15 : this.handoff > 0 ? 1.08 : 1.65
    const bend = clamp(track('bend', petting ? 0 : hunch, chestRate, 0.85))
    const m = usingMouse ? 1 - 0.41 * this.mixed : 0
    const mouseLeanWeight = clamp(track('leanMouse', m, usingMouse ? 2.1 : typing ? 4.5 : 1.72, 0.90))
    const mouseAmount = this.mouseAmount = clamp(track('mouse', +usingMouse, typing ? 5 : 3.4, 0.86))
    const mousePressure = clamp(track('pressure', +(usingMouse && sample.press), 9, 0.80))
    const scroll = track('scroll', usingMouse ? sample.wheel : 0, 8.5, 0.62)
    const active = usingMouse && mouseAmount > 0.75
    const mouseOffset = P(track('offsetX', active ? pointer.offset.x : 0, 7.4, 0.94),
      track('offsetY', active ? pointer.offset.y : 0, 7.4, 0.94))
    const eyes = P(track('eyesX', lookX, 7, 0.90), track('eyesY', lookY, 7, 0.90))
    const headLean = track('headLean', lookX, 2.6, 0.74)
    const headDip = track('headDip', lookY + this.impact * 0.12, 2.4, 0.72)
    const bank = track('bank', 0.058 * lookX + 0.035 * m + (petting ? 0.12 : 0), 2.2, 0.67)
    const earAngle = track('ear', 0.078 * this.impact + (petting ? 0.17 : 0) - 0.03 * m, 5, 0.41)
    const nestle = track('nestle', +petting, 3, 0.86)

    let l = keyTarget(P(382 - 28 * ready, 583 - 39 * ready), left)
    let r = keyTarget(P(510 + 30 * ready, 583 - 39 * ready), right)
    let lp = left.pressure, rp = right.pressure
    let rLift = max(right.lift, (1 - right.reach) * ready)
    if (usingMouse) {
      l = P(115 + mouseOffset.x, 638 + mouseOffset.y + 5 * mousePressure - 3 * scroll)
      const other = left.reach > 0 && (!right.reach || lp > rp || (lp === rp && left.target === focus))
      const free = other ? left : right
      r = keyTarget(P(510 - 52 * mouseLeanWeight, 583), free)
      lp = mousePressure
      rp = free.pressure
      rLift = free.lift
    }
    let t = 1
    if (this.handoff > 0) {
      const duration = usingMouse ? 0.245 : this.mouseRelease
      this.handoff = max(0, this.handoff - dt / duration)
      t = smooth(1 - this.handoff)
      l = between(this.startLeft, l, t, 48)
      const rightT = typing ? smooth((1 - this.handoff) * duration / 0.097) : t
      r = between(this.startRight, r, rightT, typing ? 24 : 13)
    }
    const gap = max(0, 73 - (r.x - l.x))
    const share = usingMouse ? 0 : (1 + right.reach - left.reach) * 0.5
    l.x -= gap * share
    r.x += gap * (1 - share)
    const blend = 1 - exp(-dt / (typing ? 0.009 : 0.021))
    const approach = usingMouse ? blend : max(blend, max(lp, rp) * t)
    const leftPad = this.leftPad = usingMouse && !this.handoff ? l : between(this.leftPad, l, approach)
    const rightPad = this.rightPad = between(this.rightPad, r, approach)
    const leftLift = this.leftLift = max(sin(PI * t), usingMouse ? 0 : max(left.lift, (1 - left.reach) * ready))
    const rightLift = max(0.5 * sin(PI * t), rLift)
    const shift = P(-96 * mouseLeanWeight + 47 * lean, 140 * bend)
    const body = { leftPad, rightPad, shift, mouseLeanWeight }
    const leftShoulder = clamp(track('leftSlide', usingMouse ? 0 : keyboardSlide(body, true) * left.reach, 4, 0.90))
    const rightShoulder = clamp(track('rightSlide', keyboardSlide(body, false) * (usingMouse ? reach : right.reach), 4, 0.90))
    const leftYaw = track('leftYaw', usingMouse ? 0.33 : (380 - leftPad.x) / 450, 5.5, 0.84)
    const rightYaw = track('rightYaw', (510 - rightPad.x) / 450, 5.5, 0.84)
    const eyeClosure = this.eyeClosure = petting || resting
      ? min(1, this.eyeClosure + dt / 0.11) : max(blink, this.eyeClosure - dt / 0.13)
    this.impact *= exp(-dt / 0.064)
    this.tailEnergy = mix(this.tailEnergy, +petting, 1 - exp(-dt / (petting ? 0.10 : 0.24)))
    this.tailPhase = (this.tailPhase + 2 * PI * 3.4 * dt) % (2 * PI)
    const tailAngle = this.tailEnergy * 0.125 * sin(this.tailPhase)
    const x = 453 + shift.x + 14 * mouseLeanWeight + 12 * headLean
    const y = 195 + shift.y - 8 * mouseLeanWeight + 12 * headDip + 8 * nestle + this.impact * 3.5
    const a = cos(bank), b = sin(bank)
    const face = { a, b, c: -b, d: a, tx: x - 453 * a + 195 * b, ty: y - 453 * b - 195 * a }
    const amount = max(abs(lean), bend, abs(headLean), abs(headDip), mouseAmount, mouseLeanWeight,
      eyeClosure, nestle, this.tailEnergy, this.impact, distance(leftPad, leftHome) / 185,
      distance(rightPad, rightHome) / 185, abs(bank), abs(earAngle), abs(mouseOffset.x) / 22,
      abs(mouseOffset.y) / 14, leftShoulder, rightShoulder)
    return { ...body, leftLift, rightLift, leftDown: lp * t, rightDown: rp * t,
      leftShoulder, rightShoulder, leftYaw, rightYaw, lean, bend, headLean, headDip, face,
      gaze: eyes, eyeClosure, tailAngle, nestle, earAngle, mouseAmount, mousePressure,
      mouseOffset, scroll, amount, isStill: amount < 0.0035 }
  }
}

export class Driver {
  constructor() { this.reset() }
  reset(now) {
    this.rig = new Rig()
    this.keyboard = new Keyboard()
    this.pointer = new DeskPointer()
    this.pointerGaze = P()
    this.petUntil = -Infinity
    this.lastTick = now
    this.lastActivity = now
    this.still = true
    this.sleeping = false
    this.blinkAt = now == null ? Infinity : now + 3.9 + Math.random() * 2.8
  }
  activity(now) {
    // Starting a new gesture after low-power idle must not count the
    // previous sleep interval as the first 100 ms of the new gesture.
    if (this.still) this.lastTick = now
    this.lastActivity = now
    this.still = this.sleeping = false
    this.blinkAt = now + 3.9 + Math.random() * 2.8
  }
  key(vk, down, now, interruptsPaper = false) {
    const cap = caps.get(vk)
    if (!cap || this.keyboard.held.has(cap) === !!down) return false
    if (down) {
      if (!this.pointer.down) {
        this.pointer = new DeskPointer()
        this.pointer.typingUntil = now + 0.18
      }
      this.petUntil = -Infinity
      this.rig.impact = 1
    }
    this.keyboard.change(cap, down, now, this.rig.minimumHold(interruptsPaper, this.pointer.down))
    this.activity(now)
    return true
  }
  mouse(dx, dy, down, now) {
    if (now < this.petUntil || !this.pointer.move(dx, dy, !!down, now)) return false
    this.activity(now)
    return true
  }
  wheel(impulse, now) {
    if (now < this.petUntil || !impulse) return false
    this.pointer.scroll(impulse, now)
    this.activity(now)
    return true
  }
  gaze(x, y) { this.pointerGaze = P(clamp(x, -1), clamp(y, -1)) }
  pet(now) {
    this.pointer = new DeskPointer()
    this.petUntil = now + 0.72
    this.activity(now)
  }
  isStill(now) {
    return this.still && (this.sleeping || (now < this.blinkAt && now - this.lastActivity < 60))
  }
  frame(now) {
    if (this.lastActivity == null) this.activity(now)
    const dt = clamp(now - (this.lastTick ?? now), 0, 0.10)
    this.lastTick = now
    const pose = this.keyboard.pose(now)
    const idle = !this.keyboard.held.size && !pose.ready && !pose.lights.length &&
      !pose.focus && !pose.left.reach && !pose.right.reach && !this.pointer.active(now) && now >= this.petUntil
    const resting = idle && now - this.lastActivity >= 60
    if (now >= this.blinkAt + 0.16) this.blinkAt = now + 3.9 + Math.random() * 2.8
    const blink = idle ? max(0, 1 - abs(now - this.blinkAt - 0.080) / 0.080) : 0
    const motion = this.rig.advance(dt, pose, this.pointer, this.pointerGaze, now, now < this.petUntil, blink, resting)
    this.sleeping = resting && now - this.lastActivity > 60.7 && abs(motion.bend - 0.82) < 0.004
    this.still = this.sleeping || (idle && motion.isStill && !resting)
    return { motion, lights: pose.lights }
  }
}
