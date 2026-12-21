'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const A = require('../src/core/appstate');
const V = require('../src/renderer/view');

const OFF = { state: 'disconnected', profile: '', server: '', iface: '', since: null, handshake: null, rx: null, tx: null, killswitch: 'off' };
const UP = { state: 'connected', profile: 'home', server: 'home.duckdns.org:51820', iface: 'utun5', since: 900, handshake: 990, rx: 2048, tx: 10, killswitch: 'on' };
const PROFILES = [{ name: 'home', endpoint: 'home.duckdns.org:51820' }, { name: 'work', endpoint: '[2001:db8::1]:51820' }];
const SETTINGS = { reconnectLast: true, colourStyle: 'violet', openAtLogin: false, lastProfile: 'work' };
// The state as main sends it.
const state = o => A.view({ status: OFF, profiles: PROFILES, settings: SETTINGS, now: 1000, ...o });

test('host: drops the port, unwraps an IPv6 host', () => {
  assert.equal(V.host('home.duckdns.org:51820'), 'home.duckdns.org');
  assert.equal(V.host('[2001:db8::1]:51820'), '2001:db8::1');
  assert.equal(V.host('203.0.113.9'), '203.0.113.9');
  assert.equal(V.host(''), '');
  assert.equal(V.host(undefined), '');
});

test('elapsed: mm:ss, then h:mm:ss from an hour, never negative, empty without a start', () => {
  assert.equal(V.elapsed(1000, 1000), '00:00');
  assert.equal(V.elapsed(1000, 1065.9), '01:05');
  assert.equal(V.elapsed(1000, 1000 + 3599), '59:59');
  assert.equal(V.elapsed(1000, 1000 + 3600 + 62), '1:01:02');
  assert.equal(V.elapsed(1000, 990), '00:00');
  assert.equal(V.elapsed(null, 1000), '');
});

test('hero: off with profiles says which profile Connect uses', () => {
  const h = V.hero(state(), 1000);
  assert.deepEqual(h, { mode: 'off', overline: 'Off', headline: 'Not connected', subline: 'Profile: work', detail: '' });
});

test('hero: no profiles says how to add the server', () => {
  const h = V.hero(state({ profiles: [] }), 1000);
  assert.equal(h.headline, 'No server added yet');
  assert.match(h.subline, /import the \.conf file/);
});

test('hero: connecting names the exit and the password prompt', () => {
  const h = V.hero(state({ busy: 'connect', target: 'home' }), 1000);
  assert.equal(h.mode, 'connecting'); assert.equal(h.overline, 'Connecting');
  assert.equal(h.headline, 'Connecting…');
  assert.equal(h.subline, 'Exit: home.duckdns.org');
  assert.match(h.detail, /password/);
});

test('hero: connected shows the profile, the exit host and the time connected', () => {
  const h = V.hero(state({ status: UP }), 1000);
  assert.deepEqual(h, { mode: 'connected', overline: 'Connected', headline: 'Connected · home',
    subline: 'Exit: home.duckdns.org', detail: 'WireGuard · connected for 01:40' });
});

test('hero: off with the kill switch on says the internet is blocked', () => {
  const h = V.hero(state({ status: { ...OFF, killswitch: 'on' } }), 1000);
  assert.equal(h.detail, 'The kill switch is blocking the internet until the VPN connects.');
});

test('action: Connect needs a profile and no change under way; Disconnect while connected', () => {
  assert.deepEqual(V.action(state()), { mode: 'idle', label: 'Connect', action: 'connect', disabled: false, repair: null });
  assert.equal(V.action(state({ profiles: [] })).disabled, true);
  assert.equal(V.action(state({ busy: 'killswitch' })).disabled, true);
  assert.deepEqual(V.action(state({ busy: 'connect', target: 'home' })), { mode: 'connecting', label: 'Connecting…', action: '', disabled: true, repair: null });
  assert.deepEqual(V.action(state({ status: UP })), { mode: 'connected', label: 'Disconnect', action: 'disconnect', disabled: false, repair: null });
  assert.deepEqual(V.action(state({ status: UP, busy: 'disconnect' })), { mode: 'connected', label: 'Disconnecting…', action: 'disconnect', disabled: true, repair: null });
});
test('action: "Restore network settings" while off with saved DNS servers, never while connected', () => {
  const saved = s => ({ ...s, dnsSaved: true });
  assert.deepEqual(V.action(state({ status: saved(OFF) })).repair, { label: 'Restore network settings', action: 'repair', disabled: false });
  assert.deepEqual(V.action(state({ status: saved(OFF), busy: 'repair' })).repair, { label: 'Restoring…', action: 'repair', disabled: true });
  assert.equal(V.action(state({ status: saved(UP) })).repair, null);
  assert.equal(V.action(state()).repair, null);
});

