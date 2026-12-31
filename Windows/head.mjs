// KeyDog 0.2.9 • PetRig. The muzzle, eyes and ears live in 3D skull space.
// The face transform is applied only after the head turns and nods.
const { sin, cos, sqrt, max, min, hypot, PI } = Math;
const sides = [-1, 1];

export function stroke(ctx, path, color, width) {
  ctx.lineCap = ctx.lineJoin = 'round';
  ctx.lineWidth = width;
  ctx.strokeStyle = color;
  ctx.stroke(path);
}

export function ellipse(ctx, color, x, y, width, height) {
  const p = new Path2D();
  p.ellipse(x + width / 2, y + height / 2, width / 2, height / 2, 0, 0, 2 * PI);
  ctx.fillStyle = color;
  ctx.fill(p);
}

export function wash(ctx, { path, left, top, right, bottom }, light, shadow, edge, width = 3.6) {
  if (edge) stroke(ctx, path, edge, 2 * width);
  const w = right - left;
  const gradient = ctx.createLinearGradient(left + w * 0.2, top, left + w * 0.82, bottom);
  gradient.addColorStop(0, light);
  gradient.addColorStop(1, shadow);
  ctx.fillStyle = gradient;
  ctx.fill(path);
}

// Canvas paths have no boundingBoxOfPath. Include interior extrema, so the
// coat gradient stays anchored to the painted shape during an ear flick.
export class Patch {
  constructor(start) {
    this.path = new Path2D();
    this.path.moveTo(...start);
    this.last = start;
    this.left = this.right = start[0];
    this.top = this.bottom = start[1];
  }

  line(p) {
    this.path.lineTo(...p);
    this.include(p);
    this.last = p;
    return this;
  }

  include([x, y]) {
    this.left = min(this.left, x);
    this.top = min(this.top, y);
    this.right = max(this.right, x);
    this.bottom = max(this.bottom, y);
  }

  quad(control, end) {
    const handle = p => [(p[0] + 2 * control[0]) / 3, (p[1] + 2 * control[1]) / 3];
    return this.cubic(handle(this.last), handle(end), end);
  }

  cubic(b, c, end) {
    const start = this.last;
    this.path.bezierCurveTo(...b, ...c, ...end);
    this.include(end);
    const sample = t => {
      if (!(t > 0 && t < 1)) return;
      const s = 1 - t;
      const at = i => s ** 3 * start[i] + 3 * s * s * t * b[i]
        + 3 * s * t * t * c[i] + t ** 3 * end[i];
      this.include([at(0), at(1)]);
    };
    for (let i = 0; i < 2; i++) {
      const u = b[i] - start[i], v = c[i] - b[i], w = end[i] - c[i];
      const a = u - 2 * v + w, h = v - u;
      if (Math.abs(a) < 1e-10) {
        if (h) sample(-u / (2 * h));
      } else if (h * h >= a * u) {
        const root = sqrt(h * h - a * u);
        sample((-h - root) / a);
        sample((-h + root) / a);
      }
    }
    this.last = end;
    return this;
  }

  close() {
    this.path.closePath();
    return this;
  }
}

export class ShibaHead {
  constructor(motion) {
    this.motion = motion;
    const yaw = 0.385 * motion.headLean, pitch = -0.242 * motion.headDip;
    const cy = cos(yaw), sy = sin(yaw), cp = cos(pitch), sp = sin(pitch);
    // Orthographic projection of Ry(yaw) Rx(pitch).
    this.project = (x, y, z) => [
      453 + cy * x + sy * (sp * y + cp * z),
      195 + cp * y - sp * z
    ];
    this.surface = (x, y, lift = 0) => {
      const z = 106 * sqrt(max(0, 1 - x * x / 18496 - y * y / 13456));
      return this.project(x, y, z + lift);
    };

    // Principal axes of the projected ellipsoid, including the off-diagonal
    // term. The silhouette is continuous when the far cheek turns away.
    const xx = (136 * cy) ** 2 + (116 * sy * sp) ** 2 + (106 * sy * cp) ** 2;
    const yy = (116 * cp) ** 2 + (106 * sp) ** 2;
    const xy = sy * sp * cp * (116 ** 2 - 106 ** 2);
    const d = hypot(xx - yy, 2 * xy);
    const path = new Path2D();
    path.ellipse(453, 195, sqrt((xx + yy + d) / 2), sqrt((xx + yy - d) / 2),
      Math.atan2(2 * xy, xx - yy) / 2, 0, 2 * PI);
    path.closePath();
    this.skull = {
      path, left: 453 - sqrt(xx), right: 453 + sqrt(xx),
      top: 195 - sqrt(yy), bottom: 195 + sqrt(yy)
    };
  }

  transform(ctx) {
    const { a, b, c, d, tx, ty } = this.motion.face;
    ctx.transform(a, b, c, d, tx, ty);
  }

  rim(ctx) {
    ctx.save();
    this.transform(ctx);
    stroke(ctx, this.skull.path, '#fffbf3', 7);
    ctx.restore();
  }

