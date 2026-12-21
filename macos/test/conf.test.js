'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const c = require('../src/core/conf');
const { PRIV, PUB, PSK, conf } = require('./fixtures');

test('a Novrin Server file is read: addresses, DNS, peer, endpoint name', () => {
  const p = c.parseConf(conf());
  assert.deepEqual(p.interface.addresses, ['10.8.0.2/32', 'fd08::2/128']);
  assert.deepEqual(p.interface.dns, ['10.8.0.1']);
  assert.equal(p.peers.length, 1);
  assert.deepEqual(p.peers[0].endpoint, { host: 'home.duckdns.org', port: 51820, family: 0 });
  assert.deepEqual(c.summary(p), { endpoint: 'home.duckdns.org:51820', addresses: ['10.8.0.2/32', 'fd08::2/128'], dns: ['10.8.0.1'] });
});
test('0.0.0.0/0 also takes ::/0, so IPv6 cannot go around the tunnel', () => {
  assert.deepEqual(c.parseConf(conf()).peers[0].allowedIPs, ['0.0.0.0/0', '::/0']);
});
test('routes: each default route as two halves; full-tunnel flags', () => {
  assert.deepEqual(c.routes(c.parseConf(conf())), { routes: ['0.0.0.0/1', '128.0.0.0/1', '::/1', '8000::/1'], full4: true, full6: true });
  const split = c.parseConf(conf().replace('AllowedIPs = 0.0.0.0/0', 'AllowedIPs = 10.8.0.0/24'));
  assert.deepEqual(c.routes(split), { routes: ['10.8.0.0/24'], full4: false, full6: false });
});
test('the setconf file has keys and peers only, with the server name resolved', () => {
  const text = c.setconfText(c.parseConf(conf()), { 'home.duckdns.org': '203.0.113.7' });
  assert.match(text, /Endpoint = 203\.0\.113\.7:51820/);
  assert.match(text, new RegExp(`PrivateKey = ${PRIV}`));
  assert.match(text, new RegExp(`PresharedKey = ${PSK}`));
  assert.doesNotMatch(text, /Address|DNS|PostUp/);
  assert.throws(() => c.setconfText(c.parseConf(conf()), {}), c.ConfError);
  assert.deepEqual(c.endpointAddresses(c.parseConf(conf()), { 'home.duckdns.org': '203.0.113.7' }), [{ ip: '203.0.113.7', port: 51820 }]);
});
test('IPv6 endpoints in brackets', () => {
  const p = c.parseConf(conf().replace('home.duckdns.org:51820', '[2001:db8::1]:51820'));
  assert.equal(c.summary(p).endpoint, '[2001:db8::1]:51820');
  assert.match(c.setconfText(p), /Endpoint = \[2001:db8::1\]:51820/);
});
test('files that are not WireGuard profiles are refused', () => {
  for (const bad of ['', 'hello', conf().replace(/PrivateKey.*\n/, ''), conf().replace(/Endpoint.*\n/, ''),
    conf().replace('51820', '70000'), conf().replace('home.duckdns.org', 'bad host;rm'), conf().replace('10.8.0.2/32', '10.8.0.300/32'),
    conf().replace('[Peer]', '[Other]'), conf('Bogus = 1'), conf().replace('DNS = 10.8.0.1', 'DNS = $(id)'), 'x'.repeat(70000)]) {
    assert.throws(() => c.parseConf(bad), c.ConfError);
  }
});
test('no error message carries a key', () => {
  const bad = conf().replace(`PublicKey = ${PUB}`, `PublicKey = ${PRIV.slice(0, 40)}`);
  try { c.parseConf(bad); assert.fail('should throw'); } catch (e) { assert.doesNotMatch(e.message, /PPPP/); }
  try { c.parseConf(conf().replace(`PrivateKey = ${PRIV}`, `PrivateKey = ${PRIV}x`)); assert.fail('should throw'); } catch (e) { assert.doesNotMatch(e.message, /PPPP/); }
});
test('redact hides keys', () => {
  assert.equal(c.redact(`key ${PRIV} and ${PUB}.`), 'key [hidden] and [hidden].');
});
