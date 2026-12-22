'use strict';
// The root helper, run as this (non-root) user with NOVRIN_VPN_TEST_ROOT: every path is in a
// temporary folder and ifconfig, route, networksetup, pfctl, launchctl, dig, wg and wireguard-go are
// stand-ins that only log. Nothing here changes this Mac's network, pf or DNS. The helper runs from
// where the app installs it (Library/Application Support/Novrin VPN/bin), next to its wg and wireguard-go.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn, spawnSync } = require('node:child_process');
const pf = require('./reference/pf');
const { PRIV, PUB } = require('./fixtures');

const HELPER = path.join(__dirname, '..', 'resources', 'novrin-vpn-helper');
if (process.getuid && process.getuid() === 0) throw new Error('these tests never run as root');
const UID = String(process.getuid());
const INSTALLED = '/Library/Application Support/Novrin VPN/bin/novrin-vpn-helper';

function setup() {
  const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'novrin-vpn-helper-')));
  const stubs = path.join(root, 'stubs'); const bin = path.join(root, path.dirname(INSTALLED));
  fs.mkdirSync(stubs); fs.mkdirSync(bin, { recursive: true });
  fs.copyFileSync(HELPER, path.join(bin, 'novrin-vpn-helper'));
  const stub = (dir, name, body) => {
    fs.writeFileSync(path.join(dir, name), `#!/bin/bash\necho "${name} $*" >> "${root}/calls.log"\n${body}\nexit 0\n`, { mode: 0o755 });
  };
  stub(bin, 'wireguard-go', `[[ -e "${root}/wggo-fail" ]] && exit 1\nmkdir -p "${root}/var/run/wireguard"; echo utun9 > "$WG_TUN_NAME_FILE"; : > "${root}/var/run/wireguard/utun9.sock"`);
  stub(bin, 'wg', `case "$1 $3" in
  "setconf "*) if [[ -e "${root}/wg-fail" ]]; then echo "Key is not the correct length: ${PRIV}" >&2; exit 1; fi; cp "$3" "${root}/setconf.seen" ;;
  "show latest-handshakes") printf '%s\\t1700000000\\n' "${PUB}" ;;
  "show transfer") printf '%s\\t100\\t200\\n' "${PUB}" ;;
esac`);
  stub(stubs, 'ifconfig', '');
  stub(stubs, 'route', `[[ "$1 $2 $4" == "-n get default" && "$3" == -inet ]] && echo "    gateway: 192.168.1.1"
[[ "$1 $2 $4" == "-n get default" && "$3" == -inet6 ]] && echo "    gateway: fe80::1%en0"`);
  stub(stubs, 'networksetup', `case "$1" in
  -listallnetworkservices) printf 'An asterisk (*) denotes that a network service is disabled.\\nWi-Fi\\n*Old VPN\\nUSB LAN\\n' ;;
  -getdnsservers) if [[ "$2" == Wi-Fi ]]; then echo "There aren't any DNS Servers set on Wi-Fi."; else printf '1.1.1.1\\n8.8.8.8\\n'; fi ;;
esac`);
  // pfctl: pf-disabled (pf never enables) and no-apple-anchor (another firewall replaced pf.conf) are knobs.
  stub(stubs, 'pfctl', `case "$*" in
  "-s rules") [[ -e "${root}/no-apple-anchor" ]] || echo 'anchor "com.apple/*" all' ;;
  "-s info") if [[ -e "${root}/pf-disabled" ]]; then echo "Status: Disabled for 0 days 00:00:01"; else echo "Status: Enabled for 0 days 00:00:01           Debug: Urgent"; fi ;;
  -E) echo "No ALTQ support in kernel"; echo "Token : 12345" ;;
  *"/resolve -f -") cat > "${root}/pf.resolve" ;;
  *"/resolve -F rules") if grep -qF 'anchor "resolve"' "${root}/pf.loaded" 2>/dev/null; then echo hook; else echo clean; fi >> "${root}/flush-saw"
    if [[ -e "${root}/pf.resolve" && -s "${root}/flush-fails" ]]; then n="$(cat "${root}/flush-fails")"; echo $((n - 1)) > "${root}/flush-fails"; [[ "$n" -gt 0 ]] && exit 1; fi
    rm -f "${root}/pf.resolve" ;;
  *"-f -") [[ -e "${root}/pf-fail" ]] && exit 1; cat > "${root}/pf.loaded" ;;
esac`);
  stub(stubs, 'launchctl', '');
  // scutil --dns: the Mac's resolvers (a scoped fe80:: one and a bad line are not taken).
  stub(stubs, 'scutil', `[[ -e "${root}/no-resolvers" ]] && exit 0
printf 'DNS configuration\\n\\nresolver #1\\n  search domain[0] : lan\\n  nameserver[0] : 192.168.1.1\\n  nameserver[1] : fe80::1%%en0\\n'
printf '  nameserver[2] : 2001:db8::53\\n  nameserver[3] : 1.2.3.4;id\\n\\nresolver #2\\n  domain   : local\\n  options  : mdns\\n\\n'
printf 'DNS configuration (for scoped queries)\\n\\nresolver #1\\n  nameserver[0] : 192.168.1.1\\n'`);
  // dig: notes the pf rules loaded while it runs; home.duckdns.org is 203.0.113.7 unless dig-fail, or the
  // lines of dig-answers (A only) when that file is there.
  stub(stubs, 'dig', `cp "${root}/pf.loaded" "${root}/pf.at-dig" 2>/dev/null; cp "${root}/pf.resolve" "${root}/pf.resolve-at-dig" 2>/dev/null
echo "$HOME" > "${root}/dig.home"
[[ -e "${root}/dig-fail" ]] && exit 0
if [[ -e "${root}/dig-answers" ]]; then [[ "$5" == A ]] && cat "${root}/dig-answers"; exit 0; fi
[[ "$4 $5" == "home.duckdns.org A" ]] && printf 'home.duckdns.org.\\n203.0.113.7\\n'`);
  const conf = path.join(root, 'tunnel.conf');
  fs.writeFileSync(conf, `[Interface]\nPrivateKey = ${PRIV}\n\n[Peer]\nPublicKey = ${PUB}\nEndpoint = home.duckdns.org:51820\n`, { mode: 0o600 });
  const run = (args, env = {}) => spawnSync('/bin/bash', [path.join(bin, 'novrin-vpn-helper'), ...args], {
    encoding: 'utf8', env: { PATH: `${stubs}:/usr/bin:/bin`, HOME: root, NOVRIN_VPN_TEST_ROOT: root, ...env },
  });
  const calls = () => (fs.existsSync(path.join(root, 'calls.log')) ? fs.readFileSync(path.join(root, 'calls.log'), 'utf8').split('\n') : []);
  const read = rel => fs.readFileSync(path.join(root, rel), 'utf8');
  const exists = rel => fs.existsSync(path.join(root, rel));
  const done = () => fs.rmSync(root, { recursive: true, force: true });
  return { root, bin, conf, run, calls, read, exists, done };
}
const RESOLVERS_RULE = 'pass out quick proto { udp tcp } from any to { 192.168.1.1 2001:db8::53 } port 53 user root';
const HOOK = 'anchor "resolve"';
const upArgs = (conf, uid = UID) => ['up', '--profile', 'home', '--server', 'home.duckdns.org:51820', '--conf', conf, '--uid', uid,
  '--addr', '10.8.0.2/32', '--addr', 'fd08::2/128', '--dns', '10.8.0.1', '--route', '0.0.0.0/1', '--route', '128.0.0.0/1',
  '--route', '::/1', '--route', '8000::/1', '--endpoint', 'home.duckdns.org:51820'];