  ear(ctx, side) {
    const tilt = this.motion.earAngle * (1 + side * 0.18);
    const ct = cos(tilt), st = sin(tilt);
    const ear = (x, y, z) => this.project(
      side * (87 + (x - 87) * ct - (y + 86) * st),
      -86 + (y + 86) * ct + (x - 87) * st, z
    );
    const outer = new Patch(ear(38, -101, -12))
      .cubic(ear(55, -128, -18), ear(88, -176, -27), ear(105, -167, -30))
      .cubic(ear(131, -153, -21), ear(133, -77, -17), ear(119, -30, -12)).close();
    wash(ctx, outer, '#f4ae45', '#e39332', '#fffbf3');
    const inset = new Patch(ear(60, -101, 0))
      .cubic(ear(72, -120, -5), ear(90, -147, -13), ear(101, -137, -16))
      .quad(ear(114, -121, -5), ear(111, -63, 1))
      .quad(ear(95, -87, 3), ear(84, -91, 2)).line(ear(76, -74, 3)).close();
    wash(ctx, inset, '#ffedd8', '#ffdcbd');
  }

  eye(ctx, side) {
    const { surface, motion } = this;
    const brow = surface(51 * side, -50);
    const eye = surface(52 * side, -17, 1);
    const u = surface(52 * side + 1, -17, 1);
    const v = surface(52 * side, -16, 1);
    const basis = [u[0] - eye[0], u[1] - eye[1], v[0] - eye[0], v[1] - eye[1]];
    ctx.save();
    ctx.transform(...basis, ...brow);
    ctx.rotate(-0.48 * side);
    ellipse(ctx, '#ffedd8', -16, -10.5, 32, 21);
    ctx.restore();

    ctx.save();
    ctx.transform(...basis, ...eye);
    ctx.scale(side, 1);
    const closed = motion.eyeClosure;
    const lid = new Path2D();
    lid.moveTo(-21, 12 - 11 * closed);
    lid.bezierCurveTo(-17, -20 + 7 * closed, 7, -17 + 4 * closed, 21, -9 + 10 * closed);
    if (closed < 0.96) {
      const aperture = new Path2D(lid);
      aperture.bezierCurveTo(18, 11 - 24 * closed, 6, 20 - 33 * closed, -21, 12 - 11 * closed);
      aperture.closePath();
      ctx.save();
      ctx.clip(aperture);
      ctx.fillStyle = '#fff7ec';
      ctx.fillRect(-28, -28, 56, 56);
      const dx = -2 + 4.4 * motion.gaze.x * side, dy = -0.3 + 3.9 * motion.gaze.y;
      ellipse(ctx, '#39261b', dx - 18, dy - 19, 36, 39);
      ellipse(ctx, '#251914', dx - 13, dy - 16, 26, 30);
      ellipse(ctx, '#fffdf5', dx - 4 - 5 * side, dy - 11, 8.4, 8.4);
      ctx.restore();
    }
    stroke(ctx, lid, '#302019', 4.6);
    ctx.restore();
  }

  draw(ctx) {
    const { surface, skull } = this;
    ctx.save();
    this.transform(ctx);
    for (const side of sides) this.ear(ctx, side);
    ctx.save();
    ctx.shadowColor = 'rgba(156,83,39,0.14)';
    ctx.shadowOffsetY = 4;
    ctx.shadowBlur = 4;
    ctx.fillStyle = '#efa33c';
    ctx.fill(skull.path);
    ctx.restore();
    wash(ctx, skull, '#f4ad42', '#e89a38');
    ctx.clip(skull.path);
    const cream = new Patch([300, 235])
      .cubic(surface(-130, -22), surface(-86, -24), surface(-69, -4))
      .quad(surface(-47, 26), surface(-28, 10))
      .quad(surface(0, -2, 19), surface(28, 10))
      .quad(surface(47, 26), surface(69, -4))
      .cubic(surface(86, -24), surface(130, -22), [606, 235])
      .line([606, 330]).line([300, 330]).close();
    wash(ctx, cream, '#fff0dc', '#f9e3cd');
    for (const side of sides) this.eye(ctx, side);
    const lip = new Path2D();
    lip.moveTo(...surface(0, 38, 23));
    lip.lineTo(...surface(0, 47, 18));
    for (const side of sides) {
      lip.moveTo(...surface(0, 47, 18));
      lip.bezierCurveTo(...surface(side * 15, 60, 13), ...surface(side * 37, 61, 10),
        ...surface(side * 48, 43, 9));
    }
    stroke(ctx, lip, '#422722', 3.9);
    const nose = new Patch(surface(0, 41, 24))
      .cubic(surface(-8, 41, 24), surface(-22, 32, 27), surface(-21, 20, 29))
      .cubic(surface(-24, 7, 26), surface(24, 7, 26), surface(21, 20, 29))
      .cubic(surface(22, 32, 27), surface(8, 41, 24), surface(0, 41, 24));
    wash(ctx, nose, '#41332d', '#281d1a');
    ctx.restore();
  }
}
