'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const pf = require('../src/core/pf');

test('the kill switch passes loopback, DHCP, LAN and the server, then blocks the rest', () => {
  const r = pf.rules([{ ip: '203.0.113.7', port: 51820 }, { ip: '2001:db8::1', port: 51820 }, { ip: '203.0.113.7', port: 51820 }]).split('\n');
  assert.ok(r.includes('pass quick on lo0 all'));
  assert.ok(r.includes('pass out quick inet proto udp from any port 68 to any port 67'));
  assert.ok(r.some(l => l.startsWith('pass out quick inet from any to { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16')));
  assert.equal(r.filter(l => l === 'pass out quick inet proto udp from any to 203.0.113.7 port 51820').length, 1);
  assert.ok(r.includes('pass out quick inet6 proto udp from any to 2001:db8::1 port 51820'));
  const mark = r.indexOf(pf.SESSION_MARK);
  assert.ok(mark > 0);
  assert.deepEqual(r.slice(mark + 1, mark + 3), ['block drop out quick all', 'block drop in quick all']);
});
test('every rule line is one the helper accepts', () => {
  const re = /^(pass|block) [A-Za-z0-9 ._:/{},-]+$/;
  for (const l of pf.rules([{ ip: '198.51.100.1', port: 1 }]).split('\n')) assert.ok(l === '' || l.startsWith('#') || re.test(l), l);
});
test('bad endpoints are refused', () => {
  assert.throws(() => pf.rules([{ ip: 'host', port: 1 }]));
  assert.throws(() => pf.rules([{ ip: '1.2.3.4', port: 0 }]));
});
test('anchor and session rule', () => {
  assert.equal(pf.ANCHOR, 'com.apple/org.novrin.vpn');
  assert.deepEqual(pf.sessionRules('utun5'), ['pass quick on utun5 all']);
});
