'use strict';
// A WireGuard .conf from Novrin Server: read, checked, and turned into what `wg setconf` takes.
// No function here returns or throws text holding a key: errors name the line's key, never its value.
const net = require('node:net');

const NAME_RE = /^[A-Za-z0-9_][A-Za-z0-9_.-]{0,47}$/;
const HOST_RE = /^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$/;
const KEY_RE = /^[A-Za-z0-9+/]{42}[AEIMQUYcgkosw480]=$/;
const MAX_SIZE = 65536;
// wg-quick keys that only run shell commands or set Linux-only options: read and left out.
const IGNORED_INTERFACE = new Set(['table', 'preup', 'postup', 'predown', 'postdown', 'saveconfig', 'fwmark']);

class ConfError extends Error {}

// Any WireGuard key in text becomes [hidden].
function redact(text) {
  return String(text).replace(/[A-Za-z0-9+/]{42,43}=/g, '[hidden]');
}

function cidr(value) {  // "10.0.0.2/32" -> { ip, prefix, family } or null
  const m = /^([^/]+)(?:\/(\d{1,3}))?$/.exec(value);
  if (!m) return null;
  const family = net.isIP(m[1]);
  if (!family) return null;
  const max = family === 4 ? 32 : 128;
  const prefix = m[2] === undefined ? max : Number(m[2]);
  if (prefix > max || (m[2] !== undefined && /^0\d/.test(m[2]))) return null;
  return { ip: m[1], prefix, family, text: `${m[1]}/${prefix}` };
}

function endpoint(value) {  // "host:port" or "[v6]:port" -> { host, port, family } (family 0: a name)
  const m = /^(\[([0-9A-Fa-f:.]+)\]|([^:\[\]]+)):([1-9]\d{0,4})$/.exec(value);
  if (!m || Number(m[4]) > 65535) return null;
  const host = m[2] || m[3];
  const family = net.isIP(host);
  if (m[2] && family !== 6) return null;
  if (!family && !HOST_RE.test(host)) return null;
  return { host, port: Number(m[4]), family };
}

function list(value) { return value.split(',').map(s => s.trim()).filter(Boolean); }

