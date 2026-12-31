'use strict';
const { app, BrowserWindow, dialog, ipcMain, Menu, nativeImage, powerMonitor, screen, Tray } = require('electron');
const path = require('node:path');
const { Feedback, makeReader } = require('./input.cjs');
const manifest = require('../Resources/Paper/paper-play.json');

const check = process.argv.includes('--self-test');
const widths = [160, 195, 230];
let win, tray, timer, reader, keys, feedback, drag, checkTimeout, menuOpen = false;
let width = widths[0], locked = false, hit = true, done = false, question = false;
const say = payload => { if (win && !win.isDestroyed()) win.webContents.send('frame-input', payload); };
const trusted = e => win && !win.isDestroyed() && e.senderFrame === win.webContents.mainFrame;
const bounds = () => screen.getPrimaryDisplay().workArea;

function finish(problem) {
  if (done) return;
  done = true;
  clearTimeout(checkTimeout);
  clearInterval(timer);
  if (problem) {
    console.error('KeyDog:', problem);
    if (!check) dialog.showErrorBox('KeyDog 启动失败', String(problem));
  } else if (check) console.log('KeyDog renderer OK. No live input was sampled.');
  app.exit(problem ? 1 : 0);
}

function place(w, home = false) {
  const h = Math.round(w * 752 / 840);
  const old = win.getBounds();
  const area = home ? bounds() : screen.getDisplayMatching(old).workArea;
  const right = area.x + area.width, bottom = area.y + area.height;
  const x = home ? right - 18 : old.x + old.width;
  const y = home ? bottom - 12 : old.y + old.height;
  win.setBounds({ width:w, height:h, x:Math.max(area.x,Math.min(x,right)-w), y:Math.max(area.y,Math.min(y,bottom)-h) });
  width = w;
}

function follow() {
  if (locked || menuOpen || question || !win || win.isDestroyed()) return;
  const p = screen.getCursorScreenPoint();
  if (drag) {
    win.setPosition(p.x - drag.x, p.y - drag.y);
    return;
  }
  if (!feedback) return;
  const b = win.getBounds();
  const inside = hit && p.x >= b.x && p.y >= b.y && p.x < b.x+b.width && p.y < b.y+b.height;
  const {edges, move} = feedback.poll(p,inside);
  if (!edges.length && !move) return;
  const area = screen.getDisplayNearestPoint(p).bounds;
  say({edges,move,gaze:[2*(p.x-area.x)/area.width-1,2*(p.y-area.y)/area.height-1]});
}

function schedule() {
  clearInterval(timer);
  timer = null;
  if ((drag || feedback) && !locked) timer = setInterval(follow, 10);
}

function enable(on) {
  feedback = on && reader ? new Feedback(keys,reader) : null;
  say({reset:true});
  schedule();
}

async function ask() {
  if (question || !reader) return;
  question = true;
  try {
    const result = await dialog.showMessageBox({
      type:'question', title:'KeyDog', message:'要让小柴陪你打字和用鼠标吗？',
      detail:'开启后，会读取其他应用中的按键位置和鼠标状态，实时驱动动画。不会读取文档、保存或上传输入。按键会在桌面亮起，输入密码或共享屏幕前请右键暂停。\n\n随时可以右键切换，也可以只摸头、玩纸团。',
      buttons:['开启键鼠互动','暂不开启'], defaultId:1, cancelId:1, noLink:true
    });
    if (win && !win.isDestroyed()) enable(result.response === 0);
  } finally { question = false; }
}

function menu() {
  if (menuOpen || question || !win || win.isDestroyed()) return;
  drag = null;
  schedule();
  menuOpen = true;
  const items = [
    {label: reader ? (feedback ? '暂停键鼠互动' : '开启键鼠互动…') : '键鼠模块不可用', enabled:!!reader,
      click:() => feedback ? enable(false) : ask()},
    {type:'separator'},
    {label:'玩纸团',click:()=>say({action:'paper'})},
    {label:'摸摸头',click:()=>say({action:'pet'})},
    {label:'试看双爪打字',click:()=>say({action:'demo'})},
    {type:'separator'},
    {label:'桌宠大小',submenu:widths.map((w,i)=>({type:'radio',checked:width===w,
        label:['小','中','大'][i],click:()=>place(w)}))},
    {label:'回到屏幕右下角',click:()=>place(width,true)},
    {label:'退出 KeyDog',click:()=>app.quit()}
  ];
  Menu.buildFromTemplate(items).popup({window:win,callback:()=>{
    menuOpen = false;
    if (feedback) feedback.last = null;
  }});
}

