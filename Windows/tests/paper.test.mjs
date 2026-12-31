import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { Paper } from '../paper.mjs';

const asset = file => readFileSync(new URL('../../Resources/Paper/' + file, import.meta.url));
const manifest = JSON.parse(asset('paper-play.json'));
const frameOf = ({ sheet, sx, sy }) => 25 * sheet + 5 * sy / 288 + sx / 350;

test('paper clip maps all 209 cells into the nine real PNG sheets', () => {
  const paper = new Paper(manifest);
  const at = 103.05;
  assert.equal(paper.sample(at), null);
  assert.equal(paper.opacity(at), 1);
  assert.equal(paper.start(at), true);
  assert.equal(paper.sample(at - 0.01), null);
  assert.deepEqual(paper.sample(at), {
    sheet: 0, sx: 0, sy: 0, sw: 350, sh: 288, dx: 0, dy: 22, dw: 700, dh: 576, blend: 0
  });
  for (let sheet = 0; sheet < 9; sheet++) {
    const png = asset('paper-play-0' + sheet + '.png');
    assert.equal(png.toString('ascii', 1, 4), 'PNG');
    assert.equal(png.readUInt32BE(16), 1750);
    assert.equal(png.readUInt32BE(20), 1440);
  }
  for (let frame = 0; frame < 209; frame++) {
    const crop = paper.sample(at + (frame + 7) / 30);
    assert.equal(frameOf(crop), frame);
    assert.equal(crop.blend, 1);
    assert.ok(crop.sx >= 0 && crop.sx + crop.sw <= 1750);
    assert.ok(crop.sy >= 0 && crop.sy + crop.sh <= 1440);
  }
  for (let frame = 0; frame < 7; frame++) {
    const first = paper.sample(at + frame / 30), last = paper.sample(at + (222 - frame) / 30);
    assert.equal(frameOf(first), 0);
    assert.equal(frameOf(last), 208);
    assert.equal(first.blend, last.blend);
    assert.ok(first.blend >= 0 && first.blend < 1);
  }
  assert.equal(paper.sample(at + 223 / 30), null);
});

test('after exit the ball returns ten seconds later, then fades in for 380 ms', () => {
  const paper = new Paper(manifest);
  paper.start(0);
  assert.equal(paper.start(3), false);
  const returns = 5 + 7 / 30 + 10;
  assert.equal(paper.active(8), false);
  assert.equal(paper.canStart(8), false);
  assert.equal(paper.opacity(returns), 0);
  assert.ok(Math.abs(paper.opacity(returns + 0.19) - 0.5) < 1e-10);
  assert.equal(paper.start(returns + 0.37), false);
  assert.equal(paper.opacity(returns + 0.38), 1);
  assert.equal(paper.start(returns + 0.38), true);
});

test('interrupting before exit reverses the approach once and keeps the ball', () => {
  const paper = new Paper(manifest);
  paper.start(0);
  const current = paper.sample(4.5);
  paper.interrupt(4.5);
  assert.deepEqual(paper.sample(4.5), current);
  paper.interrupt(4.51);
  assert.ok(frameOf(paper.sample(4.52)) < frameOf(current));
  assert.ok(frameOf(paper.sample(4.61)) < 20);
  assert.equal(paper.canStart(4.61), false);
  assert.equal(paper.sample(4.62), null);
  assert.equal(paper.opacity(4.62), 1);
  assert.equal(paper.start(4.62), true);
  paper.interrupt(4.7);
  assert.equal(paper.active(4.7), false);
  assert.equal(paper.canStart(4.7), true);
});

test('an interruption once the ball leaves uses only ball-free sit-up frames', () => {
  const paper = new Paper(manifest);
  paper.start(10);
  const exit = 10 + (5 + 7 / 30);
  paper.interrupt(exit);
  const first = frameOf(paper.sample(exit));
  assert.ok(frameOf(paper.sample(exit + 0.06)) > first);
  assert.equal(paper.sample(exit + 0.12), null);
  assert.equal(paper.opacity(exit + 0.12), 0);
  assert.equal(paper.start(exit + 9), false);
  assert.equal(paper.start(exit + 11), true);
});

test('the petting area follows the head through crouch, sniff, and recovery', () => {
  const paper = new Paper(manifest);
  paper.start(0);
  assert.deepEqual(paper.headBounds(0), { x: 318, y: 20, width: 277, height: 298 });
  assert.deepEqual(paper.headBounds(121 / 30), { x: 127, y: 241, width: 228, height: 280 });
  const x = paper.headBounds(124 / 30).x;
  assert.ok(x > 127 && x < 161);
  paper.interrupt(4.2);
  assert.ok(paper.headBounds(4.31).y < 60);
  assert.equal(paper.headBounds(4.33), null);
});

test('reject invalid atlas bounds and timing', () => {
  for (const change of [{ width: 421 }, { x: 71 }, { height: 366 }, { columns: 0 },
    { frames: 1.5 }, { framesPerSecond: 0 }, { paperExit: 8 }, { paperExit: -1 }]) {
    assert.throws(() => new Paper({ ...manifest, ...change }), RangeError);
  }
});
