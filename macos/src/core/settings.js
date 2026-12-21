'use strict';
// The app's settings (settings.json in the app's data folder, mode 0600). Unknown or invalid values
// fall back to the defaults: "Reconnect to my last profile" is on unless turned off.
const fs = require('node:fs');
const path = require('node:path');
const { NAME_RE } = require('./conf');

const STYLES = ['novrin', 'violet', 'emerald', 'ember'];
const DEFAULTS = Object.freeze({ reconnectLast: true, colourStyle: 'novrin', openAtLogin: false, lastProfile: '' });

function clean(raw) {
  const s = { ...DEFAULTS };
  if (raw && typeof raw === 'object') {
    if (typeof raw.reconnectLast === 'boolean') s.reconnectLast = raw.reconnectLast;
    if (typeof raw.openAtLogin === 'boolean') s.openAtLogin = raw.openAtLogin;
    if (STYLES.includes(raw.colourStyle)) s.colourStyle = raw.colourStyle;
    if (typeof raw.lastProfile === 'string' && NAME_RE.test(raw.lastProfile)) s.lastProfile = raw.lastProfile;
  }
  return s;
}
function load(file) {
  try { return clean(JSON.parse(fs.readFileSync(file, 'utf8'))); } catch { return { ...DEFAULTS }; }
}
function save(file, settings) {
  const s = clean(settings);
  fs.mkdirSync(path.dirname(file), { recursive: true, mode: 0o700 });
  const tmp = `${file}.${process.pid}.tmp`;
  fs.writeFileSync(tmp, JSON.stringify(s, null, 2) + '\n', { mode: 0o600 });
  fs.renameSync(tmp, file);
  return s;
}
// The profile Connect uses: the last one when reconnectLast is on and it still exists, else the first.
function pickProfile(names, settings) {
  if (settings.reconnectLast && names.includes(settings.lastProfile)) return settings.lastProfile;
  return names[0] || '';
}

module.exports = { STYLES, DEFAULTS, clean, load, save, pickProfile };
