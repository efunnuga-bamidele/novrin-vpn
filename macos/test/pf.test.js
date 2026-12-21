'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const pf = require('../src/core/pf');

test('the kill switch passes loopback, DHCP and the LAN, then blocks the rest', () => {
  const r = pf.rules().split('\n');
  assert.ok(r.includes('pass quick on lo0 all'));
  assert.ok(r.includes('pass out quick inet proto udp from any port 68 to any port 67'));
  assert.ok(r.some(l => l.startsWith('pass out quick inet from any to { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16')));
  assert.deepEqual(r.slice(-3), ['block drop out quick all', 'block drop in quick all', '']);
  assert.ok(!r.some(l => /proto udp from any to \S+ port \d+$/.test(l)), 'no server is allowed until the helper connects to it');
});
test('kill switch DNS: no lookup leaves outside the tunnel, not even to the LAN', () => {
  const r = pf.rules().split('\n');
  const mark = r.indexOf(pf.SESSION_MARK), block = r.indexOf(pf.DNS_BLOCK);
  const firstLan = r.findIndex(l => l.startsWith('pass out quick inet from any to {'));
  assert.equal(pf.DNS_BLOCK, 'block drop out quick proto { udp tcp } from any to any port 53');
  assert.ok(mark > 0 && mark < block, 'the tunnel (session rules) comes before the DNS block, so DNS through it passes');
  assert.ok(block < firstLan, 'DNS to the LAN (the router) is blocked before the LAN is allowed');
  assert.ok(!r.includes(pf.RESOLVE_RULE), 'the root DNS exception is never in the saved rules');
  assert.equal(pf.RESOLVE_RULE, 'pass out quick proto { udp tcp } from any to any port 53 user root');
});
test('every rule line is one the helper accepts', () => {
  const re = /^(pass|block) [A-Za-z0-9 ._:/{},-]+$/;
  for (const l of pf.rules().split('\n')) assert.ok(l === '' || l.startsWith('#') || re.test(l), l);
});
test('session rules: each resolved server, then the tunnel; bad endpoints are refused', () => {
  assert.equal(pf.ANCHOR, 'com.apple/100.org.novrin.vpn');
  assert.deepEqual(pf.sessionRules('utun5'), ['pass quick on utun5 all']);
  assert.deepEqual(pf.sessionRules('utun5', [{ ip: '203.0.113.7', port: 51820 }, { ip: '2001:db8::1', port: 1 }]), [
    'pass out quick inet proto udp from any to 203.0.113.7 port 51820',
    'pass out quick inet6 proto udp from any to 2001:db8::1 port 1', 'pass quick on utun5 all']);
  assert.deepEqual(pf.sessionRules('', [{ ip: '203.0.113.7', port: 51820 }], true), [
    'anchor "resolve"', 'pass out quick inet proto udp from any to 203.0.113.7 port 51820']);
  assert.deepEqual(pf.sessionRules(undefined), []);
  assert.throws(() => pf.sessionRules('utun5', [{ ip: 'host', port: 1 }]));
  assert.throws(() => pf.sessionRules('utun5', [{ ip: '1.2.3.4', port: 0 }]));
});