async function launch() {
  if (!check && process.platform !== 'win32') throw Error('macOS 请运行仓库根目录的 start-mac.sh。');
  ({supportedKeys:keys} = await import('./motion.mjs'));
  if (process.platform === 'win32') {
    try { reader = makeReader(); }
    catch (error) {
      if (check) throw error;
      dialog.showErrorBox('键鼠模块无法加载','可以先摸头和玩纸团。请在 Windows 目录重新执行 npm ci 并运行 npm run check。');
    }
  }
  const opts = {
    title:'KeyDog', show:false, frame:false, transparent:true, backgroundColor:'#00000000',
    width, height:Math.round(width*752/840), resizable:false, maximizable:false,
    fullscreenable:false, focusable:false, alwaysOnTop:true, skipTaskbar:true, hasShadow:false,
    webPreferences:{preload:path.join(__dirname,'preload.cjs'),nodeIntegration:false,
      sandbox:true,contextIsolation:true,webSecurity:true,devTools:false,backgroundThrottling:false}
  };
  win = new BrowserWindow(opts);
  win.removeMenu();
  const wc = win.webContents;
  wc.setWindowOpenHandler(()=>({action:'deny'}));
  wc.on('will-navigate',e=>e.preventDefault());
  wc.session.setPermissionRequestHandler((_wc,_permission,cb)=>cb(false));
  wc.session.webRequest.onBeforeRequest((details,cb)=>cb({cancel:!details.url.startsWith('file:')}));
  wc.on('render-process-gone',()=>finish('渲染进程已退出。'));
  win.on('closed',()=>{clearInterval(timer); app.quit();});
  ipcMain.handle('settings', e => trusted(e) ? {manifest,check} : null);
  ipcMain.on('failed',(e,error)=>{if(trusted(e)) finish(error || '画面加载失败。');});
  ipcMain.on('pass',(e,pass)=>{
    if (!trusted(e) || drag || check) return;
    hit = !pass;
    win.setIgnoreMouseEvents(pass, {forward:true});
  });
  ipcMain.on('drag',(e,on)=>{
    if (!trusted(e) || check) return;
    const p = screen.getCursorScreenPoint(), b=win.getBounds();
    drag = on ? {x:p.x-b.x,y:p.y-b.y} : null;
    if (!on) place(width);
    if (feedback) feedback.last = null;
    schedule();
  });
  ipcMain.on('menu',e=>{if(trusted(e) && !check) menu();});
  ipcMain.once('ready',e=>{
    if (!trusted(e)) return;
    clearTimeout(checkTimeout);
    if (check) return finish();
    place(width,true);
    win.showInactive();
    const icon = nativeImage.createFromPath(path.join(__dirname,'../Resources/Rig/head.png'));
    tray = new Tray(icon.crop({x:300,y:10,width:320,height:320}).resize({width:32,height:32}));
    tray.setToolTip('KeyDog · 右键打开菜单');
    tray.on('right-click',menu);
    tray.on('click',()=>place(width,true));
    screen.on('display-removed',()=>place(width));
    screen.on('display-metrics-changed',()=>{if (!drag) place(width);});
    powerMonitor.on('lock-screen',()=>{
      locked = true; drag = null; if (feedback) enable(true); schedule();
    });
    powerMonitor.on('unlock-screen',()=>{locked = false; schedule();});
    ask().catch(error=>finish(error.message));
  });
  checkTimeout = setTimeout(()=>finish('桌宠画面加载超时。请检查素材和脚本。'),30000);
  await win.loadFile(path.join(__dirname,'index.html'));
}

app.setName('KeyDog');
if (!check && !app.requestSingleInstanceLock()) app.quit();
else {
  app.on('second-instance',()=>{if (win && !win.isDestroyed()) place(width,true);});
  app.whenReady().then(launch).catch(error=>finish(error.message));
}
