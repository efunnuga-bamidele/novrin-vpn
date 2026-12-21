// The only bridge from the pages to the app: ask for an action, hear about status changes, and get a
// dropped file's path (for importing a profile by drag and drop).
'use strict';
const { contextBridge, ipcRenderer, webUtils } = require('electron');

contextBridge.exposeInMainWorld('vpn', {
  invoke: (action, args) => ipcRenderer.invoke('vpn:invoke', action, args),
  onStatus: cb => ipcRenderer.on('vpn:status', (_e, s) => cb(s)),
  pathForFile: file => webUtils.getPathForFile(file),
});
