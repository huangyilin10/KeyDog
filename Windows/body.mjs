import { Patch, wash, stroke, ellipse } from './head.mjs';

// 840 × 752 illustration space, +Z towards the viewer. The paw turns
// independently of the forearm. Only the shoulder blade may slide.
const upper = 134, lower = 144;
const { PI, sin, cos, min, max, sqrt, hypot, abs } = Math;
const clamp = x => min(1, max(0, x));
const point = (x, y, z) => ({ x, y, z });
const diff = (a, b) => point(a.x - b.x, a.y - b.y, a.z - b.z);
const dot = (a, b) => a.x * b.x + a.y * b.y + a.z * b.z;
const unit = v => {
  const len = sqrt(dot(v, v));
  return point(v.x / len, v.y / len, v.z / len);
};
const step = (p, v, amount) => point(p.x + v.x * amount, p.y + v.y * amount, p.z + v.z * amount);

export function keyboardSlide(motion, left) {
  const paw = left ? motion.leftPad : motion.rightPad;
  const x = (left ? 360 : 540) + motion.shift.x + 32 * motion.mouseLeanWeight;
  const y = 328 + motion.shift.y * 0.86;
  return clamp((hypot(paw.x - x, paw.y - y) - (upper + lower)) / 100);
}

class Foreleg {
  constructor(motion, left) {
    const sign = this.side = left ? -1 : 1;
    const paw = left ? motion.leftPad : motion.rightPad;
    this.lift = left ? motion.leftLift : motion.rightLift;
    this.contact = left ? motion.leftDown : motion.rightDown;
    const mouse = this.mouseReach = left ? motion.mouseAmount : 0;
    const yaw = left ? motion.leftYaw : motion.rightYaw;
    const pitch = 0.585 + 0.19 * this.lift - 0.115 * this.contact - mouse * 0.035
      + mouse * motion.scroll * 0.21;
    const f = this.forward = point(-sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch));
    const a = this.across = point(cos(yaw), 0, sin(yaw));
    const up = this.top = point(-a.z * f.y, a.z * f.x - a.x * f.z, a.x * f.y);
    const z = 70 + max(0, paw.y - 560) * 0.72 + 28 * mouse - 10 * this.lift;
    this.knuckle = point(paw.x, paw.y - 3, z);
    const wrist = this.wrist = step(step(this.knuckle, f, -20), up, 3);

    // Both shoulders open on a wide chord. On the mouse only one slides.
    const m = motion.mouseLeanWeight, shift = motion.shift;
    const spread = max(0, abs(motion.rightPad.x - motion.leftPad.x) - 275);
    const opening = min(1, spread / 240) * (1 - motion.mouseAmount);
    const socketX = 450 + shift.x + sign * (90 + 24 * opening) + 32 * m - 52 * mouse;
    const socketY = 328 + shift.y * 0.86 - sign * m * 8 + 7 * opening;
    const socket = point(socketX, socketY + 43 * mouse, 17 + 32 * motion.bend - sign * m * 26 + 19 * mouse);
    const slide = left ? motion.leftShoulder : motion.rightShoulder;
    this.root = point(450 + shift.x + 15 * m + sign * (73 + 5 * m), socketY - 37 + 44 * slide, 12);

