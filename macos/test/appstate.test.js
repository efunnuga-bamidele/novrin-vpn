'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const { view, trayLook, shouldPoll, actionError } = require('../src/core/appstate');
const { ConfError } = require('../src/core/conf');
const { PRIV } = require('./fixtures');

const OFF = { state: 'disconnected', profile: '', server: '', iface: '', since: null, handshake: null, rx: null, tx: null, killswitch: 'off' };
const UP = { state: 'connected', profile: 'home', server: 'home.duckdns.org:51820', iface: 'utun5', since: 900, handshake: 990, rx: 2048, tx: 10, killswitch: 'on' };
const PROFILES = [{ name: 'home', endpoint: 'home.duckdns.org:51820' }, { name: 'work', endpoint: '203.0.113.9:51820' }];
const SETTINGS = { reconnectLast: true, colourStyle: 'novrin', openAtLogin: false, lastProfile: 'work' };

test('view: off when nothing is up and nothing is happening', () => {
  const v = view({ status: OFF, profiles: PROFILES, settings: SETTINGS, now: 1000 });
  assert.equal(v.state, 'off');
  assert.equal(v.profile, ''); assert.equal(v.server, ''); assert.equal(v.handshakeText, ''); assert.equal(v.rx, null);
  assert.equal(v.connectProfile, 'work');
  assert.deepEqual(v.profiles, PROFILES);
  assert.equal(v.dnsSaved, false);
  assert.equal(view({ status: { ...OFF, dnsSaved: true }, profiles: PROFILES, settings: SETTINGS }).dnsSaved, true, 'saved DNS servers reach the pages');
});
test('view: connecting while the helper runs, with the target profile and its server', () => {
  const v = view({ status: OFF, busy: 'connect', target: 'home', profiles: PROFILES, settings: SETTINGS, now: 1000 });
  assert.equal(v.state, 'connecting');
  assert.equal(v.profile, 'home'); assert.equal(v.server, 'home.duckdns.org:51820');
  assert.equal(v.busy, 'connect');
});
test('view: connected wins over the connecting flag; numbers and texts from the records', () => {
  const v = view({ status: UP, busy: 'connect', target: 'work', profiles: PROFILES, settings: SETTINGS, now: 1000 });
  assert.equal(v.state, 'connected');
  assert.equal(v.profile, 'home'); assert.equal(v.server, 'home.duckdns.org:51820');
  assert.equal(v.handshake, 990); assert.equal(v.handshakeText, '10 s ago');
  assert.equal(v.rxText, '2.0 KB'); assert.equal(v.txText, '10 B');
  assert.equal(v.killswitch, 'on');
});
test('view: disconnecting or switching the kill switch is not "connecting"', () => {
  assert.equal(view({ status: OFF, busy: 'killswitch', profiles: [], settings: SETTINGS }).state, 'off');
  assert.equal(view({ status: UP, busy: 'disconnect', profiles: [], settings: SETTINGS }).state, 'connected');
});
test('trayLook: the filled icon only when connected; the tooltip says where and the kill switch', () => {
  const up = trayLook(view({ status: UP, profiles: PROFILES, settings: SETTINGS }));
  assert.equal(up.image, 'trayOnTemplate');
  assert.match(up.tooltip, /connected to home \(home\.duckdns\.org:51820\)\. Kill switch on\./);
  const going = trayLook(view({ status: OFF, busy: 'connect', target: 'work', profiles: PROFILES, settings: SETTINGS }));
  assert.equal(going.image, 'trayOffTemplate'); assert.match(going.tooltip, /connecting to work/);
  const off = trayLook(view({ status: OFF, profiles: PROFILES, settings: SETTINGS }));
  assert.equal(off.image, 'trayOffTemplate'); assert.equal(off.tooltip, 'Novrin VPN: off.');
});
test('shouldPoll: while a window is open, connecting or connected', () => {
  assert.equal(shouldPoll({ windowOpen: false, state: 'off' }), false);
  assert.equal(shouldPoll({ windowOpen: true, state: 'off' }), true);
  assert.equal(shouldPoll({ windowOpen: false, state: 'connecting' }), true);
  assert.equal(shouldPoll({ windowOpen: false, state: 'connected' }), true);
});
test('actionError: a cancelled prompt is calm, profile errors as they are, keys never shown', () => {
  assert.deepEqual(actionError({ stderr: 'execution error: User canceled. (-128)' }), { message: 'Cancelled.', cancelled: true });
  assert.deepEqual(actionError(new ConfError('A profile named home already exists.')), { message: 'A profile named home already exists.', cancelled: false });
  const e = actionError(Object.assign(new Error('Command failed'), { stderr: `wg: bad line PrivateKey = ${PRIV}\n` }));
  assert.equal(e.cancelled, false);
  assert.ok(!e.message.includes(PRIV));
  assert.match(e.message, /\[hidden\]/);
});

test('trayLook: a kill switch that failed at boot is warned of in the tooltip', () => {
  const tip = reason => trayLook(view({ status: { ...OFF, killswitch: 'failed', reason }, profiles: PROFILES, settings: SETTINGS })).tooltip;
  assert.equal(tip('pf-disabled'), "Novrin VPN: off. Kill switch NOT in force: the Mac's firewall (pf) is turned off. Another app may have turned it off.");
  assert.equal(tip('no-anchor'), "Novrin VPN: off. Kill switch NOT in force: the Mac's firewall isn't using Apple's rules. Another app may have replaced them.");
  assert.equal(tip('not-loaded'), "Novrin VPN: off. Kill switch NOT in force: the Mac's firewall refused the rules.");
  assert.equal(tip('unknown'), 'Novrin VPN: off. Kill switch NOT in force: the reason is unknown.');
});