test('up: wireguard-go on a utun, setconf, addresses, routes, server route, DNS, records', () => {
  const t = setup();
  const r = t.run(upArgs(t.conf));
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.stdout.trim(), 'iface=utun9');
  const c = t.calls();
  for (const want of ['dig +short +time=2 +tries=2 home.duckdns.org A', 'wireguard-go utun', 'ifconfig utun9 inet 10.8.0.2/32 10.8.0.2 alias',
    'ifconfig utun9 inet6 fd08::2/128 alias', 'ifconfig utun9 mtu 1420 up', 'route -q -n add -inet 203.0.113.7 -gateway 192.168.1.1',
    'route -q -n add -inet 0.0.0.0/1 -interface utun9', 'route -q -n add -inet 128.0.0.0/1 -interface utun9',
    'route -q -n add -inet6 ::/1 -interface utun9', 'route -q -n add -inet6 8000::/1 -interface utun9',
    'networksetup -setdnsservers Wi-Fi 10.8.0.1', 'networksetup -setdnsservers USB LAN 10.8.0.1']) {
    assert.ok(c.includes(want), `missing: ${want}`);
  }
  assert.ok(!c.some(l => l.includes('Old VPN') && l.includes('-setdnsservers')), 'a disabled service is left alone');
  assert.ok(c.indexOf('route -q -n add -inet 203.0.113.7 -gateway 192.168.1.1') < c.indexOf('route -q -n add -inet 0.0.0.0/1 -interface utun9'));
  assert.ok(c.indexOf('dig +short +time=2 +tries=2 home.duckdns.org A') < c.indexOf('wireguard-go utun'));
  assert.match(t.read('var/run/novrin-vpn/state'), /^iface=utun9\nprofile=home\nserver=home.duckdns.org:51820\nsince=\d+\nendpoint=203.0.113.7:51820\nhostroute=203.0.113.7\n$/);
  assert.equal(t.read('var/run/novrin-vpn/stats'), 'handshake=1700000000\nrx=100\ntx=200\n');
  assert.equal(t.read('setconf.seen'), t.read('tunnel.conf').replace('Endpoint = home.duckdns.org:51820', 'Endpoint = 203.0.113.7:51820'),
    'wg setconf got the file the app wrote, with the server name resolved by the helper');
  const setconf = c.find(l => l.startsWith('wg setconf utun9 '));
  assert.ok(setconf.startsWith(`wg setconf utun9 ${t.root}/var/run/novrin-vpn/.in.`), `setconf reads a root-only copy: ${setconf}`);
  assert.deepEqual(fs.readdirSync(path.join(t.root, 'var/run/novrin-vpn')).filter(f => f.startsWith('.in.')), [], 'the copies are deleted');
  assert.equal(fs.statSync(path.join(t.root, 'var/run/novrin-vpn/state')).mode & 0o777, 0o644);
  assert.ok(!c.some(l => l.startsWith('pfctl')), 'no pf change while the kill switch is off');
  assert.equal(t.read('dig.home'), '/var/empty\n', 'dig reads no ~/.digrc of the caller');
  t.done();
});

test('down: DNS, server route and tunnel back as they were', () => {
  const t = setup();
  assert.equal(t.run(upArgs(t.conf)).status, 0);
  fs.writeFileSync(path.join(t.root, 'calls.log'), '');
  const r = t.run(['down']);
  assert.equal(r.status, 0, r.stderr);
  const c = t.calls();
  assert.ok(c.includes('networksetup -setdnsservers Wi-Fi Empty'));
  assert.ok(c.includes('networksetup -setdnsservers USB LAN 1.1.1.1 8.8.8.8'));
  assert.ok(c.includes('route -q -n delete -inet 203.0.113.7'));
  for (const gone of ['var/run/wireguard/utun9.sock', 'var/run/novrin-vpn/state', 'var/run/novrin-vpn/stats', 'Library/Application Support/Novrin VPN/dns.saved']) {
    assert.ok(!t.exists(gone), gone);
  }
  t.done();
});

// networksetup that keeps each service's DNS servers (in dns/<service>), as macOS does across a restart.
// The services are the lines of services when that file is there; setting a service not listed fails.
function statefulDns(t) {
  fs.writeFileSync(path.join(t.root, 'stubs', 'networksetup'), `#!/bin/bash
echo "networksetup $*" >> "${t.root}/calls.log"
f="${t.root}/dns/$2"
list() { if [[ -f "${t.root}/services" ]]; then cat "${t.root}/services"; else printf 'Wi-Fi\\n*Old VPN\\nUSB LAN\\n'; fi; }
case "$1" in
  -listallnetworkservices) echo 'An asterisk (*) denotes that a network service is disabled.'; list ;;
  -getdnsservers) if [[ -f "$f" ]]; then cat "$f"; elif [[ "$2" == Wi-Fi ]]; then echo "There aren't any DNS Servers set on Wi-Fi."; else printf '1.1.1.1\\n8.8.8.8\\n'; fi ;;
  -setdnsservers) list | sed 's/^\\*//' | grep -qxF -- "$2" || { echo "** Error: The parameters were not valid."; exit 4; }
    [[ -e "${t.root}/dns-fail" && "$2" == "USB LAN" ]] && exit 1; mkdir -p "${t.root}/dns"; shift 2; if [[ "$1" == Empty ]]; then echo "There aren't any DNS Servers set." > "$f"; else printf '%s\\n' "$@" > "$f"; fi ;;
esac
exit 0
`, { mode: 0o755 });
}

test('DNS after a restart: the next up puts back the saved servers before saving them again, and down restores them', () => {
  const t = setup();
  statefulDns(t);
  assert.equal(t.run(upArgs(t.conf)).status, 0);
  assert.equal(t.read('dns/USB LAN'), '10.8.0.1\n');
  fs.rmSync(path.join(t.root, 'var/run'), { recursive: true, force: true });  // macOS empties /var/run at boot
  let r = t.run(upArgs(t.conf));
  assert.equal(r.status, 0, r.stderr);
  r = t.run(['down']);
  assert.equal(r.status, 0, r.stderr);
  assert.equal(t.read('dns/USB LAN'), '1.1.1.1\n8.8.8.8\n');
  assert.equal(t.read('dns/Wi-Fi'), "There aren't any DNS Servers set.\n");
  assert.ok(!t.exists('Library/Application Support/Novrin VPN/dns.saved'));
  t.done();
});

test('DNS servers that do not go back: the saved copy is kept, and the next down (the repair) puts them back', () => {
  const t = setup();
  statefulDns(t);
  assert.equal(t.run(upArgs(t.conf)).status, 0);
  fs.writeFileSync(path.join(t.root, 'dns-fail'), '');
  assert.equal(t.run(['down']).status, 0);
  assert.ok(t.exists('Library/Application Support/Novrin VPN/dns.saved'), 'kept while a service still has the tunnel DNS');
  fs.rmSync(path.join(t.root, 'dns-fail'));
  assert.equal(t.run(['down']).status, 0);
  assert.equal(t.read('dns/USB LAN'), '1.1.1.1\n8.8.8.8\n');
  assert.ok(!t.exists('Library/Application Support/Novrin VPN/dns.saved'));
  t.done();
});