    const axisVector = diff(wrist, socket);
    const axis = unit(axisVector);
    const span = min(upper + lower - 2 - 10 * slide, sqrt(dot(axisVector, axisVector)));
    const shoulder = this.shoulder = step(wrist, axis, -span);
    const along = (upper * upper - lower * lower + span * span) / (2 * span);
    const radius = sqrt(max(0, upper * upper - along * along));
    const outside = clamp((paw.x - socketX) * sign / 105);
    const pole = point(sign * (-0.12 + 0.38 * motion.bend - 0.62 * outside - 0.23 * mouse),
      0.12 + 0.48 * outside, -1);
    const normal = step(pole, axis, -dot(pole, axis));
    const direction = dot(normal, normal) > 0.0001 ? unit(normal) : point(sign, 0, 0);
    this.elbow = step(step(shoulder, axis, along), direction, radius);
    this.tube = this.silhouette();
  }

  center(t) {
    const u = 1 - t;
    const { shoulder, elbow, wrist } = this;
    // Cubic Bezier, with both handles interpolated along the bones.
    const a = u ** 3 + 0.13 * 3 * u * u * t;
    const b = 0.87 * 3 * u * u * t + 0.64 * 3 * u * t * t;
    const c = 0.36 * 3 * u * t * t + t ** 3;
    return point(a * shoulder.x + b * elbow.x + c * wrist.x,
      a * shoulder.y + b * elbow.y + c * wrist.y,
      a * shoulder.z + b * elbow.z + c * wrist.z);
  }

  silhouette() {
    // Sweep one continuous outline along both sides of the elbow arc.
    const { root, shoulder } = this, join = this.center(6 / 32);
    const samples = [];
    for (let i = 0; i < 10; i++) {
      const t = i / 10, u = 1 - t;
      samples.push(point(
        root.x * u * u + shoulder.x * 2 * u * t + join.x * t * t,
        root.y * u * u + shoulder.y * 2 * u * t + join.y * t * t,
        root.z * u * u + shoulder.z * 2 * u * t + join.z * t * t));
    }
    for (let i = 6; i <= 32; i++) samples.push(this.center(i / 32));

    let tube;
    const other = [];
    const last = samples.length - 1;
    for (let i = 0; i <= last; i++) {
      const t = max(0, i - 4) / 32, p = samples[i];
      const d = diff(samples[min(i + 1, last)], samples[max(i - 1, 0)]);
      const angle = Math.atan2(d.y, d.x) + PI / 2;
      const taper = 39 - 15.5 * t + (0.5 - 4.5 * this.mouseReach) * sin(t * PI);
      const r = taper * (1 + p.z / 2200);
      const dx = r * cos(angle), dy = r * sin(angle);
      if (i === 0) tube = new Patch([p.x - dx, p.y - dy]);
      else tube.line([p.x + dx, p.y + dy]);
      if (i === 0 || i === last) {
        const start = i === 0 ? angle + PI : angle;
        tube.path.arc(p.x, p.y, r, start, start - PI, true);
        // Include both endpoints and the axis extrema of the semicircle.
        tube.include(i === 0 ? [p.x + dx, p.y + dy] : [p.x - dx, p.y - dy]);
        for (let a = Math.floor(start * 2 / PI) * PI / 2; a > start - PI; a -= PI / 2) {
          tube.include([p.x + r * cos(a), p.y + r * sin(a)]);
        }
      }
      if (i !== last) other.push([p.x - dx, p.y - dy]);
    }
    for (let i = other.length - 1; i >= 0; i--) tube.line(other[i]);
    return tube.close();
  }

  draw(c, reach) {
    c.save();
    c.shadowOffsetX = this.side * 1.5;
    c.shadowOffsetY = 2;
    c.shadowBlur = 3;
    c.shadowColor = 'rgba(120,56,23,0.26)';
    c.fillStyle = '#E99B34';
    c.fill(this.tube.path);
    c.restore();
    wash(c, this.tube, '#E99D36', '#F0AC49');

    // Project each toe in the paw's own frame to keep the sole anchored.
    const { knuckle, across, forward, top } = this;
    function local(x, z, h) {
      return [
        knuckle.x + (across.x * x + forward.x * z + top.x * h) * (0.78 + 0.22 * reach),
        knuckle.y + (across.y * x + forward.y * z + top.y * h) * (0.59 + 0.41 * reach)
      ];
    }
    const pad = new Patch(local(-25, -19, 1))
      .cubic(local(-17, -16, 19), local(17, -16, 19), local(25, -19, 1))
      .cubic(local(33, -13, 1), local(36, 12, -1), local(30, 20, 0))
      .cubic(local(21, 33, -3), local(-21, 33, -3), local(-30, 20, 0))
      .cubic(local(-36, 12, -1), local(-33, -13, 1), local(-25, -19, 1)).close();
    wash(c, pad, '#FFF2DD', '#FBE0C8', '#D89D5A', 1.3);
    for (const x of [-10.7, 10.7]) {
      const toe = new Path2D();
      toe.moveTo(...local(x, 28, -1));
      toe.quadraticCurveTo(...local(x * 1.12, 19, 1), ...local(x * 0.84, 13, 4));
      stroke(c, toe, '#DFAD82', 2.3);
    }
  }
}

