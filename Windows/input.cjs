'use strict';

// Read only the high (currently pressed) bit. Never translate keys to
// characters, suppress events, install hooks or keep an input history.
function makeReader() {
  if (process.platform !== 'win32') throw new Error('需要 Windows 桌面。');
  const user32 = require('koffi').load('user32.dll');
  const getState = user32.func('short __stdcall GetAsyncKeyState(int vk)');
  return vk => getState(vk) < 0;
}

class Feedback {
  constructor(keys, isDown) {
    this.keys = keys;
    this.isDown = isDown;
    this.pressed = new Set();
    this.button = false;
    this.last = null;
  }

  poll(point, overDog) {
    const edges = [];
    for (const vk of this.keys) {
      const down = this.isDown(vk);
      if (down === this.pressed.has(vk)) continue;
      if (down) this.pressed.add(vk);
      else this.pressed.delete(vk);
      edges.push([vk, down]);
    }
    const button = this.isDown(1) || this.isDown(2) || this.isDown(4);
    const down = button && !overDog;
    const dx = this.last && !overDog ? point.x - this.last.x : 0;
    const dy = this.last && !overDog ? point.y - this.last.y : 0;
    this.last = overDog ? null : point;
    const changed = this.button !== down;
    this.button = down;
    return { edges, move: changed || dx || dy ? [dx, dy, down] : null };
  }
}
module.exports = { Feedback, makeReader };
