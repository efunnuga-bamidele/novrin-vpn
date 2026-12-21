// Novrin VPN for Mac: the menu-bar app. A globe in the menu bar (filled while connected), a popover
// under it and a full window. Every network change goes through the root helper behind macOS's own
// password prompt, run from a root-owned copy the same command installs (helper.privilegedCommand);
// the app itself never runs as root.
'use strict';
const { app, BrowserWindow, Tray, Menu, nativeImage, ipcMain, dialog, safeStorage, screen } = require('electron');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFile } = require('node:child_process');
const conf = require('./core/conf');
const helper = require('./core/helper');
const pf = require('./core/pf');
const S = require('./core/settings');
const status = require('./core/status');
const { ProfileStore } = require('./core/profiles');
const A = require('./core/appstate');

const STATUS_DIR = '/var/run/novrin-vpn';
const SUPPORT_DIR = '/Library/Application Support/Novrin VPN';  // the helper's dns.saved
const ASSETS = path.join(__dirname, '..', 'assets');
// The files the privileged command installs as root (packaged: Resources/novrin-vpn-helper and Resources/bin).
const TOOLS = app.isPackaged ? path.join(process.resourcesPath, 'bin') : path.join(__dirname, '..', 'vendor', 'arm64');
const HELPER_SOURCES = {
  'novrin-vpn-helper': app.isPackaged ? path.join(process.resourcesPath, 'novrin-vpn-helper') : path.join(__dirname, '..', 'resources', 'novrin-vpn-helper'),
  wg: path.join(TOOLS, 'wg'), 'wireguard-go': path.join(TOOLS, 'wireguard-go'),
};
let runDir, settingsFile, profiles, settings;
let tray = null, popover = null, mainWin = null, poller = null, trayImage = '';
const now = { status: null, busy: '', target: '', message: '' };

const ifaceUp = name => Object.hasOwn(os.networkInterfaces(), name);
function snapshot() {
  return A.view({ status: now.status, busy: now.busy, target: now.target, message: now.message,
    profiles: profiles.list(), settings: { ...settings, openAtLogin: app.getLoginItemSettings().openAtLogin } });
}
const windows = () => [popover, mainWin].filter(w => w && !w.isDestroyed());
function publish(patch = {}) {
  Object.assign(now, patch);
  const v = snapshot();
  for (const w of windows()) w.webContents.send('vpn:status', v);
  if (tray) {
    const look = A.trayLook(v);
    if (look.image !== trayImage) { tray.setImage(nativeImage.createFromPath(path.join(ASSETS, `${look.image}.png`))); trayImage = look.image; }
    tray.setToolTip(look.tooltip);
  }
  schedule(v.state);
  return v;
}
function refresh() { now.status = status.read(STATUS_DIR, ifaceUp, SUPPORT_DIR); return publish(); }
function schedule(state) {
  const want = A.shouldPoll({ windowOpen: windows().some(w => w.isVisible()), state });
  if (want && !poller) poller = setInterval(refresh, 2000);
  else if (!want && poller) { clearInterval(poller); poller = null; }
}

// --- The helper, as root, after the password prompt -------------------------------------------
function admin(args) {
  return new Promise((resolve, reject) => execFile('/usr/bin/osascript', ['-e', helper.osascript(HELPER_SOURCES, args)], { maxBuffer: 1 << 20 },
    (err, stdout, stderr) => (err ? reject(Object.assign(err, { stderr: `${stderr || ''}` })) : resolve(stdout))));
}
// A private file for the helper to read (mode 0600 in the app's data folder), always removed after.
async function withPrivateFile(name, text, fn) {
  fs.mkdirSync(runDir, { recursive: true, mode: 0o700 });
  const file = path.join(runDir, name);
  try {
    fs.rmSync(file, { force: true });
    fs.writeFileSync(file, text, { mode: 0o600, flag: 'wx' });
    return await fn(file);
  } finally { fs.rmSync(file, { force: true }); }
}
async function busyWith(kind, target, fn) {
  if (now.busy) throw new conf.ConfError('Wait for the last change to finish.');
  publish({ busy: kind, target, message: '' });
  try { return await fn(); } finally { now.busy = ''; now.target = ''; refresh(); }
}

