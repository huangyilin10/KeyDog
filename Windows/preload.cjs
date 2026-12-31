'use strict';
const { contextBridge, ipcRenderer } = require('electron');
contextBridge.exposeInMainWorld('dog', {
  settings: () => ipcRenderer.invoke('settings'),
  listen: callback => ipcRenderer.on('frame-input', (_, message) => callback(message)),
  ready: () => ipcRenderer.send('ready'),
  error: reason => ipcRenderer.send('failed', String(reason).slice(0, 220)),
  pass: value => ipcRenderer.send('pass', Boolean(value)),
  drag: active => ipcRenderer.send('drag', Boolean(active)),
  menu: () => ipcRenderer.send('menu')
});