test('a profile WireGuard refuses: the error hides the key and the tunnel is taken down', () => {
  const t = setup();
  fs.writeFileSync(path.join(t.root, 'wg-fail'), '');
  const r = t.run(upArgs(t.conf));
  assert.equal(r.status, 1);
  assert.match(r.stderr, /WireGuard refused the profile: .*\[hidden\]/);
  assert.ok(!r.stderr.includes(PRIV) && !r.stdout.includes(PRIV));
  assert.ok(!t.exists('var/run/wireguard/utun9.sock') && !t.exists('var/run/novrin-vpn/state'));
  t.done();
});

test('a tunnel that names no interface, or a record that cannot be written: the new utun is taken down', () => {
  for (const kind of ['bad-name', 'no-record']) {
    const t = setup();
    // wireguard-go makes utun9's socket but names something else; or records can no longer be made.
    const wg = path.join(t.bin, 'wireguard-go');
    fs.writeFileSync(wg, kind === 'bad-name'
      ? `#!/bin/bash\nmkdir -p "${t.root}/var/run/wireguard"; echo 'utun9;id' > "$WG_TUN_NAME_FILE"; : > "${t.root}/var/run/wireguard/utun9.sock"\n`
      : `#!/bin/bash\nmkdir -p "${t.root}/var/run/wireguard"; echo utun9 > "$WG_TUN_NAME_FILE"; : > "${t.root}/var/run/wireguard/utun9.sock"; : > "${t.root}/no-records"\n`, { mode: 0o755 });
    fs.writeFileSync(path.join(t.root, 'stubs', 'mktemp'), `#!/bin/bash
[[ -e "${t.root}/no-records" && "$1" == *"/.rec."* ]] && exit 1
exec /usr/bin/mktemp "$@"
`, { mode: 0o755 });
    const r = t.run(upArgs(t.conf));
    assert.equal(r.status, 1, `${kind}: ${r.stderr}`);
    assert.match(r.stderr, kind === 'bad-name' ? /did not say its interface/ : /could not write the tunnel's record/);
    assert.ok(t.exists('var/run/novrin-vpn') && !t.exists('var/run/wireguard/utun9.sock'), `${kind}: wireguard-go's socket is removed, so it stops`);
    assert.ok(!t.exists('var/run/novrin-vpn/state'));
    t.done();
  }
});

test('killed while it looks up a server name: root DNS is shut again', async () => {
  const t = setup();
  const rules = path.join(t.root, 'rules.pf');
  fs.writeFileSync(rules, pf.rules());
  assert.equal(t.run(['killswitch-on', '--rules', rules, '--uid', UID]).status, 0);
  fs.writeFileSync(path.join(t.root, 'stubs', 'dig'), `#!/bin/bash\n: > "${t.root}/dig-started"\nsleep 30\n`, { mode: 0o755 });
  const child = spawn('/bin/bash', [path.join(t.bin, 'novrin-vpn-helper'), ...upArgs(t.conf)], { detached: true, stdio: 'ignore',
    env: { PATH: `${path.join(t.root, 'stubs')}:/usr/bin:/bin`, HOME: t.root, NOVRIN_VPN_TEST_ROOT: t.root } });
  const exited = new Promise(resolve => child.on('exit', resolve));
  for (let i = 0; i < 200 && !t.exists('dig-started'); i += 1) await new Promise(res => setTimeout(res, 50));
  assert.ok(t.exists('dig-started'), 'dig ran');
  assert.equal(t.read('pf.resolve'), `${RESOLVERS_RULE}\n`, 'root DNS is let out while dig runs');
  assert.ok(t.read('pf.loaded').includes(HOOK));
  process.kill(-child.pid, 'SIGTERM');
  const timer = setTimeout(() => { try { process.kill(-child.pid, 'SIGKILL'); } catch {} }, 10000);
  await exited;
  clearTimeout(timer);
  assert.ok(!t.exists('pf.resolve'), 'the DNS exception is flushed');
  assert.ok(!t.read('pf.loaded').includes(HOOK), 'the rules loaded last have no DNS exception');
  t.done();
});

test('a server name that does not resolve: nothing starts, and root DNS is shut again', () => {
  const t = setup();
  const rules = path.join(t.root, 'rules.pf');
  fs.writeFileSync(rules, pf.rules());
  assert.equal(t.run(['killswitch-on', '--rules', rules, '--uid', UID]).status, 0);
  fs.writeFileSync(path.join(t.root, 'dig-fail'), '');
  const r = t.run(upArgs(t.conf));
  assert.equal(r.status, 1);
  assert.match(r.stderr, /server's address could not be found/);
  assert.ok(t.read('pf.at-dig').includes(HOOK));
  assert.equal(t.read('pf.resolve-at-dig'), `${RESOLVERS_RULE}\n`);
  assert.equal(t.read('pf.loaded'), pf.rules(), 'the saved rules alone: no DNS exception left behind');
  assert.ok(!t.exists('pf.resolve'));
  assert.ok(!t.calls().some(l => l.startsWith('wireguard-go')) && !t.exists('var/run/novrin-vpn/state'));
  t.done();
});

test('arguments that could inject anything are refused before any command runs', () => {
  const t = setup();
  const swap = (i, v) => { const a = upArgs(t.conf); a[i] = v; return a; };
  for (const [args, code] of [[swap(2, 'x;id'), 2], [swap(4, 'a b:1'), 2], [swap(6, 'tunnel.conf'), 1], [swap(6, `${t.root}/../x`), 1],
    [swap(8, '501;id'), 2], [swap(8, '-1'), 2], [swap(10, '10.8.0.2/33'), 2], [swap(10, '$(id)/32'), 2], [swap(14, '10.8.0.1;id'), 2], [swap(16, '0.0.0.0'), 2],
    [swap(24, 'bad host;id:51820'), 2], [swap(24, '-x:51820'), 2], [swap(24, '1.2.3.4:0'), 2], [['up', '--bogus', 'x'], 2], [['down', 'x'], 2], [['nope'], 2],
    [['killswitch-on', '--rules', t.conf], 2], [['killswitch-on', '--rules', t.conf, '--uid', 'x'], 2]]) {
    const r = t.run(args);
    assert.equal(r.status, code, `${args.join(' ')}: ${r.stderr}`);
  }
  fs.symlinkSync(t.conf, path.join(t.root, 'link.conf'));
  assert.equal(t.run(swap(6, path.join(t.root, 'link.conf'))).status, 1);
  assert.deepEqual(t.calls().filter(Boolean), []);
  t.done();
});

test('the helper and the app agree on which addresses are addresses', () => {
  const conf = require('./reference/conf');
  const t = setup();
  for (const ip of ['10.8.0.1', '2001:db8::1', '::1', '::ffff:1.2.3.4', '::1.2.3.4', 'fe80::1%en0', '1.2.3.04', '256.1.1.1']) {
    const r = t.run(['up', '--dns', ip, '--conf', '/nonexistent']);
    assert.equal(r.status, conf.isIP(ip) ? 1 : 2, `${ip}: ${r.stderr}`);
  }
  t.done();
});

test('kill switch on: rules, boot job, pf anchor and token; the tunnel gets its pass rule', () => {
  const t = setup();
  const rules = path.join(t.root, 'rules.pf');
  fs.writeFileSync(rules, pf.rules());
  let r = t.run(['killswitch-on', '--rules', rules, '--uid', UID]);
  assert.equal(r.status, 0, r.stderr);
  assert.equal(t.read('Library/Application Support/Novrin VPN/killswitch.pf'), fs.readFileSync(rules, 'utf8'));
  assert.ok(t.calls().includes('pfctl -q -a com.apple/100.org.novrin.vpn -f -'));
  assert.ok(t.calls().includes('pfctl -q -a com.apple/org.novrin.vpn -F all'), 'the anchor of earlier versions is flushed on load');
  assert.equal(t.read('var/run/novrin-vpn/pf.token').trim(), '12345');
  assert.equal(t.read('var/run/novrin-vpn/killswitch'), 'state=loaded\n');
  assert.ok(!t.read('pf.loaded').includes('utun'));
  r = t.run(upArgs(t.conf));
  assert.equal(r.status, 0, r.stderr);
  // Kill switch DNS: root's DNS was let out only while dig ran, then the server and the tunnel.
  assert.deepEqual(t.read('pf.at-dig').split('\n').slice(0, -1), pf.rules().replace(`${pf.SESSION_MARK}\n`, `${pf.SESSION_MARK}\n${HOOK}\n`).split('\n').slice(0, -1));
  assert.equal(t.read('pf.loaded'), pf.rules().replace(`${pf.SESSION_MARK}\n`,
    `${pf.SESSION_MARK}\n${pf.sessionRules('utun9', [{ ip: '203.0.113.7', port: 51820 }]).join('\n')}\n`));
  assert.ok(t.calls().indexOf(`pfctl -q -a com.apple/100.org.novrin.vpn -f -`) < t.calls().findIndex(l => l.startsWith('wg setconf')));
  assert.equal(t.run(['down']).status, 0);
  assert.ok(!t.read('pf.loaded').includes('utun9'));
  t.done();
});

test("a file another user (or root) owns is refused: the helper reads only the app's user's files", () => {
  const t = setup();
  const rules = path.join(t.root, 'rules.pf');
  fs.writeFileSync(rules, pf.rules());
  const other = String(process.getuid() + 1);
  for (const args of [['killswitch-on', '--rules', rules, '--uid', other], upArgs(t.conf, other), upArgs('/etc/hosts')]) {
    const r = t.run(args);
    assert.equal(r.status, 1, `${args.join(' ')}: ${r.stderr}`);
    assert.match(r.stderr, /not valid/);
  }
  assert.ok(!t.calls().some(l => /^(pfctl|wireguard-go|wg) /.test(l)), 'nothing ran');
  assert.ok(!t.exists('Library/Application Support/Novrin VPN/killswitch.pf') && !t.exists('setconf.seen'));
  t.done();
});

test('the rules are read once: a link swapped in after the check never reaches pf', () => {
  const t = setup();
  const rules = path.join(t.root, 'rules.pf');
  fs.writeFileSync(rules, pf.rules());
  fs.writeFileSync(path.join(t.root, 'secret.pf'), 'pass out all\n# secret\n');
  // mkdir: the first command the helper runs once it has looked at the rules; it swaps in a link.
  fs.writeFileSync(path.join(t.root, 'stubs', 'mkdir'), `#!/bin/bash
if [[ ! -e "${t.root}/swapped" ]]; then : > "${t.root}/swapped"; /bin/mv "${rules}" "${rules}.orig"; /bin/ln -s "${t.root}/secret.pf" "${rules}"; fi
exec /bin/mkdir "$@"
`, { mode: 0o755 });
  const r = t.run(['killswitch-on', '--rules', rules, '--uid', UID]);
  assert.equal(r.status, 0, r.stderr);
  assert.ok(t.exists('swapped') && fs.lstatSync(rules).isSymbolicLink(), 'the link was swapped in while the helper ran');
  assert.equal(t.read('pf.loaded'), pf.rules(), 'pf got the copy taken from the file first opened');
  assert.equal(t.read('Library/Application Support/Novrin VPN/killswitch.pf'), pf.rules());
  assert.deepEqual(fs.readdirSync(path.join(t.root, 'var/run/novrin-vpn')).filter(f => f.startsWith('.in.')), [], 'the copy is deleted');
  t.done();
});

test('kill switch rules with anything but pass/block lines are refused', () => {
  const t = setup();
  for (const bad of ['load anchor "x" from "/tmp/y"\n', 'pass out all\nanchor "evil"\n', 'pass out to $(id)\n']) {
    const rules = path.join(t.root, 'bad.pf');
    fs.writeFileSync(rules, bad);
    const r = t.run(['killswitch-on', '--rules', rules, '--uid', UID]);
    assert.equal(r.status, 1, bad);
  }
  assert.deepEqual(t.calls().filter(Boolean), []);
  assert.ok(!t.exists('Library/LaunchDaemons/org.novrin.vpn.killswitch.plist'));
  t.done();
});

test('kill switch off: anchor flushed, token released, boot job and rules gone; restore', () => {
  const t = setup();
  const rules = path.join(t.root, 'rules.pf');
  fs.writeFileSync(rules, pf.rules());
  assert.equal(t.run(['killswitch-on', '--rules', rules, '--uid', UID]).status, 0);
  fs.writeFileSync(path.join(t.root, 'calls.log'), '');
  assert.equal(t.run(['restore']).status, 0);
  assert.ok(t.calls().includes('pfctl -q -a com.apple/100.org.novrin.vpn -f -'), 'restore loads the saved rules');
  const r = t.run(['killswitch-off']);
  assert.equal(r.status, 0, r.stderr);
  const c = t.calls();
  assert.ok(c.includes('pfctl -q -a com.apple/100.org.novrin.vpn -F all'));
  assert.ok(c.includes('pfctl -q -a com.apple/org.novrin.vpn -F all'), 'the anchor of earlier versions is flushed too');
  assert.ok(c.includes('pfctl -q -X 12345'));
  assert.ok(c.includes('launchctl bootout system/org.novrin.vpn.killswitch'));
  for (const gone of ['Library/LaunchDaemons/org.novrin.vpn.killswitch.plist', 'Library/Application Support/Novrin VPN/killswitch.pf',
    'var/run/novrin-vpn/pf.token']) assert.ok(!t.exists(gone), gone);
  assert.equal(t.read('var/run/novrin-vpn/killswitch'), 'state=off\n');
  fs.writeFileSync(path.join(t.root, 'calls.log'), '');
  assert.equal(t.run(['restore']).status, 0);
  assert.deepEqual(t.calls().filter(Boolean), [], 'restore does nothing once the kill switch is off');
  t.done();
});

test('the boot job runs the installed helper; kill switch off keeps the installed bin/ and removes the old boot copy', () => {
  const t = setup();
  const rules = path.join(t.root, 'rules.pf');
  fs.writeFileSync(rules, pf.rules());
  assert.equal(t.run(['killswitch-on', '--rules', rules, '--uid', UID]).status, 0);
  const plist = path.join(t.root, 'Library/LaunchDaemons/org.novrin.vpn.killswitch.plist');
  const prog = spawnSync('/usr/bin/plutil', ['-extract', 'ProgramArguments', 'json', '-o', '-', plist], { encoding: 'utf8' });
  assert.equal(prog.status, 0, prog.stderr);
  assert.deepEqual(JSON.parse(prog.stdout), [INSTALLED, 'restore']);
  assert.ok(!t.exists('Library/Application Support/Novrin VPN/novrin-vpn-helper'), 'no boot copy outside bin/');
  fs.writeFileSync(path.join(t.root, 'Library/Application Support/Novrin VPN/novrin-vpn-helper'), '# an earlier version\'s boot copy\n');
  assert.equal(t.run(['killswitch-off']).status, 0);
  assert.ok(!t.exists('Library/Application Support/Novrin VPN/novrin-vpn-helper'), "an earlier version's boot copy is removed");
  for (const kept of ['novrin-vpn-helper', 'wg', 'wireguard-go']) assert.ok(t.exists(`${path.dirname(INSTALLED)}/${kept}`), `bin/${kept} is kept`);
  t.done();
});

test('version prints HELPER_VERSION, without root', () => {
  const t = setup();
  const r = t.run(['version']);
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.stdout, `${fs.readFileSync(HELPER, 'utf8').match(/^HELPER_VERSION=([0-9]+)$/m)[1]}\n`);
  assert.equal(r.stdout, '1\n');
  assert.equal(spawnSync('/bin/bash', [HELPER, 'version'], { encoding: 'utf8', env: { PATH: '/usr/bin:/bin' } }).stdout, '1\n');
  t.done();
});

test('kill switch on that pf refuses: rules, boot job and record are undone, and it fails', () => {
  const t = setup();
  const rules = path.join(t.root, 'rules.pf');
  fs.writeFileSync(rules, pf.rules());
  fs.writeFileSync(path.join(t.root, 'pf-fail'), '');
  const r = t.run(['killswitch-on', '--rules', rules, '--uid', UID]);
  assert.equal(r.status, 1, r.stderr);
  assert.match(r.stderr, /pf refused/);
  for (const gone of ['Library/LaunchDaemons/org.novrin.vpn.killswitch.plist', 'Library/Application Support/Novrin VPN/killswitch.pf']) {
    assert.ok(!t.exists(gone), `${gone} is left after pf refused the rules`);
  }
  assert.equal(t.read('var/run/novrin-vpn/killswitch'), 'state=off\n');
  t.done();
});

test('paths with parentheses ("Novrin VPN (1).app") are taken, on both sides', () => {
  const t = setup();
  const dir = path.join(t.root, 'Novrin VPN (1)');
  fs.mkdirSync(dir);
  const rules = path.join(dir, 'rules.pf');
  fs.writeFileSync(rules, pf.rules());
  const r = t.run(['killswitch-on', '--rules', rules, '--uid', UID]);
  assert.equal(r.status, 0, r.stderr);
  t.done();
});

test('outside the tests, a normal user is refused before anything runs', () => {
  const r = spawnSync('/bin/bash', [HELPER, 'down'], { encoding: 'utf8', env: { PATH: '/usr/bin:/bin' } });
  assert.equal(r.status, 1);
  assert.match(r.stderr, /runs as root/);
});

// --- An interrupted or failed up; root's DNS rule -----------------------------------------------
const helperEnv = t => ({ PATH: `${path.join(t.root, 'stubs')}:/usr/bin:/bin`, HOME: t.root, NOVRIN_VPN_TEST_ROOT: t.root });
const waitFor = async (t, rel) => { for (let i = 0; i < 200 && !t.exists(rel); i += 1) await new Promise(res => setTimeout(res, 50)); return t.exists(rel); };
const tornDown = (t, c) => {
  assert.ok(c.includes('route -q -n delete -inet 203.0.113.7'), 'the server route is removed');
  assert.ok(c.includes('networksetup -setdnsservers USB LAN 1.1.1.1 8.8.8.8') || !c.some(l => l.startsWith('networksetup -setdnsservers')), 'DNS put back');
  for (const gone of ['var/run/wireguard/utun9.sock', 'var/run/novrin-vpn/state', 'Library/Application Support/Novrin VPN/dns.saved']) {
    assert.ok(!t.exists(gone), `${gone}: wireguard-go stops (its utun and routes go with it)`);
  }
};

test('killed once the tunnel is starting: the routes, wireguard-go, DNS and the record are taken down', async () => {
  const t = setup();
  // wg show (the first stats, after the routes and DNS) blocks.
  fs.writeFileSync(path.join(t.bin, 'wg'), `#!/bin/bash\necho "wg $*" >> "${t.root}/calls.log"\n[[ "$1" == show ]] && { : > "${t.root}/wg-show"; sleep 30; }\nexit 0\n`, { mode: 0o755 });
  const child = spawn('/bin/bash', [path.join(t.bin, 'novrin-vpn-helper'), ...upArgs(t.conf)], { detached: true, stdio: 'ignore', env: helperEnv(t) });
  const exited = new Promise(resolve => child.on('exit', resolve));
  assert.ok(await waitFor(t, 'wg-show'), 'the helper reached the stats');
  assert.ok(t.calls().includes('networksetup -setdnsservers USB LAN 10.8.0.1') && t.exists('var/run/novrin-vpn/state'));
  process.kill(-child.pid, 'SIGTERM');
  const timer = setTimeout(() => { try { process.kill(-child.pid, 'SIGKILL'); } catch {} }, 10000);
  await exited;
  clearTimeout(timer);
  tornDown(t, t.calls());
  assert.ok(t.calls().includes('networksetup -setdnsservers USB LAN 1.1.1.1 8.8.8.8'));
  t.done();
});

test('a failing step with nobody reading stderr any more: the tunnel is still taken down', async () => {
  const t = setup();
  // The route to the tunnel fails, once the reader of stderr is gone.
  fs.writeFileSync(path.join(t.root, 'stubs', 'route'), `#!/bin/bash
echo "route $*" >> "${t.root}/calls.log"
[[ "$1 $2 $4" == "-n get default" && "$3" == -inet ]] && echo "    gateway: 192.168.1.1"
if [[ "$*" == *"0.0.0.0/1 -interface"* ]]; then for _ in $(seq 100); do [[ -e "${t.root}/reader-closed" ]] && break; sleep 0.1; done; exit 1; fi
exit 0
`, { mode: 0o755 });
  const child = spawn('/bin/bash', [path.join(t.bin, 'novrin-vpn-helper'), ...upArgs(t.conf)], { stdio: ['ignore', 'ignore', 'pipe'], env: helperEnv(t) });
  const exited = new Promise(resolve => child.on('exit', (code, signal) => resolve({ code, signal })));
  child.stderr.destroy();
  fs.writeFileSync(path.join(t.root, 'reader-closed'), '');
  const { code, signal } = await exited;
  assert.deepEqual({ code, signal }, { code: 1, signal: null }, 'it fails, and is not killed by SIGPIPE');
  tornDown(t, t.calls());
  t.done();
});

test("root's DNS rule: kept while pf will not drop it, tried again, then removed on the way out", () => {
  for (const fails of [1, 2]) {
    const t = setup();
    const rules = path.join(t.root, 'rules.pf');
    fs.writeFileSync(rules, pf.rules());
    assert.equal(t.run(['killswitch-on', '--rules', rules, '--uid', UID]).status, 0);
    fs.writeFileSync(path.join(t.root, 'flush-fails'), String(fails));
    fs.writeFileSync(path.join(t.root, 'calls.log'), '');
    const r = t.run(upArgs(t.conf));
    const flushes = t.calls().filter(l => l === 'pfctl -q -a com.apple/100.org.novrin.vpn/resolve -F rules').length;
    if (fails === 1) {
      assert.equal(r.status, 0, r.stderr);
      assert.equal(flushes, 1 + 2, 'leftover flush, then the close and its retry');
    } else {
      assert.equal(r.status, 1, r.stderr);
      assert.match(r.stderr, /root's DNS could not be shut again/);
      assert.equal(flushes, 1 + 2 + 1, 'the exit flushes once more');
      assert.ok(!t.calls().some(l => l.startsWith('wireguard-go')), 'no tunnel starts with the exception open');
    }
    assert.ok(!t.exists('pf.resolve'), `${fails}: the rule is gone`);
    assert.ok(!t.read('pf.loaded').includes(HOOK), `${fails}: the anchor no longer calls it`);
    t.done();
  }
});

test("root's DNS rule a killed helper left: every action flushes it first", () => {
  const t = setup();
  const rules = path.join(t.root, 'rules.pf');
  fs.writeFileSync(rules, pf.rules());
  assert.equal(t.run(['killswitch-on', '--rules', rules, '--uid', UID]).status, 0);
  const FLUSH = 'pfctl -q -a com.apple/100.org.novrin.vpn/resolve -F rules';
  for (const args of [['restore'], upArgs(t.conf), ['down'], ['killswitch-on', '--rules', rules, '--uid', UID], ['killswitch-off']]) {
    fs.writeFileSync(path.join(t.root, 'pf.resolve'), `${RESOLVERS_RULE}\n`);
    fs.writeFileSync(path.join(t.root, 'calls.log'), '');
    const r = t.run(args);
    assert.equal(r.status, 0, `${args[0]}: ${r.stderr}`);
    assert.equal(t.calls().find(l => l.startsWith('pfctl')), FLUSH, `${args[0]}: the first pf change`);
    assert.ok(!t.exists('pf.resolve') || args[0] === 'up', args[0]);
  }
  t.done();
});

test("root's DNS rule names the Mac's resolvers (scutil and resolv.conf), never any address", () => {
  const t = setup();
  const rules = path.join(t.root, 'rules.pf');
  fs.writeFileSync(rules, pf.rules());
  assert.equal(t.run(['killswitch-on', '--rules', rules, '--uid', UID]).status, 0);
  assert.equal(t.run(upArgs(t.conf)).status, 0);
  assert.equal(t.read('pf.resolve-at-dig'), `${RESOLVERS_RULE}\n`);
  // resolv.conf adds its nameservers (a scope dropped, a bad one and a repeat not taken).
  fs.mkdirSync(path.join(t.root, 'etc'));
  fs.writeFileSync(path.join(t.root, 'etc/resolv.conf'), '# macOS\nsearch lan\nnameserver 192.168.1.1\nnameserver fe80::53%en0\nnameserver 1.2.3.4;id\n  nameserver 9.9.9.9\n');
  assert.equal(t.run(upArgs(t.conf)).status, 0);
  assert.equal(t.read('pf.resolve-at-dig'), 'pass out quick proto { udp tcp } from any to { 192.168.1.1 2001:db8::53 fe80::53 9.9.9.9 } port 53 user root\n');
  // Without scutil's resolvers, resolv.conf's alone.
  fs.writeFileSync(path.join(t.root, 'no-resolvers'), '');
  assert.equal(t.run(upArgs(t.conf)).status, 0);
  assert.equal(t.read('pf.resolve-at-dig'), 'pass out quick proto { udp tcp } from any to { 192.168.1.1 fe80::53 9.9.9.9 } port 53 user root\n');
  // With none at all, the lookup fails: no rule, no dig, nothing starts.
  assert.equal(t.run(['down']).status, 0);
  fs.rmSync(path.join(t.root, 'etc/resolv.conf'));
  fs.rmSync(path.join(t.root, 'pf.resolve-at-dig'));
  fs.writeFileSync(path.join(t.root, 'calls.log'), '');
  const r = t.run(upArgs(t.conf));
  assert.equal(r.status, 1, r.stderr);
  assert.match(r.stderr, /the Mac has no DNS server/);
  assert.ok(!t.calls().some(l => l.endsWith('/resolve -f -') || /^(dig|wireguard-go) /.test(l)), 'no DNS rule, no lookup, no tunnel');
  assert.ok(!t.exists('pf.resolve') && !t.read('pf.loaded').includes(HOOK) && !t.read('pf.loaded').includes(pf.RESOLVE_RULE));
  t.done();
});

test("root's DNS rule is closed in order: the anchor stops calling it before it is flushed", () => {
  const t = setup();
  const rules = path.join(t.root, 'rules.pf');
  fs.writeFileSync(rules, pf.rules());
  assert.equal(t.run(['killswitch-on', '--rules', rules, '--uid', UID]).status, 0);
  fs.writeFileSync(path.join(t.root, 'flush-fails'), '99');  // pf never drops the rule
  const r = t.run(upArgs(t.conf));
  assert.equal(r.status, 1, r.stderr);
  assert.match(r.stderr, /root's DNS could not be shut again/);
  assert.ok(!t.read('pf.loaded').includes(HOOK), 'the loaded rules no longer call the DNS exception');
  const saw = t.read('flush-saw').trim().split('\n');
  assert.ok(saw.length >= 4, saw.join(' '));
  assert.deepEqual(saw.filter(x => x === 'hook'), [], 'every flush happened with the anchor no longer calling the rule');
  t.done();
});

// sleep logs instead of waiting (only where no stats loop runs).
const fastSleep = t => fs.writeFileSync(path.join(t.root, 'stubs', 'sleep'), `#!/bin/bash\necho "sleep $*" >> "${t.root}/calls.log"\nexit 0\n`, { mode: 0o755 });

test('restore at boot that pf does not enforce: tried again, then failed is recorded and the rules and boot job are kept', () => {
  for (const [knob, reason] of [['pf-disabled', 'pf-disabled'], ['no-apple-anchor', 'no-anchor'], ['pf-fail', 'not-loaded']]) {
    const t = setup();
    assert.equal(killswitchOn(t).status, 0);
    fs.rmSync(path.join(t.root, 'var/run'), { recursive: true, force: true });  // macOS empties /var/run at boot
    fastSleep(t);
    fs.writeFileSync(path.join(t.root, knob), '');
    fs.writeFileSync(path.join(t.root, 'calls.log'), '');
    let r = t.run(['restore']);
    assert.equal(r.status, 1, `${knob}: ${r.stderr}`);
    assert.match(r.stderr, /the kill switch is not in force/, knob);
    const c = t.calls();
    assert.equal(c.filter(l => l === 'pfctl -q -a com.apple/100.org.novrin.vpn -f -').length, 6, `${knob}: loaded 6 times`);
    assert.deepEqual(c.filter(l => l.startsWith('sleep')), Array(5).fill('sleep 10'), `${knob}: 10 s apart`);
    assert.equal(t.read('var/run/novrin-vpn/killswitch'), `state=failed\nreason=${reason}\n`, knob);
    for (const kept of ['Library/LaunchDaemons/org.novrin.vpn.killswitch.plist', 'Library/Application Support/Novrin VPN/killswitch.pf']) {
      assert.ok(t.exists(kept), `${knob}: ${kept} is kept`);
    }
    assert.ok(!c.some(l => l === 'pfctl -q -a com.apple/100.org.novrin.vpn -F all' || l.startsWith('pfctl -q -X') || l.startsWith('launchctl')), `${knob}: nothing is flushed or removed`);
    if (knob !== 'pf-fail') assert.equal(t.read('pf.loaded'), pf.rules(), `${knob}: the rules stay loaded`);
    // pf ready again: the next restore (or kill switch on) records loaded.
    fs.rmSync(path.join(t.root, knob));
    r = t.run(['restore']);
    assert.equal(r.status, 0, r.stderr);
    assert.equal(t.read('var/run/novrin-vpn/killswitch'), 'state=loaded\n');
    if (knob === 'pf-disabled') {
      fs.writeFileSync(path.join(t.root, knob), '');
      assert.equal(t.run(['restore']).status, 1);
      fs.rmSync(path.join(t.root, knob));
      assert.equal(killswitchOn(t).status, 0);
      assert.equal(t.read('var/run/novrin-vpn/killswitch'), 'state=loaded\n', 'kill switch on clears failed');
    }
    t.done();
  }
});

test('restore at boot: pf ready on a later try is loaded, nothing recorded as failed', () => {
  const t = setup();
  assert.equal(killswitchOn(t).status, 0);
  fastSleep(t);
  fs.writeFileSync(path.join(t.root, 'stubs', 'sleep'), `#!/bin/bash\necho "sleep $*" >> "${t.root}/calls.log"\nrm -f "${t.root}/pf-disabled"\n`, { mode: 0o755 });
  fs.writeFileSync(path.join(t.root, 'pf-disabled'), '');
  const r = t.run(['restore']);
  assert.equal(r.status, 0, r.stderr);
  assert.equal(t.read('var/run/novrin-vpn/killswitch'), 'state=loaded\n');
  t.done();
});

test('a second TERM while the helper tears down does not stop the clean-up', async () => {
  const t = setup();
  fs.writeFileSync(path.join(t.bin, 'wg'), `#!/bin/bash\necho "wg $*" >> "${t.root}/calls.log"\n[[ "$1" == show ]] && { : > "${t.root}/wg-show"; sleep 30; }\nexit 0\n`, { mode: 0o755 });
  // networksetup putting the DNS servers back (the first step of the teardown) takes a moment.
  fs.writeFileSync(path.join(t.root, 'stubs', 'networksetup'), `#!/bin/bash
echo "networksetup $*" >> "${t.root}/calls.log"
case "$1" in
  -listallnetworkservices) printf 'An asterisk (*) denotes that a network service is disabled.\\nWi-Fi\\nUSB LAN\\n' ;;
  -getdnsservers) printf '1.1.1.1\\n' ;;
  -setdnsservers) [[ "$3" == 1.1.1.1 ]] && { : > "${t.root}/teardown"; /bin/sleep 1; } ;;
esac
exit 0
`, { mode: 0o755 });
  const child = spawn('/bin/bash', [path.join(t.bin, 'novrin-vpn-helper'), ...upArgs(t.conf)], { detached: true, stdio: 'ignore', env: helperEnv(t) });
  const exited = new Promise(resolve => child.on('exit', (code, signal) => resolve({ code, signal })));
  assert.ok(await waitFor(t, 'wg-show'), 'the helper reached the stats');
  process.kill(-child.pid, 'SIGTERM');
  assert.ok(await waitFor(t, 'teardown'), 'the teardown started');
  process.kill(child.pid, 'SIGTERM');  // the helper only: its networksetup goes on
  const timer = setTimeout(() => { try { process.kill(-child.pid, 'SIGKILL'); } catch {} }, 10000);
  const { code } = await exited;
  clearTimeout(timer);
  assert.equal(code, 1);
  const c = t.calls();
  assert.ok(c.includes('route -q -n delete -inet 203.0.113.7'), 'the server route is removed after the second TERM');
  for (const gone of ['var/run/wireguard/utun9.sock', 'var/run/novrin-vpn/state']) assert.ok(!t.exists(gone), gone);
  t.done();
});

// --- Kill switch after a restart and in force; DNS of a service that is gone; stats pid; server addresses ---
const killswitchOn = t => {
  const rules = path.join(t.root, 'rules.pf');
  fs.writeFileSync(rules, pf.rules());
  return t.run(['killswitch-on', '--rules', rules, '--uid', UID]);
};

test('restore after a restart (/var/run emptied): the enable token is kept, and kill switch off releases it', () => {
  const t = setup();
  assert.equal(killswitchOn(t).status, 0);
  fs.rmSync(path.join(t.root, 'var/run'), { recursive: true, force: true });  // macOS empties /var/run at boot
  let r = t.run(['restore']);
  assert.equal(r.status, 0, r.stderr);
  assert.equal(t.read('var/run/novrin-vpn/pf.token'), '12345\n');
  assert.equal(fs.statSync(path.join(t.root, 'var/run/novrin-vpn')).mode & 0o777, 0o755);
  assert.equal(t.read('var/run/novrin-vpn/killswitch'), 'state=loaded\n');
  fs.writeFileSync(path.join(t.root, 'calls.log'), '');
  r = t.run(['killswitch-off']);
  assert.equal(r.status, 0, r.stderr);
  assert.ok(t.calls().includes('pfctl -q -X 12345'), 'pf goes back to how it was');
  t.done();
});

test('kill switch on that pf does not enforce (pf disabled, or no com.apple anchor): turned off, never recorded as on', () => {
  for (const knob of ['pf-disabled', 'no-apple-anchor']) {
    for (const action of ['killswitch-on']) {
      const t = setup();
      fs.writeFileSync(path.join(t.root, knob), '');
      fs.writeFileSync(path.join(t.root, 'calls.log'), '');
      const r = killswitchOn(t);
      const what = `${knob} ${action}`;
      assert.equal(r.status, 1, `${what}: ${r.stderr}`);
      assert.match(r.stderr, knob === 'pf-disabled' ? /The kill switch couldn't be turned on: pf isn't enabled/
        : /The kill switch couldn't be turned on: pf isn't using Apple's anchor/, what);
      assert.equal(t.read('var/run/novrin-vpn/killswitch'), 'state=off\n', what);
      const c = t.calls();
      assert.ok(c.includes('pfctl -q -a com.apple/100.org.novrin.vpn -F all'), `${what}: the rules are flushed`);
      assert.ok(c.includes('pfctl -q -X 12345'), `${what}: the enable token is released`);
      for (const gone of ['Library/LaunchDaemons/org.novrin.vpn.killswitch.plist', 'Library/Application Support/Novrin VPN/killswitch.pf']) {
        assert.ok(!t.exists(gone), `${what}: ${gone}`);
      }
      t.done();
    }
  }
});

test('DNS of a service that is gone: dropped from the saved copy; what did not go back stays, and only that is tried again', () => {
  const t = setup();
  statefulDns(t);
  fs.writeFileSync(path.join(t.root, 'services'), 'Wi-Fi\n*Old VPN\nUSB LAN\nEthernet\n');
  assert.equal(t.run(upArgs(t.conf)).status, 0);
  const saved = 'Library/Application Support/Novrin VPN/dns.saved';
  assert.equal(t.read(saved), "Wi-Fi\tEmpty\nUSB LAN\t1.1.1.1 8.8.8.8\nEthernet\t1.1.1.1 8.8.8.8\n");
  fs.writeFileSync(path.join(t.root, 'services'), 'Wi-Fi\n*Old VPN\nUSB LAN\n');  // Ethernet was unplugged and removed
  fs.writeFileSync(path.join(t.root, 'dns-fail'), '');  // USB LAN does not take its servers back
  fs.writeFileSync(path.join(t.root, 'calls.log'), '');
  let r = t.run(['down']);
  assert.equal(r.status, 0, r.stderr);
  assert.equal(t.read('dns/Wi-Fi'), "There aren't any DNS Servers set.\n");
  assert.ok(!t.calls().some(l => l.startsWith('networksetup -setdnsservers Ethernet')), 'the gone service is not asked');
  assert.equal(t.read(saved), 'USB LAN\t1.1.1.1 8.8.8.8\n', 'only what did not go back is kept');
  assert.equal(fs.statSync(path.join(t.root, saved)).mode & 0o777, 0o644);
  fs.rmSync(path.join(t.root, 'dns-fail'));
  fs.writeFileSync(path.join(t.root, 'dns/Wi-Fi'), '9.9.9.9\n');  // the person set Wi-Fi's DNS meanwhile
  fs.writeFileSync(path.join(t.root, 'calls.log'), '');
  r = t.run(['down']);
  assert.equal(r.status, 0, r.stderr);
  assert.equal(t.read('dns/USB LAN'), '1.1.1.1\n8.8.8.8\n');
  assert.equal(t.read('dns/Wi-Fi'), '9.9.9.9\n', 'a service already put back is not set again');
  assert.ok(!t.exists(saved), 'removed once everything left went back');
  t.done();
});

test("down signals the stats pid only while it is the helper's (its user's, parent 1, novrin-vpn-helper): a reused pid is left alone", async () => {
  const t = setup();
  const alive = pid => { try { process.kill(pid, 0); return true; } catch { return false; } };
  for (const [argv0, orphan, mine] of [['some-other-app', true, false], ['novrin-vpn-helper', false, false], ['novrin-vpn-helper', true, true]]) {
    const what = `${argv0}${orphan ? ' (parent 1)' : ''}`;
    assert.equal(t.run(upArgs(t.conf)).status, 0);
    let pid, child = null, exited = null;
    if (orphan) {  // its parent exits at once, so launchd (pid 1) adopts it and reaps it
      const o = spawnSync('/bin/bash', ['-c', `/bin/bash -c 'sleep 30; :' ${argv0} </dev/null >/dev/null 2>&1 & echo $!`], { encoding: 'utf8' });
      pid = Number(o.stdout.trim());
      for (let i = 0; i < 100 && spawnSync('/bin/ps', ['-o', 'ppid=', '-p', String(pid)], { encoding: 'utf8' }).stdout.trim() !== '1'; i += 1) await new Promise(res => setTimeout(res, 20));
    } else {
      child = spawn('/bin/bash', ['-c', 'sleep 30; :', argv0], { stdio: 'ignore', detached: true });
      exited = new Promise(resolve => child.on('exit', (code, signal) => resolve(signal)));
      pid = child.pid;
    }
    fs.writeFileSync(path.join(t.root, 'var/run/novrin-vpn/stats.pid'), `pid=${pid}\n`);
    const r = t.run(['down']);
    assert.equal(r.status, 0, r.stderr);
    assert.ok(!t.exists('var/run/novrin-vpn/stats.pid'), `${what}: the record is removed`);
    if (orphan) {
      let gone = false;
      for (let i = 0; i < 50 && !gone; i += 1) { await new Promise(res => setTimeout(res, 20)); gone = !alive(pid); }
      assert.equal(gone, mine, what);
      try { process.kill(pid, 'SIGKILL'); } catch {}
    } else {
      // A zombie still answers kill -0 until node reaps it: the exit event is what tells.
      const signal = await Promise.race([exited, new Promise(res => setTimeout(() => res('still running'), 1000))]);
      assert.equal(signal, 'still running', what);
      child.kill(); await exited;
    }
    if (child) try { process.kill(-child.pid, 'SIGKILL'); } catch {}
  }
  t.done();
});

test('server addresses that are no server (loopback, multicast, 0/8, broadcast, ::, ::1, ff00::/8) are never used', () => {
  const t = setup();
  fs.writeFileSync(path.join(t.root, 'dig-answers'), '127.0.0.1\n224.0.0.251\n203.0.113.9\n');
  let r = t.run(upArgs(t.conf));
  assert.equal(r.status, 0, r.stderr);
  assert.match(t.read('var/run/novrin-vpn/state'), /\nendpoint=203\.0\.113\.9:51820\n/);
  assert.equal(t.run(['down']).status, 0);
  fs.writeFileSync(path.join(t.root, 'dig-answers'), '127.0.0.1\n239.255.255.250\n0.1.2.3\n255.255.255.255\n');
  fs.writeFileSync(path.join(t.root, 'calls.log'), '');
  r = t.run(upArgs(t.conf));
  assert.equal(r.status, 1, r.stderr);
  assert.match(r.stderr, /server's address could not be found/);
  assert.ok(!t.calls().some(l => l.startsWith('wireguard-go')) && !t.exists('var/run/novrin-vpn/state'), 'nothing starts');
  fs.rmSync(path.join(t.root, 'dig-answers'));
  assert.equal(t.run(upArgs(t.conf)).status, 0);  // a tunnel that is up stays up: the check is before anything changes
  for (const literal of ['127.0.0.1', '0.0.0.0', '224.0.0.1', '255.255.255.255', '[::]', '[::1]', '[0:0:0:0:0:0:0:1]', '[ff02::1]']) {
    const args = upArgs(t.conf);
    args[args.length - 1] = `${literal}:51820`;
    fs.writeFileSync(path.join(t.root, 'calls.log'), '');
    r = t.run(args);
    assert.equal(r.status, 1, `${literal}: ${r.stderr}`);
    assert.match(r.stderr, /is not one a server can have/, literal);
    assert.ok(!t.calls().some(l => /^(dig|wireguard-go|route|networksetup) /.test(l)), `${literal}: nothing runs`);
    assert.ok(t.exists('var/run/novrin-vpn/state'), `${literal}: the tunnel is left up`);
  }
  assert.equal(t.run(['down']).status, 0);
  for (const literal of ['203.0.113.9', '[2001:db8::1]', '[fe80::1]']) {  // an ordinary address is still taken
    const args = upArgs(t.conf);
    args[args.length - 1] = `${literal}:51820`;
    r = t.run(args);
    assert.equal(r.status, 0, `${literal}: ${r.stderr}`);
    assert.equal(t.run(['down']).status, 0);
  }
  t.done();
});
