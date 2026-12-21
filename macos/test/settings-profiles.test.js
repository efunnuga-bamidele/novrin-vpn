'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const settings = require('../src/core/settings');
const status = require('../src/core/status');
const { ProfileStore } = require('../src/core/profiles');
const { PRIV, conf } = require('./fixtures');

const tmp = () => fs.mkdtempSync(path.join(os.tmpdir(), 'novrin-vpn-mac-'));
const xor = b => Buffer.from(b.map(x => x ^ 0x5a));
const crypto = { available: () => true, encrypt: s => xor(Buffer.from(s)), decrypt: b => xor(b).toString() };

test('settings: defaults (reconnect last on), cleaning, 0600', () => {
  const d = tmp(); const f = path.join(d, 'settings.json');
  assert.deepEqual(settings.load(f), { reconnectLast: true, colourStyle: 'novrin', openAtLogin: false, lastProfile: '' });
  settings.save(f, { reconnectLast: false, colourStyle: 'ember', lastProfile: '../x', junk: 1 });
  assert.deepEqual(settings.load(f), { reconnectLast: false, colourStyle: 'ember', openAtLogin: false, lastProfile: '' });
  assert.equal(fs.statSync(f).mode & 0o777, 0o600);
  fs.writeFileSync(f, '{bad'); assert.equal(settings.load(f).reconnectLast, true);
  fs.rmSync(d, { recursive: true });
});
test('pickProfile: the last one when reconnecting, else the first', () => {
  assert.equal(settings.pickProfile(['a', 'b'], { reconnectLast: true, lastProfile: 'b' }), 'b');
  assert.equal(settings.pickProfile(['a', 'b'], { reconnectLast: false, lastProfile: 'b' }), 'a');
  assert.equal(settings.pickProfile(['a'], { reconnectLast: true, lastProfile: 'gone' }), 'a');
  assert.equal(settings.pickProfile([], { reconnectLast: true, lastProfile: '' }), '');
});
test('profiles: stored encrypted, 0600 in a 0700 folder, no key in the index', () => {
  const d = path.join(tmp(), 'profiles'); const s = new ProfileStore(d, crypto);
  assert.deepEqual(s.add('home', conf()), { name: 'home', endpoint: 'home.duckdns.org:51820' });
  assert.deepEqual(s.list(), [{ name: 'home', endpoint: 'home.duckdns.org:51820' }]);
  assert.equal(fs.statSync(d).mode & 0o777, 0o700);
  assert.equal(fs.statSync(path.join(d, 'home.conf.enc')).mode & 0o777, 0o600);
  for (const f of fs.readdirSync(d)) assert.ok(!fs.readFileSync(path.join(d, f), 'latin1').includes(PRIV), f);
  assert.equal(s.read('home').interface.privateKey, PRIV);
  assert.throws(() => s.add('home', conf()), /already exists/);
  assert.throws(() => s.add('../x', conf()));
  assert.throws(() => s.add('bad', 'nope'));
  s.remove('home'); assert.deepEqual(s.list(), []);
  assert.throws(() => new ProfileStore(d, { ...crypto, available: () => false }).add('x', conf()), /Keychain/);
});
test('profile names from file names', () => {
  assert.equal(ProfileStore.nameFrom('/x/My Home.conf'), 'My_Home');
  assert.equal(ProfileStore.nameFrom('/x/.conf'), 'profile');
});
test('status: connected only while the tunnel interface is there', () => {
  const d = tmp();
  fs.writeFileSync(path.join(d, 'state'), 'iface=utun7\nprofile=home\nserver=home.duckdns.org:51820\nsince=100\nhostroute=203.0.113.7\n');
  fs.writeFileSync(path.join(d, 'stats'), 'handshake=150\nrx=2048\ntx=10\n');
  fs.writeFileSync(path.join(d, 'killswitch'), 'state=loaded\n');
  const s = status.read(d, i => i === 'utun7');
  assert.deepEqual(s, { state: 'connected', profile: 'home', server: 'home.duckdns.org:51820', iface: 'utun7', since: 100, handshake: 150, rx: 2048, tx: 10, killswitch: 'on', dnsSaved: false });
  const support = tmp();
  assert.equal(status.read(d, () => false, support).dnsSaved, false);
  fs.writeFileSync(path.join(support, 'dns.saved'), 'Wi-Fi\tEmpty\n');
  assert.equal(status.read(d, () => false, support).dnsSaved, true, "the helper's saved DNS servers are still to be put back");
  fs.rmSync(support, { recursive: true });
  assert.equal(status.read(d, () => false).state, 'disconnected');
  assert.equal(status.bytes(2048), '2.0 KB');
  assert.equal(status.ago(90, 100), '10 s ago');
  fs.rmSync(d, { recursive: true });
});

test('status: a kill switch that failed at boot is reported with its reason, never as off', () => {
  const d = fs.mkdtempSync(path.join(os.tmpdir(), 'nvpn-ks-'));
  const read = text => { fs.writeFileSync(path.join(d, 'killswitch'), text); return status.read(d, () => false); };
  for (const reason of ['pf-disabled', 'no-anchor', 'not-loaded']) {
    const s = read(`state=failed\nreason=${reason}\n`);
    assert.deepEqual([s.killswitch, s.reason], ['failed', reason]);
  }
  for (const text of ['state=failed\nreason=<b>other</b>\n', 'state=failed\n']) assert.equal(read(text).reason, 'unknown');
  assert.equal(read('state=off\n').killswitch, 'off');
  assert.equal(read('state=loaded\n').killswitch, 'on');
  fs.rmSync(d, { recursive: true, force: true });
});
