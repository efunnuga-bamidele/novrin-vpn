'use strict';
// The kill switch's pf rules, loaded by the helper into the anchor com.apple/100.org.novrin.vpn (macOS's
// own /etc/pf.conf evaluates every anchor under com.apple/, in name order, so /etc/pf.conf is never
// edited; "100." sorts it before Apple's own numbered anchors, such as 200.AirDrop and 250.ApplicationFirewall).
// Earlier versions used com.apple/org.novrin.vpn: the helper flushes that one too.
// Allowed: loopback, DHCP and the LAN, but no DNS outside the tunnel: a query to the router would
// say where you go while the VPN is down. At the "session" line the helper adds, while it connects,
// the server's address on its port and the tunnel interface. To find a server by name it resolves it
// itself, as root: for just that moment the session line also calls the "resolve" sub-anchor, whose
// rule lets root's DNS out to the Mac's own resolvers only (macOS's resolver, mDNSResponder, is not
// root, so no app's lookup passes). Everything else is dropped.
const { isIP } = require('./conf');

const ANCHOR = 'com.apple/100.org.novrin.vpn';
const SESSION_MARK = '# session rules (the tunnel), added by the helper';
const LAN4 = ['10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16', '169.254.0.0/16', '224.0.0.0/4', '255.255.255.255/32'];
const LAN6 = ['fe80::/10', 'fc00::/7', 'ff00::/8'];
const DNS_BLOCK = 'block drop out quick proto { udp tcp } from any to any port 53';
// Root's DNS to any address: a fallback no longer used, never loaded by the helper.
const RESOLVE_RULE = 'pass out quick proto { udp tcp } from any to any port 53 user root';

function rules() {
  return [
    '# Novrin VPN kill switch, written by Novrin VPN. Removed when the kill switch is turned off.',
    'pass quick on lo0 all',
    'pass out quick inet proto udp from any port 68 to any port 67',
    'pass in quick inet proto udp from any port 67 to any port 68',
    'pass out quick inet6 proto udp from any port 546 to any port 547',
    'pass in quick inet6 proto udp from any port 547 to any port 546',
    SESSION_MARK,
    DNS_BLOCK,
    `pass out quick inet from any to { ${LAN4.join(', ')} }`,
    `pass in quick inet from { ${LAN4.join(', ')} } to any`,
    `pass out quick inet6 from any to { ${LAN6.join(', ')} }`,
    `pass in quick inet6 from { ${LAN6.join(', ')} } to any`,
    'block drop out quick all',
    'block drop in quick all',
  ].join('\n') + '\n';
}

// What the helper inserts at the session line (kept in step with session_rules in novrin-vpn-helper):
// the call to the "resolve" sub-anchor while it looks a name up, each server address, then the tunnel
// interface once there is one.
function sessionRules(iface, endpoints = [], resolving = false) {
  const out = resolving ? ['anchor "resolve"'] : [];
  for (const e of endpoints) {
    const family = isIP(e.ip);
    if (!family || !Number.isInteger(e.port) || e.port < 1 || e.port > 65535) throw new Error('A server address the kill switch cannot take.');
    out.push(`pass out quick ${family === 4 ? 'inet' : 'inet6'} proto udp from any to ${e.ip} port ${e.port}`);
  }
  if (iface) out.push(`pass quick on ${iface} all`);
  return out;
}

module.exports = { ANCHOR, SESSION_MARK, LAN4, LAN6, DNS_BLOCK, RESOLVE_RULE, rules, sessionRules };
