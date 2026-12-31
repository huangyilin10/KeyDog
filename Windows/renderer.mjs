import { Driver } from './motion.mjs';
import { drawDog, drawPaper } from './artwork.mjs';
import { Paper } from './paper.mjs';

const api = window.dog;
const now = () => performance.now()/1000;
const canvas = document.querySelector('canvas');
const ctx = canvas.getContext('2d', {willReadFrequently:true});
const driver = new Driver();
const assets = { sheets:[] };
let paper, settings, last, pending, alarm, pointer, passing = false, demo;
let held = false, petting = false, busy = false;

const fail = error => api.error(error?.message || String(error));
window.addEventListener('error', e => fail(e.error || e.message));
window.addEventListener('unhandledrejection', e => fail(e.reason));

async function image(file, w, h) {
  const img = new Image();
  img.src = new URL('../Resources/' + file, import.meta.url);
  await img.decode();
  if (img.naturalWidth !== w || img.naturalHeight !== h) throw Error('素材尺寸有误 ' + file);
  return img;
}

async function loadPaper() {
  const m = settings.manifest;
  const count = Math.ceil(m.frames / (m.rows*m.columns));
  if (assets.sheets.length === count) return;
  assets.sheets = await Promise.all(Array.from({length:count}, (_,i) =>
    image('Paper/paper-play-' + String(i).padStart(2,'0') + '.png', m.width*m.columns,m.height*m.rows)));
}

const base = new Driver().frame(0);
let layer;
function paint(t) {
  const frame = paper.sample(t);
  last = driver.frame(t);
  ctx.clearRect(0,0,840,752);
  if (!frame) {
    drawDog(ctx,assets,last,paper.opacity(t));
    if (assets.sheets.length && !busy && !settings.check) assets.sheets.length = 0;
    return;
  }
  if (frame.blend === 1) return drawPaper(ctx,assets,frame);
  // Blend completed plates. Fading the individual limbs would show seams.
  layer ??= new OffscreenCanvas(840,752);
  const buffer = layer.getContext('2d');
  buffer.clearRect(0,0,840,752);
  drawDog(buffer,assets,base,frame.sheet === 0 ? 1 : 0);
  ctx.save();
  ctx.globalAlpha = 1-frame.blend;
  ctx.drawImage(layer,0,0);
  buffer.clearRect(0,0,840,752);
  drawPaper(buffer,assets,frame);
  ctx.globalCompositeOperation = 'lighter';
  ctx.globalAlpha = frame.blend;
  ctx.drawImage(layer,0,0);
  ctx.restore();
}

function atRest() {
  const t = now();
  if (!driver.isStill(t) || paper.opacity(t) !== paintedOpacity) wake();
  else alarm = setTimeout(atRest, 80);
}
let paintedOpacity = 1;
function wake() {
  clearTimeout(alarm);
  if (pending) return;
  pending = requestAnimationFrame(() => {
    pending = null;
    const t = now();
    if (petting) driver.pet(t);
    paint(t);
    paintedOpacity = paper.opacity(t);
    if (pointer && !held) passThrough(...pointer);
    if (paper.active(t) || !driver.isStill(t) || (paintedOpacity>0 && paintedOpacity<1)) wake();
    else alarm = setTimeout(atRest, 80);
  });
}

