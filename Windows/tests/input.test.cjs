const test = require('node:test');
const assert = require('node:assert/strict');
const { Feedback } = require('../input.cjs');

test('simultaneous keys, no repeats, release and unsupported positions', () => {
  const held = new Set([65,80,112]);
  const poll = new Feedback([65,80], vk => held.has(vk));
  const p = { x:3, y:4 };
  assert.deepEqual(poll.poll(p, false).edges, [[65,true],[80,true]]);
  assert.deepEqual(poll.poll(p, false).edges, []);
  held.clear();
  assert.deepEqual(poll.poll(p, false).edges, [[65,false],[80,false]]);
});
test('petting and dragging do not animate the desktop mouse', () => {
  const poll = new Feedback([], vk => vk === 1);
  assert.equal(poll.poll({x:10,y:12}, true).move, null);
  assert.deepEqual(poll.poll({x:30,y:40}, false).move, [0,0,true]);
  assert.deepEqual(poll.poll({x:37,y:39}, false).move, [7,-1,true]);
  assert.deepEqual(poll.poll({x:20,y:29}, true).move, [0,0,false]);
});