// Ribs follow the shoulders over a seated pelvis. Reaching farther with
// one paw must never change the width of the torso.
function ribs({ shift, mouseLeanWeight: m }) {
  const x = 450 + shift.x, y = 323 + shift.y * 0.86;
  const near = x - 112 + 51 * m, far = x + 105;
  const top = [x + 14 * m, y - 110];
  return new Patch(top)
    .cubic([x - 75 + 32 * m, y - 104], [near - 23 - 8 * m, y - 23], [near, y + 38])
    .cubic([near + 12 + 16 * m, y + 95], [312 + 44 * m, 578 - 58 * m], [389, 582])
    .line([534, 582])
    .cubic([540, 505], [559 - 10 * m, 457], [570 - 24 * m, 442])
    .cubic([far + 32 + 36 * m, 350 + 15 * m], [x + 111 + 10 * m, y - 98 + 20 * m], top)
    .close();
}

function ruff({ shift, mouseLeanWeight: turn }, shouldersOnly) {
  function fur(x, y) {
    const depth = clamp((y - 320) / 206);
    return [
      x + shift.x * (1 - 0.41 * depth) + (12 + 23 * depth) * turn - (x - 450) * 0.11 * turn,
      y + shift.y * (0.97 - 0.77 * depth) - (x - 450) * 0.12 * turn
    ];
  }
  const bib = new Patch(fur(384, 255))
    .quad(fur(391, 304), fur(415, 341))
    .quad(fur(396, 337), fur(382, 326))
    .quad(fur(379, 324), fur(378, 337))
    .cubic(fur(372, 378), fur(412, 385), fur(411, 430));
  if (shouldersOnly) {
    bib.quad(fur(450, 450), fur(489, 430));
  } else {
    bib.cubic(fur(408, 468), fur(400, 524), fur(447, 526))
      .cubic(fur(494, 526), fur(486, 471), fur(489, 430));
  }
  return bib.cubic(fur(488, 389), fur(536, 378), fur(530, 337))
    .quad(fur(529, 322), fur(525, 326))
    .quad(fur(512, 337), fur(494, 341))
    .quad(fur(516, 308), fur(523, 255)).close();
}

function haunches(closed) {
  const pair = new Path2D();
  for (const sign of [-1, 1]) {
    const x = dx => 447.5 + sign * dx;
    pair.moveTo(x(121.5), 441);
    pair.bezierCurveTo(x(88.5), 437, x(83.5), 522, x(81.5), 566);
    if (closed) {
      pair.lineTo(x(81), 582);
      pair.lineTo(x(175), 582);
      pair.lineTo(x(175), 441);
      pair.closePath();
    }
  }
  return pair;
}

function outside(path, transform) {
  const mask = new Path2D();
  mask.rect(0, 0, 840, 752);
  mask.addPath(path, transform);
  return mask;
}

// Cache only the stationary seat, which also casts the shadow on the tail.
// Create paths lazily so the motion solver can run in Node without Canvas.
let seat, aroundKnees, folds;
function prepareSeat() {
  if (seat) return;
  seat = new Patch([326, 438])
    .cubic([373, 442], [514, 460], [569, 438])
    .cubic([624, 444], [652, 537], [577, 581])
    .line([318, 581])
    .cubic([243, 537], [271, 444], [326, 438]).close();
  aroundKnees = outside(haunches(true));
  folds = haunches(false);
}