function cancelPaper(t) {
  busy = false;
  paper.interrupt(t);
}
async function play() {
  if (busy || !paper.canStart(now()) || driver.keyboard.held.size) return;
  busy = true;
  try {
    await loadPaper();
    if (!busy || driver.keyboard.held.size) return;
    const t = now();
    driver.reset(t);
    paper.start(t);
    wake();
  } finally { busy = false; }
}
function pat(t) {
  cancelPaper(t);
  driver.pet(t);
  wake();
}
function stopDemo(t) {
  if (!demo) return;
  clearTimeout(demo);
  demo = null;
  for (const key of [65,80]) driver.key(key,false,t);
}
function receive({action, edges = [], move, gaze, reset}) {
  const t = now();
  if (reset || action || edges.length) stopDemo(t);
  if (reset) driver.reset(t);
  if (action === 'paper') return void play();
  if (action === 'pet') return pat(t);
  if (action === 'demo' && !driver.keyboard.held.size) {
    cancelPaper(t);
    for (const key of [65,80]) driver.key(key,true,t,true);
    demo = setTimeout(()=>{stopDemo(now());wake();},560);
  }
  if (move && !held && (!paper.active(t) && !busy || move[2])) {
    if (move[2]) cancelPaper(t);
    if (gaze) driver.gaze(...gaze);
    driver.mouse(...move,t);
  }
  for (const [vk,down] of edges) {
    const interrupted = paper.active(t);
    if (down) { cancelPaper(t); petting = false; }
    driver.key(vk,down,t,interrupted);
  }
  wake();
}

function coordinates(e) {
  return [Math.floor(e.clientX*840/innerWidth), Math.floor(e.clientY*752/innerHeight)];
}
function passThrough(x,y) {
  const pass = x<0 || y<0 || x>=840 || y>=752 || ctx.getImageData(x,y,1,1).data[3]<12;
  if (passing !== pass) { passing = pass; api.pass(pass); }
}
function onHead(x,y) {
  const b = paper.headBounds(now());
  if (b) return x>=b.x && x<b.x+b.width && y>=b.y && y<b.y+b.height;
  const {a,b:s,c,d,tx,ty} = last.motion.face;
  const ux = a*(x-tx)+s*(y-ty), uy = c*(x-tx)+d*(y-ty);
  return ux>=310 && ux<=597 && uy>=14 && uy<=318;
}
function bind() {
  window.addEventListener('mousemove', e=>{
    pointer = coordinates(e);
    if (!held) passThrough(...pointer);
  });
  canvas.addEventListener('contextmenu',e=>{e.preventDefault(); api.menu();});
  canvas.addEventListener('pointerdown', e=>{
    if (e.button!==0 || held) return;
    held = true;
    canvas.setPointerCapture(e.pointerId);
    const [x,y] = coordinates(e);
    petting = onHead(x,y);
    if (petting) pat(now());
    else if (x>=82 && x<=181 && y>=470 && y<=567 && paper.canStart(now())) play();
    else api.drag(true);
  });
  function release() {
    if (!held) return;
    held = false;
    petting = false;
    api.drag(false);
    wake();
  }
  for (const event of ['pointerup','pointercancel','lostpointercapture']) canvas.addEventListener(event,release);
  api.listen(receive);
}

async function verify() {
  await loadPaper();
  const opaque = (x,y)=>ctx.getImageData(x,y,1,1).data[3]>100;
  if (!opaque(455,190) || !opaque(440,660) || opaque(1,1)) throw Error('坐姿或透明背景渲染失败');
  driver.reset(0);
  driver.key(65,true,0); driver.key(80,true,0);
  for (let i=1;i<10;i++) driver.frame(i/60);
  paint(0.17);
  if (last.lights.length !== 2 || last.motion.leftDown < 0.9 || last.motion.rightDown < 0.9)
    throw Error('双爪按键自检失败');
  driver.reset(1);
  driver.mouse(16,-9,true,1);
  for (let i=1;i<=25;i++) driver.frame(1+i/60);
  paint(1.45);
  if (last.motion.mouseLeanWeight<0.8 || !opaque(118,638)) throw Error('鼠标动作检查失败');
  driver.pet(2); paint(2.12);
  paper.start(3);
  for (const delta of [0,0.1,1.7,3.3,5.5,7.3,7.5]) paint(3+delta);
}

async function boot() {
  settings = await api.settings();
  paper = new Paper(settings.manifest);
  await Promise.all(['torso','props','deck'].map(async name=>{
    assets[name] = await image('Rig/'+name+'.png',840,752);
  }));
  paint(now());
  if (settings.check) await verify();
  else { bind(); wake(); }
  api.ready();
}
boot().catch(fail);
