import { strict as assert } from 'node:assert'
import test from 'node:test'
import { Driver, supportedKeys } from '../motion.mjs'

const A = 65, P = 80, Q = 81
function simulation() {
  const dog = new Driver()
  let tick = 0
  let frame = dog.frame(0)
  return {
    dog,
    at(time) {
      while (tick < Math.round(time * 60)) frame = dog.frame(++tick / 60)
      return frame
    }
  }
}

test('all 55 illustrated positions respond, repeated down and unrelated keys are ignored', () => {
  assert.equal(new Set(supportedKeys).size, 55)
  for (const vk of supportedKeys) {
    const { dog, at } = simulation()
    assert.equal(dog.key(vk, true, 0), true)
    assert.equal(dog.key(vk, true, 0.05), false)
    assert.equal(dog.key(17, true, 0.05), false)
    const { motion, lights } = at(0.2)
    assert.equal(lights.length, 1)
    assert.equal(lights[0].corners.length, 4)
    assert.equal(lights[0].intensity, 1)
    assert.equal(motion.leftDown + motion.rightDown, 1)
    assert.ok(motion.bend < 0.27)
    assert.ok(motion.gaze.y > 0.68)
    dog.key(vk, false, 0.2)
    assert.deepEqual(at(0.5).lights, [])
  }
})

test('A + P land independently, eyes follow the last held key, paws hover before settling', () => {
  const { dog, at } = simulation()
  dog.key(A, true, 0)
  dog.key(P, true, 0)
  const { motion: chord, lights } = at(0.25)
  assert.equal(lights.length, 2)
  assert.deepEqual(chord.leftPad, { x: 344, y: 662 })
  assert.deepEqual(chord.rightPad, { x: 694, y: 636 })
  assert.equal(chord.leftDown, 1)
  assert.equal(chord.rightDown, 1)
  assert.ok(chord.headLean < -0.4)
  dog.key(P, false, 0.25)
  const { motion: single, lights: active } = at(0.5)
  assert.equal(active.length, 1)
  assert.equal(single.leftDown, 0)
  assert.equal(single.rightDown, 1)
  assert.ok(single.headLean > 0.9)
  dog.key(A, false, 0.5)
  assert.ok(at(0.9).motion.leftLift > 0.95)
  assert.ok(at(2).motion.isStill)
})

test('an interrupted same-paw chord returns to its held key, with no backlog after a burst', () => {
  const { dog, at } = simulation()
  dog.key(A, true, 0)
  at(0.1)
  dog.key(Q, true, 0.1)
  dog.key(Q, false, 0.105)
  assert.equal(at(0.2).motion.rightPad.x, 707.5)
  assert.equal(at(0.45).motion.rightPad.x, 694)
  dog.key(A, false, 0.45)
  for (let i = 0; i < 32; i++) {
    const vk = [P, A, Q, 79][i % 4], time = 0.5 + i / 60
    dog.key(vk, true, time)
    dog.key(vk, false, time + 0.002)
    const { motion } = at(time + 1 / 60)
    assert.ok(motion.rightPad.x - motion.leftPad.x >= 72.999)
  }
  assert.deepEqual(at(1.45).lights, [])
  assert.ok(at(3.5).motion.isStill)
})

test('a short click and wheel tick wait for paw contact; typing takes the paw back', () => {
  const { dog, at } = simulation()
  dog.mouse(-50, 32, true, 0)
  dog.wheel(1, 0.005)
  dog.mouse(0, 0, false, 0.02)
  assert.equal(at(0.2).motion.mousePressure, 0)
  const { motion: press } = at(0.3)
  assert.ok(press.mousePressure > 0.9)
  assert.ok(press.scroll > 0.9)
  assert.equal(press.leftPad.x, 115 + press.mouseOffset.x)
  assert.ok(press.bend < 0.24)
  dog.mouse(12, -6, false, 0.34)
  assert.ok(at(0.58).motion.leftPad.x > press.leftPad.x + 5)
  dog.key(P, true, 0.6)
  dog.key(P, false, 0.61)
  const { motion: tap, lights } = at(0.8)
  assert.equal(tap.leftDown, 1)
  assert.deepEqual(tap.leftPad, { x: 344, y: 662 })
  assert.equal(lights.length, 1)
})

test('held drag keeps one paw on mouse until a chord needs both', () => {
  const { dog, at } = simulation()
  dog.mouse(20, 15, true, 0)
  at(0.5)
  dog.key(P, true, 0.5)
  const { motion: mixed } = at(0.75)
  assert.equal(mixed.leftPad.x, 115 + mixed.mouseOffset.x)
  assert.ok(Math.abs(mixed.rightPad.x - 344) < 0.01)
  dog.key(A, true, 0.75)
  const { motion: chord } = at(1)
  assert.equal(chord.leftPad.x, 344)
  assert.equal(chord.rightPad.x, 694)
  dog.reset(1)
  assert.deepEqual(at(1.1).lights, [])
  assert.equal(at(1.2).motion.mouseAmount, 0)
})

test('pet closes eyes and wags tail; idle sleep wakes on input', () => {
  const { dog, at } = simulation()
  dog.pet(0)
  assert.equal(at(0.2).motion.eyeClosure, 1)
  assert.ok(Math.abs(at(0.2).motion.tailAngle) > 0.06)
  assert.ok(at(3).motion.isStill)
  dog.frame(60)
  const asleep = dog.frame(60.1).motion
  assert.equal(asleep.eyeClosure, 1)
  dog.key(A, true, 60.1)
  assert.equal(dog.isStill(60.1), false)
  dog.frame(60.2)
  assert.equal(dog.frame(60.3).motion.eyeClosure, 0)
})