test('tiles: profile count, kill switch, last profile', () => {
  const t = V.tiles(state());
  assert.equal(t.profiles.status, '2 profiles');
  assert.equal(V.tiles(state({ profiles: [PROFILES[0]] })).profiles.status, '1 profile');
  assert.equal(V.tiles(state({ profiles: [] })).profiles.status, 'None yet');
  assert.deepEqual(t.killswitch, { on: false, disabled: false, status: 'Blocks the internet if the tunnel drops', kind: 'off' });
  assert.equal(V.tiles(state({ status: { ...OFF, killswitch: 'on' } })).killswitch.status, 'Blocking the internet');
  assert.equal(V.tiles(state({ status: UP })).killswitch.status, 'Blocks the internet if the tunnel drops');
  assert.equal(V.tiles(state({ busy: 'killswitch' })).killswitch.disabled, true);
  assert.deepEqual(t.reconnect, { on: true, status: 'Last: work', kind: '' });
  assert.equal(V.tiles(state({ settings: { ...SETTINGS, lastProfile: '' } })).reconnect.status, 'Nothing yet');
});

test('tiles: the server tile shows the handshake and the bytes only while connected', () => {
  assert.deepEqual(V.tiles(state()).server, { status: 'Not connected', kind: 'off', rows: [] });
  const s = V.tiles(state({ status: UP })).server;
  assert.equal(s.status, 'home.duckdns.org'); assert.equal(s.kind, 'ok');
  assert.deepEqual(s.rows, [['Handshake', '10 s ago'], ['Received', '2.0 KB'], ['Sent', '10 B']]);
});

test('compact: dot, line and the line under it per state', () => {
  assert.deepEqual(V.compact(state(), 1000), { dot: 'off', line: 'Not connected', sub: 'Profile: work', detail: '', hint: '' });
  assert.deepEqual(V.compact(state({ status: UP }), 1000),
    { dot: 'ok', line: 'Connected', sub: 'home · exit home.duckdns.org', detail: 'WireGuard · 01:40', hint: '' });
  assert.equal(V.compact(state({ busy: 'connect', target: 'home' }), 1000).dot, 'connecting');
  assert.equal(V.compact(state({ status: { ...OFF, killswitch: 'on' } }), 1000).dot, 'attn');
  assert.equal(V.compact(state({ profiles: [] }), 1000).hint, 'Open Novrin VPN to import a profile.');
});

test('profileRows: the connected profile cannot be removed; Connect only while off', () => {
  assert.deepEqual(V.profileRows(state()), [
    { name: 'home', host: 'home.duckdns.org', current: false, canConnect: true, canRemove: true },
    { name: 'work', host: '2001:db8::1', current: false, canConnect: true, canRemove: true }]);
  const up = V.profileRows(state({ status: UP }));
  assert.deepEqual(up.map(r => [r.current, r.canConnect, r.canRemove]), [[true, false, false], [false, false, true]]);
});

test('tone, isConf, viewKind and styleOf', () => {
  assert.equal(V.tone({ ok: false, cancelled: false }), 'attn');
  assert.equal(V.tone({ ok: false, cancelled: true }), 'calm');
  assert.equal(V.tone({ ok: true }), 'calm');
  assert.equal(V.isConf('home.conf'), true); assert.equal(V.isConf('HOME.CONF'), true);
  assert.equal(V.isConf('home.conf.txt'), false); assert.equal(V.isConf(''), false);
  assert.equal(V.viewKind('?view=popover'), 'popover');
  assert.equal(V.viewKind('?view=main'), 'main'); assert.equal(V.viewKind(''), 'main');
  assert.equal(V.styleOf({ colourStyle: 'ember' }), 'ember');
  assert.equal(V.styleOf({ colourStyle: 'pink' }), 'novrin');
  assert.deepEqual(V.STYLES, require('../src/core/settings').STYLES);
});

const WHY = {
  'pf-disabled': "the Mac's firewall (pf) is turned off. Another app may have turned it off.",
  'no-anchor': "the Mac's firewall isn't using Apple's rules. Another app may have replaced them.",
  'not-loaded': "the Mac's firewall refused the rules.",
  unknown: 'the reason is unknown.',
};
const failedKs = (reason, o) => state({ status: { ...OFF, killswitch: 'failed', reason }, ...o });

test('kill switch failed at boot: the tile stays on, warns and offers a retry', () => {
  for (const [reason, why] of Object.entries(WHY)) {
    assert.deepEqual(V.tiles(failedKs(reason)).killswitch, { on: true, disabled: false, status: `Kill switch NOT in force: ${why}`,
      kind: 'attn', retry: { label: 'Try again', action: 'killswitch', args: { on: true }, disabled: false } });
  }
  assert.equal(V.tiles(failedKs('no-anchor', { busy: 'killswitch' })).killswitch.retry.disabled, true);
  assert.equal(V.tiles(state()).killswitch.retry, undefined);
});

test('kill switch failed at boot: the popover warns, and nothing says it is blocking', () => {
  const v = failedKs('not-loaded');
  const c = V.compact(v, 1000);
  assert.deepEqual([c.dot, c.hint], ['attn', `Kill switch NOT in force: ${WHY['not-loaded']}`]);
  assert.equal(V.hero(v, 1000).detail, '');
  const up = V.compact(state({ status: { ...UP, killswitch: 'failed', reason: 'pf-disabled' } }), 1000);
  assert.deepEqual([up.dot, up.hint], ['attn', `Kill switch NOT in force: ${WHY['pf-disabled']}`]);
});