// --- Actions from the windows (every argument checked here) ------------------------------------
const bool = v => { if (typeof v !== 'boolean') throw new Error('expected true or false'); return v; };
const name = v => { if (typeof v !== 'string' || !conf.NAME_RE.test(v)) throw new conf.ConfError('Choose a profile.'); return v; };
const ACTIONS = {
  state: () => ({}),
  async import(args) {
    let file = args && args.path;
    if (file === undefined) {
      const r = await dialog.showOpenDialog({ title: 'Import a WireGuard profile', properties: ['openFile'],
        filters: [{ name: 'WireGuard profile', extensions: ['conf'] }] });
      if (r.canceled || !r.filePaths.length) return { message: '' };
      file = r.filePaths[0];
    }
    if (typeof file !== 'string' || !path.isAbsolute(file)) throw new conf.ConfError('That is not a file.');
    const st = fs.statSync(file);
    if (!st.isFile() || st.size > 65536) throw new conf.ConfError('That is not a WireGuard profile.');
    const p = profiles.add(ProfileStore.nameFrom(file), fs.readFileSync(file, 'utf8'));
    return { message: `Imported ${p.name} (${p.endpoint}).` };
  },
  remove(args) {
    const n = name(args && args.name);
    if (now.status.state === 'connected' && now.status.profile === n) throw new conf.ConfError('Disconnect before removing this profile.');
    profiles.remove(n);
    return { message: `Removed ${n}.` };
  },
  async connect(args) {
    const n = args && args.name ? name(args.name) : S.pickProfile(profiles.list().map(p => p.name), settings);
    if (!n) throw new conf.ConfError('Import a profile first.');
    const c = profiles.read(n);
    return busyWith('connect', n, async () => {
      await withPrivateFile('setconf.conf', conf.setconfText(c), confPath => admin(helper.upArgs({
        profile: n, server: conf.summary(c).endpoint, confPath, uid: process.getuid(), addresses: c.interface.addresses, dns: c.interface.dns,
        mtu: c.interface.mtu, routes: conf.routes(c).routes, endpoints: conf.endpoints(c) })));
      settings = S.save(settingsFile, { ...settings, lastProfile: n });
      return { message: `Connected to ${n}.` };
    });
  },
  disconnect: () => busyWith('disconnect', '', async () => { await admin(helper.downArgs()); return { message: 'Disconnected.' }; }),
  // DNS servers left from a tunnel (a restart or a crash while connected): down puts them back.
  repair: () => busyWith('repair', '', async () => { await admin(helper.downArgs()); return { message: 'Network settings restored.' }; }),
  killswitch(args) {
    const on = bool(args && args.on);
    return busyWith('killswitch', '', async () => {
      if (on) await withPrivateFile('killswitch.rules', pf.rules(), rulesPath => admin(helper.killswitchOnArgs(rulesPath, process.getuid())));
      else await admin(helper.killswitchOffArgs());
      return { message: on ? 'Kill switch on: nothing leaves outside the tunnel.' : 'Kill switch off.' };
    });
  },
  settings(args) {
    const a = args && typeof args === 'object' ? args : {};
    settings = S.save(settingsFile, { ...settings, ...a, lastProfile: settings.lastProfile });
    if (typeof a.openAtLogin === 'boolean') app.setLoginItemSettings({ openAtLogin: a.openAtLogin });
    return { message: '' };
  },
  openWindow: () => { showMain(); return {}; },
  quit: () => { app.quit(); return {}; },
};

