'use strict';
// What the windows and the tray show, from the helper's records plus what the app is doing right
// now. status.js knows only "connected" or "disconnected"; while the password prompt and the helper
// run, the app itself knows it is connecting.
const { redact, ConfError } = require('./conf');
const { cancelled } = require('./helper');
const { pickProfile } = require('./settings');
const { bytes, ago } = require('./status');

// Why the helper could not put the kill switch in force at boot (status.read()'s reason).
const KS_FAILED = {
  'pf-disabled': "the Mac's firewall (pf) is turned off. Another app may have turned it off.",
  'no-anchor': "the Mac's firewall isn't using Apple's rules. Another app may have replaced them.",
  'not-loaded': "the Mac's firewall refused the rules.",
  unknown: 'the reason is unknown.',
};

// status: status.read(); busy: '' | 'connect' | 'disconnect' | 'killswitch'; target: the profile
// being connected; profiles: [{ name, endpoint }]; settings: settings.load().
function view({ status, busy = '', target = '', profiles = [], settings, message = '', now = Date.now() / 1000 }) {
  const connected = status.state === 'connected';
  const state = connected ? 'connected' : busy === 'connect' ? 'connecting' : 'off';
  const names = profiles.map(p => p.name);
  const server = connected ? status.server : state === 'connecting' ? (profiles.find(p => p.name === target) || {}).endpoint || '' : '';
  return {
    state, busy, message,
    profile: connected ? status.profile : state === 'connecting' ? target : '',
    server,
    since: connected ? status.since : null,
    handshake: connected ? status.handshake : null,
    handshakeText: connected ? ago(status.handshake, now) : '',
    rx: connected ? status.rx : null,
    tx: connected ? status.tx : null,
    rxText: connected ? bytes(status.rx) : '',
    txText: connected ? bytes(status.tx) : '',
    killswitch: status.killswitch,
    killswitchWarning: status.killswitch === 'failed'
      ? `Kill switch NOT in force: ${KS_FAILED[status.reason] || KS_FAILED.unknown}` : '',
    dnsSaved: !!status.dnsSaved,  // DNS servers still to be put back (after a restart or a crash while off)
    profiles: profiles.map(p => ({ name: p.name, endpoint: p.endpoint })),
    connectProfile: pickProfile(names, settings),
    settings: { ...settings },
  };
}

// The menu-bar icon (a file in assets/, without .png) and its tooltip.
function trayLook(v) {
  const ks = v.killswitch === 'on' ? ' Kill switch on.' : v.killswitchWarning ? ` ${v.killswitchWarning}` : '';
  if (v.state === 'connected') return { image: 'trayOnTemplate', tooltip: `Novrin VPN: connected to ${v.profile} (${v.server}).${ks}` };
  if (v.state === 'connecting') return { image: 'trayOffTemplate', tooltip: `Novrin VPN: connecting to ${v.profile}…${ks}` };
  return { image: 'trayOffTemplate', tooltip: `Novrin VPN: off.${ks}` };
}

// The status is read every 2 s while a window is open or a tunnel is up or on its way.
const shouldPoll = ({ windowOpen, state }) => !!windowOpen || state !== 'off';

// A failed action as a sentence for the window: a cancelled password prompt is just "Cancelled.",
// a profile problem is said as it is, anything else is redacted (it may echo a profile's keys).
function actionError(err) {
  if (cancelled(err)) return { message: 'Cancelled.', cancelled: true };
  if (err instanceof ConfError) return { message: err.message, cancelled: false };
  const detail = redact(String((err && (err.stderr || err.message)) || err || '')).trim().split('\n').slice(-3).join(' ');
  return { message: detail ? `That did not work: ${detail}` : 'That did not work.', cancelled: false };
}

module.exports = { view, trayLook, shouldPoll, actionError };
