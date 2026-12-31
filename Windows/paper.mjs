// Timing and atlas coordinates for the authored paper-ball sequence.
// All clocks are monotonic seconds; the caller owns loading and drawing.
const transitionFrames = 7;
const returnFade = 0.38;
const ease = x => {
  const t = Math.max(0, Math.min(1, x));
  return t * t * (3 - 2 * t);
};
const mix = (a, b, t) => a + (b - a) * t;

// The ear-to-chin hit area follows the dog even while a sniff is interrupted.
// Each row is [timeline frame, x, y, width, height] on the 840 × 752 canvas.
const headTrack = [
  [  0, 318,  20, 277, 298], [ 12, 318,  20, 277, 298],
  [ 23, 292,  30, 265, 286], [ 31, 269,  36, 269, 278],
  [ 38, 269,  38, 269, 278], [ 43, 238,  80, 254, 276],
  [ 54, 196, 159, 247, 275], [ 63, 158, 220, 242, 277],
  [ 70, 161, 241, 228, 280], [111, 161, 241, 228, 280],
  [117, 132, 241, 228, 280], [121, 127, 241, 228, 280],
  [126, 161, 241, 228, 280], [162, 161, 241, 228, 280],
  [171, 194, 158, 245, 279], [180, 230,  80, 259, 275],
  [186, 257,  39, 263, 278], [192, 269,  36, 269, 278],
  [199, 292,  30, 265, 286], [207, 318,  20, 277, 298]
];

function validate({ framesPerSecond, frames, columns, rows, width, height, x, y, paperExit }) {
  const integer = (v, low, high) => Number.isInteger(v) && v >= low && v <= high;
  if (!(Number.isFinite(framesPerSecond) && framesPerSecond >= 1 && framesPerSecond <= 60
    && integer(frames, 1, 900) && integer(columns, 1, 8) && integer(rows, 1, 8)
    && integer(width, 1, 420) && integer(height, 1, 376)
    && integer(x, 0, 420 - width) && integer(y, 0, 376 - height)
    && Number.isFinite(paperExit) && paperExit >= 0 && paperExit < frames / framesPerSecond)) {
    throw new RangeError('Invalid KeyDog paper-play manifest');
  }
}

// Follow one pose at a time. A dissolve between a crouch and a sitting
// dog would show two heads, especially against a dark background.
function recover({ began, elapsed, end, keepsPaper }, now) {
  if (now <= began) return elapsed;
  const progress = (now - began) / (end - began);
  if (keepsPaper) {
    // Roll a partially nudged ball back, then reverse the approach.
    const rollStart = 3.85;
    const rollFraction = elapsed > rollStart ? 0.20 : 0;
    if (progress < rollFraction) return mix(elapsed, rollStart, progress / rollFraction);
    const crouch = Math.min(elapsed, 2.35);
    return mix(crouch, Math.min(crouch, 0.36), (progress - rollFraction) / (1 - rollFraction));
  }
  // After the ball exits, only the forward sit-up frames are ball-free.
  const rise = Math.max(5.40, elapsed);
  return mix(rise, Math.max(6.92, rise), progress);
}

export class Paper {
  constructor(manifest) {
    validate(manifest);
    this.manifest = { ...manifest };
    this.started = null;
    this.recovery = null;
    this.count = manifest.frames + 2 * transitionFrames;
    this.duration = this.count / manifest.framesPerSecond;
    this.paperExit = manifest.paperExit + transitionFrames / manifest.framesPerSecond;
    this.paperReturn = this.paperExit + 10;
  }

  start(now) {
    if (!this.canStart(now)) return false;
    this.started = now;
    this.recovery = null;
    return true;
  }

  interrupt(now) {
    if (this.recovery || !this.active(now)) return;
    const frame = (now - this.started) * this.manifest.framesPerSecond;
    const seated = frame <= transitionFrames || frame >= this.count - transitionFrames - 1;
    this.recovery = {
      began: now, elapsed: now - this.started, keepsPaper: now < this.started + this.paperExit,
      end: seated ? now : now + 0.12
    };
  }

  canStart(now) {
    if (this.started === null) return true;
    if (this.recovery?.keepsPaper) return now >= this.recovery.end;
    return now >= this.started + this.paperReturn + returnFade;
  }

  active(now) {
    if (this.started === null || now < this.started) return false;
    return now < (this.recovery?.end ?? this.started + this.duration);
  }

  // Opacity of the stationary prop after the clip hands back to the rig.
  // During playback the moving ball is already in the atlas.
  opacity(now) {
    if (this.started === null || this.recovery?.keepsPaper) return 1;
    return ease((now - (this.started + this.paperReturn)) / returnFade);
  }

  frameIndex(now) {
    if (!this.active(now)) return null;
    const elapsed = this.recovery ? recover(this.recovery, now) : now - this.started;
    return Math.min(this.count - 1, Math.floor(elapsed * this.manifest.framesPerSecond + 1e-8));
  }

  headBounds(now) {
    const index = this.frameIndex(now);
    if (index === null) return null;
    let i = 1;
    while (i < headTrack.length - 1 && headTrack[i][0] < index) i++;
    const a = headTrack[i - 1], b = headTrack[i];
    const t = Math.min(1, (index - a[0]) / (b[0] - a[0]));
    return { x: mix(a[1], b[1], t), y: mix(a[2], b[2], t),
      width: mix(a[3], b[3], t), height: mix(a[4], b[4], t) };
  }

  sample(now) {
    const index = this.frameIndex(now);
    if (index === null) return null;
    const { columns, rows, frames, width, height, x, y } = this.manifest;
    // Hold the first and last seated cells through the seven-frame blends.
    const frame = Math.min(frames - 1, Math.max(0, index - transitionFrames));
    const capacity = columns * rows;
    const cell = frame % capacity;
    return {
      sheet: Math.floor(frame / capacity),
      sx: (cell % columns) * width, sy: Math.floor(cell / columns) * height,
      sw: width, sh: height, dx: 2 * x, dy: 2 * y, dw: 2 * width, dh: 2 * height,
      blend: ease(index / transitionFrames) * ease((this.count - index - 1) / transitionFrames)
    };
  }
}