// --- Windows and the tray ------------------------------------------------------------------------
function makeWindow(view, opts) {
  const w = new BrowserWindow({ show: false, ...opts,
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, nodeIntegration: false, sandbox: true } });
  w.loadFile(path.join(__dirname, 'renderer', 'index.html'), { query: { view } });
  w.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  w.webContents.on('will-navigate', e => e.preventDefault());
  w.on('show', refresh);
  w.on('hide', () => publish());
  return w;
}
function togglePopover() {
  if (!popover || popover.isDestroyed()) {
    popover = makeWindow('popover', { width: 340, height: 460, frame: false, resizable: false, movable: false,
      minimizable: false, maximizable: false, fullscreenable: false, alwaysOnTop: true, skipTaskbar: true });
    popover.on('blur', () => popover.hide());
  }
  if (popover.isVisible()) { popover.hide(); return; }
  const b = tray.getBounds(), [w] = popover.getSize();
  const area = screen.getDisplayNearestPoint({ x: b.x, y: b.y }).workArea;
  const x = Math.min(Math.max(Math.round(b.x + b.width / 2 - w / 2), area.x + 8), area.x + area.width - w - 8);
  popover.setPosition(x, Math.round(b.y + b.height + 4));
  popover.show(); popover.focus();
}
function showMain() {
  if (popover && !popover.isDestroyed()) popover.hide();
  if (!mainWin || mainWin.isDestroyed()) {
    mainWin = makeWindow('main', { width: 760, height: 560, minWidth: 600, minHeight: 440, title: 'Novrin VPN' });
    mainWin.once('ready-to-show', () => mainWin.show());
    mainWin.on('closed', () => { mainWin = null; if (app.dock) app.dock.hide(); publish(); });
  } else mainWin.show();
  if (app.dock) app.dock.show();
  mainWin.focus();
}
// The tray menu's actions: as from a window, the outcome shown in the next status.
const run = (action, args) => Promise.resolve().then(() => ACTIONS[action](args))
  .then(r => publish({ message: r.message ?? now.message }), e => publish({ message: A.actionError(e).message }));

if (!app.requestSingleInstanceLock()) app.quit();
else {
  app.on('second-instance', () => showMain());
  app.whenReady().then(() => {
    const data = app.getPath('userData');
    runDir = path.join(data, 'run');
    settingsFile = path.join(data, 'settings.json');
    settings = S.load(settingsFile);
    profiles = new ProfileStore(path.join(data, 'profiles'), {
      available: () => safeStorage.isEncryptionAvailable(),
      encrypt: s => safeStorage.encryptString(s),
      decrypt: b => safeStorage.decryptString(b),
    });
    if (app.dock) app.dock.hide();
    Menu.setApplicationMenu(Menu.buildFromTemplate([{ role: 'appMenu' }, { role: 'editMenu' }, { role: 'windowMenu' }]));
    ipcMain.handle('vpn:invoke', async (_e, action, args) => {
      if (!Object.hasOwn(ACTIONS, action)) throw new Error('unknown action');
      try {
        const r = await ACTIONS[action](args);
        if (r.message !== undefined) now.message = r.message;
        return { ok: true, message: now.message, state: refresh() };
      } catch (e) {
        const { message, cancelled } = A.actionError(e);
        return { ok: false, cancelled, message, state: publish({ message }) };
      }
    });
    tray = new Tray(nativeImage.createFromPath(path.join(ASSETS, 'trayOffTemplate.png')));
    trayImage = 'trayOffTemplate';
    tray.on('click', togglePopover);
    tray.on('right-click', () => {
      const v = refresh();
      tray.popUpContextMenu(Menu.buildFromTemplate([
        { label: 'Open Novrin VPN', click: showMain },
        v.state === 'off' ? { label: 'Connect', enabled: !!v.connectProfile && !now.busy, click: () => run('connect') }
          : { label: 'Disconnect', enabled: !now.busy, click: () => run('disconnect') },
        ...(v.state === 'off' && v.dnsSaved ? [{ label: 'Restore network settings', enabled: !now.busy, click: () => run('repair') }] : []),
        { type: 'separator' }, { label: 'Quit Novrin VPN', role: 'quit' }]));
    });
    refresh();
  });
  app.on('window-all-closed', () => {});  // the tray keeps running
}