export class WorkingPose {
  constructor(ctx, motion) {
    prepareSeat();
    this.ctx = ctx;
    this.motion = motion;
    this.ribCage = ribs(motion);
    this.left = new Foreleg(motion, true);
    this.right = new Foreleg(motion, false);
  }

  rim() {
    const c = this.ctx;
    c.save();
    stroke(c, this.ribCage.path, '#FFF9F2', 7);
    stroke(c, seat.path, '#FFF9F2', 7);
    for (const leg of [this.left, this.right]) stroke(c, leg.tube.path, '#FFFBF3', 7);
    c.restore();
  }

  static drawKneeShadow(c) {
    prepareSeat();
    c.save();
    // Canvas shadows are specified in device pixels, unlike the stroke.
    c.shadowOffsetX = c.shadowOffsetY = 0;
    c.shadowBlur = abs(c.getTransform().a * 14);
    c.shadowColor = 'rgba(140,55,10,0.52)';
    stroke(c, seat.path, 'rgba(174,84,27,0.46)', 10);
    c.restore();
  }

  chest() {
    const c = this.ctx, motion = this.motion, m = motion.mouseLeanWeight;
    const x = 450 + motion.shift.x + 25 * m, y = 323 + motion.shift.y * 0.86;
    c.save();
    wash(c, seat, '#EFA33B', '#E49A36');
    c.save();
    c.clip(aroundKnees, 'evenodd');
    wash(c, this.ribCage, '#F1A93C', '#E5972F');
    c.clip(this.ribCage.path);
    const belly = new Patch([x, y + 33])
      .cubic([x - 69, y + 50], [356 - 8 * m, 517 + 16 * m], [378, 586])
      .line([516, 586])
      .cubic([544 - 32 * m, 470 + 43 * m], [x + 82, y + 52], [x, y + 33]).close();
    wash(c, belly, '#F3DCC7', '#EBD1B9');
    const bib = ruff(motion, false);
    wash(c, bib, '#FFECD9', '#FAE5CF');
    c.clip(bib.path);
    const face = motion.face;
    c.transform(face.a, face.b, face.c, face.d, face.tx, face.ty);
    ellipse(c, 'rgba(164,88,34,0.12)', 325, 122, 262, 205);
    c.restore();
    stroke(c, folds, 'rgba(185,111,38,0.42)', 4);
    c.restore();
  }

  paws() {
    const { ctx: c, left, right, motion } = this;
    c.save();
    for (const leg of [left, right]) {
      const k = leg.knuckle;
      const alpha = (0.18 + 0.13 * leg.contact) * (1 - leg.lift);
      ellipse(c, `rgba(85,46,16,${alpha})`, k.x - 31, k.y + 5, 63, 16);
    }
    const order = left.knuckle.z < right.knuckle.z ? [left, right] : [right, left];
    const collar = ruff(motion, true);
    for (const leg of order) {
      c.save();
      // Roll a crossing shoulder over the ruff instead of cutting into the arm.
      const inward = (leg.shoulder.x - leg.knuckle.x) * leg.side;
      const width = clamp((125 - inward) / 76);
      if (width > 0) {
        const mid = (collar.left + collar.right) / 2;
        c.clip(outside(collar.path, { a: width, b: 0, c: 0, d: 1, e: mid * (1 - width), f: 0 }), 'evenodd');
      }
      const extensionY = abs(leg.knuckle.y - 580) / 45;
      const reach = min(1, max(extensionY, leg.lift, leg.contact, leg.side < 0 ? motion.mouseAmount : 0));
      leg.draw(c, reach);
      c.restore();
    }
    c.restore();
  }
}