// text -> { interface: { privateKey, addresses, dns, mtu, listenPort }, peers: [...] }
function parseConf(text) {
  if (typeof text !== 'string' || Buffer.byteLength(text) > MAX_SIZE) throw new ConfError('This file is too large to be a WireGuard file.');
  const iface = { privateKey: '', addresses: [], dns: [], mtu: 0, listenPort: 0 };
  const peers = [];
  let section = null, interfaces = 0;
  for (const [n, raw] of text.split(/\r?\n/).entries()) {
    const line = raw.replace(/[#;].*$/, '').trim();
    if (!line) continue;
    if (/^\[.*\]$/.test(line)) {
      section = line.slice(1, -1).trim().toLowerCase();
      if (section === 'interface') interfaces += 1;
      else if (section === 'peer') peers.push({ publicKey: '', presharedKey: '', allowedIPs: [], endpoint: null, keepalive: 0 });
      else throw new ConfError(`Line ${n + 1}: unknown section.`);
      continue;
    }
    const eq = line.indexOf('=');
    if (eq < 1 || !section) throw new ConfError(`Line ${n + 1} is not a "Key = value" line of a section.`);
    const key = line.slice(0, eq).trim().toLowerCase();
    const value = line.slice(eq + 1).trim();
    const bad = what => new ConfError(`Line ${n + 1}: ${what} is not valid.`);
    if (section === 'interface') {
      if (key === 'privatekey') { if (!KEY_RE.test(value)) throw bad('PrivateKey'); iface.privateKey = value; }
      else if (key === 'address') for (const a of list(value)) { const c = cidr(a); if (!c) throw bad('Address'); iface.addresses.push(c.text); }
      else if (key === 'dns') for (const d of list(value)) { if (!net.isIP(d)) throw bad('DNS (only addresses are used)'); iface.dns.push(d); }
      else if (key === 'mtu') { const v = Number(value); if (!/^\d+$/.test(value) || v < 1280 || v > 9000) throw bad('MTU'); iface.mtu = v; }
      else if (key === 'listenport') { const v = Number(value); if (!/^\d+$/.test(value) || v < 1 || v > 65535) throw bad('ListenPort'); iface.listenPort = v; }
      else if (!IGNORED_INTERFACE.has(key)) throw new ConfError(`Line ${n + 1}: unknown setting.`);
    } else {
      const peer = peers[peers.length - 1];
      if (key === 'publickey') { if (!KEY_RE.test(value)) throw bad('PublicKey'); peer.publicKey = value; }
      else if (key === 'presharedkey') { if (!KEY_RE.test(value)) throw bad('PresharedKey'); peer.presharedKey = value; }
      else if (key === 'allowedips') for (const a of list(value)) { const c = cidr(a); if (!c) throw bad('AllowedIPs'); peer.allowedIPs.push(c.text); }
      else if (key === 'endpoint') { const e = endpoint(value); if (!e) throw bad('Endpoint'); peer.endpoint = e; }
      else if (key === 'persistentkeepalive') { const v = Number(value); if (!/^\d+$/.test(value) || v > 65535) throw bad('PersistentKeepalive'); peer.keepalive = v; }
      else throw new ConfError(`Line ${n + 1}: unknown setting.`);
    }
  }
  if (interfaces !== 1 || !iface.privateKey || !peers.length || !peers.some(p => p.endpoint)) {
    throw new ConfError('This is not a WireGuard file. Use the file Novrin Server made: it has an [Interface] section with a PrivateKey and a [Peer] section with an Endpoint.');
  }
  if (!iface.addresses.length) throw new ConfError('The file has no Address for this device.');
  for (const p of peers) {
    if (!p.publicKey) throw new ConfError('A [Peer] has no PublicKey.');
    // As on Linux: a full tunnel for IPv4 takes IPv6 too, so IPv6 cannot go around it.
    if (p.allowedIPs.includes('0.0.0.0/0') && !p.allowedIPs.includes('::/0')) p.allowedIPs.push('::/0');
  }
  return { interface: iface, peers };
}

function endpointText(e) { return e.family === 6 ? `[${e.host}]:${e.port}` : `${e.host}:${e.port}`; }

// The first peer's server, "host:port", for the profile list: never a key.
function summary(conf) {
  const p = conf.peers.find(x => x.endpoint);
  return { endpoint: endpointText(p.endpoint), addresses: conf.interface.addresses.slice(), dns: conf.interface.dns.slice() };
}

// The routes the helper adds: 0.0.0.0/0 and ::/0 as two halves each (the original default route
// stays for the endpoint), everything else as it is.
function routes(conf) {
  const out = [];
  let full4 = false, full6 = false;
  for (const p of conf.peers) for (const a of p.allowedIPs) {
    if (a === '0.0.0.0/0') { full4 = true; out.push('0.0.0.0/1', '128.0.0.0/1'); }
    else if (a === '::/0') { full6 = true; out.push('::/1', '8000::/1'); }
    else out.push(a);
  }
  return { routes: [...new Set(out)], full4, full6 };
}

// The `wg setconf` file: keys and peers only. resolved maps an endpoint host name to its address.
function setconfText(conf, resolved = {}) {
  const lines = ['[Interface]', `PrivateKey = ${conf.interface.privateKey}`];
  if (conf.interface.listenPort) lines.push(`ListenPort = ${conf.interface.listenPort}`);
  for (const p of conf.peers) {
    lines.push('', '[Peer]', `PublicKey = ${p.publicKey}`);
    if (p.presharedKey) lines.push(`PresharedKey = ${p.presharedKey}`);
    if (p.allowedIPs.length) lines.push(`AllowedIPs = ${p.allowedIPs.join(', ')}`);
    if (p.endpoint) {
      const host = p.endpoint.family ? p.endpoint.host : resolved[p.endpoint.host];
      if (!host || !net.isIP(host)) throw new ConfError('The server\'s address could not be found. Is the name right, and are you online?');
      lines.push(`Endpoint = ${endpointText({ host, port: p.endpoint.port, family: net.isIP(host) })}`);
    }
    if (p.keepalive) lines.push(`PersistentKeepalive = ${p.keepalive}`);
  }
  return lines.join('\n') + '\n';
}

// The endpoints as addresses ({ ip, port }), for the helper and the kill switch.
function endpointAddresses(conf, resolved = {}) {
  return conf.peers.filter(p => p.endpoint).map(p => ({
    ip: p.endpoint.family ? p.endpoint.host : resolved[p.endpoint.host], port: p.endpoint.port,
  })).filter(e => e.ip && net.isIP(e.ip));
}

module.exports = { NAME_RE, HOST_RE, ConfError, redact, parseConf, summary, routes, setconfText, endpointAddresses, endpointText, cidr };
