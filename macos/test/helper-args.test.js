'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const h = require('../src/core/helper');

const base = {
  profile: 'home', server: 'home.duckdns.org:51820', confPath: '/Users/a/Library/Application Support/Novrin VPN/run/tunnel.conf', uid: 501,
  addresses: ['10.8.0.2/32'], dns: ['10.8.0.1'], mtu: 0, routes: ['0.0.0.0/1', '128.0.0.0/1'], endpoints: [{ host: '203.0.113.7', port: 51820 }],
};
test('up: every value as its own argument', () => {
  assert.deepEqual(h.upArgs(base), ['up', '--profile', 'home', '--server', 'home.duckdns.org:51820', '--conf', base.confPath, '--uid', '501',
    '--addr', '10.8.0.2/32', '--dns', '10.8.0.1', '--route', '0.0.0.0/1', '--route', '128.0.0.0/1', '--endpoint', '203.0.113.7:51820']);
  assert.ok(h.upArgs({ ...base, mtu: 1380, endpoints: [{ host: '2001:db8::1', port: 1 }] }).includes('[2001:db8::1]:1'));
  assert.ok(h.upArgs({ ...base, endpoints: [{ host: 'home.duckdns.org', port: 51820 }] }).includes('home.duckdns.org:51820'), 'a name: the helper resolves it');
});
test('up: values that could reach a shell are refused', () => {
  for (const bad of [{ profile: "x';id;'" }, { profile: '-rf' }, { server: 'a b:1' }, { confPath: 'relative' }, { confPath: '/a/../etc/passwd' },
    { confPath: '/tmp/$(id)' }, { addresses: ['10.0.0.1/33'] }, { dns: ['`id`'] }, { routes: ['x'] }, { endpoints: [] },
    { endpoints: [{ host: 'bad host;id', port: 1 }] }, { endpoints: [{ host: '-x', port: 1 }] }, { endpoints: [{ host: 'a.b', port: 0 }] }, { mtu: 100 },
    { uid: undefined }, { uid: -1 }, { uid: 1.5 }, { uid: '501;id' }]) {
    assert.throws(() => h.upArgs({ ...base, ...bad }), undefined, JSON.stringify(bad));
  }
});
test('kill switch and down arguments', () => {
  assert.deepEqual(h.killswitchOnArgs('/tmp/r.pf', 501), ['killswitch-on', '--rules', '/tmp/r.pf', '--uid', '501']);
  assert.throws(() => h.killswitchOnArgs('/tmp/r.pf', '0;id'));
  assert.deepEqual(h.killswitchOffArgs(), ['killswitch-off']);
  assert.deepEqual(h.downArgs(), ['down']);
});
test('osascript: quoted for the shell, then for AppleScript, with the admin prompt', () => {
  const s = h.osascript('/Applications/Novrin VPN.app/Contents/Resources/novrin-vpn-helper', ['down']);
  assert.equal(s, `do shell script "'/Applications/Novrin VPN.app/Contents/Resources/novrin-vpn-helper' 'down'" with administrator privileges with prompt "Novrin VPN needs your password to change the network."`);
  assert.equal(h.shellQuote("a'b"), `'a'\\''b'`);
  assert.throws(() => h.osascript('/x/"; do shell script "id', ['down']));
});
test('paths with parentheses ("Novrin VPN (1).app") are taken and quoted', () => {
  const helperPath = '/Applications/Novrin VPN (1).app/Contents/Resources/novrin-vpn-helper';
  assert.ok(h.osascript(helperPath, h.killswitchOnArgs('/Users/a/Novrin VPN (1)/r.pf', 501)).includes(`'${helperPath}' 'killswitch-on' '--rules' '/Users/a/Novrin VPN (1)/r.pf' '--uid' '501'`));
  assert.throws(() => h.osascript('/x/$(id)', ['down']));
});
test('a cancelled password prompt is recognised', () => {
  assert.ok(h.cancelled({ stderr: 'execution error: User canceled. (-128)' }));
  assert.ok(!h.cancelled({ stderr: 'novrin-vpn-helper: pf refused' }));
});
