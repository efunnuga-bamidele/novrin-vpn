'use strict';
const PRIV = 'P'.repeat(42) + 'A=';
const PUB = 'Q'.repeat(42) + 'E=';
const PSK = 'R'.repeat(42) + 'I=';
const conf = (extra = '') => `[Interface]
PrivateKey = ${PRIV}
Address = 10.8.0.2/32, fd08::2/128
DNS = 10.8.0.1
PostUp = touch /tmp/should-not-run
${extra}
[Peer]
PublicKey = ${PUB}
PresharedKey = ${PSK}
AllowedIPs = 0.0.0.0/0
Endpoint = home.duckdns.org:51820
PersistentKeepalive = 25
`;
module.exports = { PRIV, PUB, PSK, conf };
