'use strict';
// The helper's records in /var/run/novrin-vpn (root-owned, readable by all): state (the tunnel),
// stats (handshake and transfer, no keys) and killswitch (loaded|off, or failed with a reason: not
// put in force at boot). In supportDir (root-owned,
// readable by all) dns.saved is there while DNS servers the helper set are still to be put back.
const fs = require('node:fs');
const path = require('node:path');

function keyValues(text) {
  const out = {};
  for (const line of String(text).split('\n')) {
    const i = line.indexOf('=');
    if (i > 0) out[line.slice(0, i)] = line.slice(i + 1).trim();
  }
  return out;
}
function readKv(file) { try { return keyValues(fs.readFileSync(file, 'utf8')); } catch { return {}; } }

const KS_REASONS = ['pf-disabled', 'no-anchor', 'not-loaded'];

// ifaceUp(name) -> bool says whether the tunnel's interface still exists.
function read(runDir, ifaceUp, supportDir) {
  const state = readKv(path.join(runDir, 'state'));
  const stats = readKv(path.join(runDir, 'stats'));
  const ks = readKv(path.join(runDir, 'killswitch'));
  const up = /^utun\d{1,3}$/.test(state.iface || '') && ifaceUp(state.iface);
  const num = v => (/^\d+$/.test(v || '') ? Number(v) : null);
  return {
    state: up ? 'connected' : 'disconnected',
    profile: up ? state.profile || '' : '',
    server: up ? state.server || '' : '',
    iface: up ? state.iface : '',
    since: up ? num(state.since) : null,
    handshake: up ? num(stats.handshake) : null,
    rx: up ? num(stats.rx) : null,
    tx: up ? num(stats.tx) : null,
    killswitch: ks.state === 'loaded' ? 'on' : ks.state === 'failed' ? 'failed' : 'off',
    ...(ks.state === 'failed' ? { reason: KS_REASONS.includes(ks.reason) ? ks.reason : 'unknown' } : {}),
    dnsSaved: !!supportDir && fs.existsSync(path.join(supportDir, 'dns.saved')),
  };
}
function bytes(n) {
  if (n === null || n === undefined) return '';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  let i = 0, v = n;
  while (v >= 1024 && i < units.length - 1) { v /= 1024; i += 1; }
  return `${i ? v.toFixed(1) : v} ${units[i]}`;
}
function ago(ts, now = Date.now() / 1000) {
  if (!ts) return 'Not yet';
  const s = Math.max(0, Math.floor(now - ts));
  if (s < 60) return `${s} s ago`;
  if (s < 3600) return `${Math.floor(s / 60)} min ago`;
  return `${Math.floor(s / 3600)} h ago`;
}

module.exports = { keyValues, read, bytes, ago };
