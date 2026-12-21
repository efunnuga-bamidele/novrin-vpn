'use strict';
// Builds the root helper's command line (resources/novrin-vpn-helper) and the osascript that runs it
// with an administrator prompt. Every value is checked here, and again by the helper itself.
const { NAME_RE, HOST_RE, cidr, isIP } = require('./conf');

const PATH_RE = /^\/[A-Za-z0-9 ._/+()-]{1,255}$/;  // the same as the helper's PATH_RE
const SERVER_RE = /^([A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?|\[[0-9A-Fa-f:]{2,39}\]):[1-9]\d{0,4}$/;

function checkPath(p) {
  if (typeof p !== 'string' || !PATH_RE.test(p) || p.split('/').some(s => s === '..' || s === '.')) {
    throw new Error('A file path the helper cannot take.');
  }
  return p;
}
// The app's user (the owner of the files it passes): the helper refuses a file anyone else owns.
function checkUid(uid) {
  if (!Number.isInteger(uid) || uid < 0 || uid > 4294967295) throw new Error('A user id the helper cannot take.');
  return String(uid);
}
// { host, port }: host is an address or a name (the helper resolves names itself, as root).
function checkEndpoint(e) {
  const family = isIP(e.host || '');
  if ((!family && !HOST_RE.test(e.host || '')) || !Number.isInteger(e.port) || e.port < 1 || e.port > 65535) {
    throw new Error('An endpoint the helper cannot take.');
  }
  return family === 6 ? `[${e.host}]:${e.port}` : `${e.host}:${e.port}`;
}

// up: the tunnel. opts: { profile, server, confPath, uid, addresses, dns, mtu, routes, endpoints }
function upArgs(opts) {
  if (!NAME_RE.test(opts.profile || '')) throw new Error('A profile name the helper cannot take.');
  if (!SERVER_RE.test(opts.server || '')) throw new Error('A server the helper cannot take.');
  const args = ['up', '--profile', opts.profile, '--server', opts.server, '--conf', checkPath(opts.confPath), '--uid', checkUid(opts.uid)];
  for (const a of opts.addresses) { if (!cidr(a)) throw new Error('An address the helper cannot take.'); args.push('--addr', cidr(a).text); }
  for (const d of opts.dns || []) { if (!isIP(d)) throw new Error('A DNS server the helper cannot take.'); args.push('--dns', d); }
  if (opts.mtu) { if (!Number.isInteger(opts.mtu) || opts.mtu < 1280 || opts.mtu > 9000) throw new Error('An MTU the helper cannot take.'); args.push('--mtu', String(opts.mtu)); }
  for (const r of opts.routes) { if (!cidr(r)) throw new Error('A route the helper cannot take.'); args.push('--route', cidr(r).text); }
  if (!opts.endpoints.length) throw new Error('No server address to connect to.');
  for (const e of opts.endpoints) args.push('--endpoint', checkEndpoint(e));
  return args;
}
const downArgs = () => ['down'];  // also the repair: with no tunnel, it puts back saved DNS servers
const killswitchOnArgs = (rulesPath, uid) => ['killswitch-on', '--rules', checkPath(rulesPath), '--uid', checkUid(uid)];
const killswitchOffArgs = () => ['killswitch-off'];

// A single-quoted shell word.
function shellQuote(s) { return `'${String(s).replace(/'/g, `'\\''`)}'`; }
// Where the root helper, wg and wireguard-go are installed (root:wheel, 0755): never run from the app,
// which its user can change. The same path is in the helper (INSTALL_DIR, its boot job).
const SUPPORT = '/Library/Application Support/Novrin VPN';
const INSTALLED = ['novrin-vpn-helper', 'wg', 'wireguard-go'];
// The root shell's environment: nothing of the caller's (BASH_ENV, SHELLOPTS, exported functions,
// DYLD_*, HOME) reaches a root shell or the helper.
const ROOT_PATH = '/usr/bin:/bin:/usr/sbin:/sbin';
// The script the root shell runs: each of the app's three files (sources: { 'novrin-vpn-helper', wg,
// 'wireguard-go' } paths) copied into SUPPORT/bin when missing or different (cmp, as root; a temp
// file then mv), then the installed helper run with args by bash without startup files.
// support: the tests' stand-in folder.
function rootScript(sources, args, support = SUPPORT) {
  const dir = `${checkPath(support)}/bin`;
  const q = shellQuote;
  const install = INSTALLED.map(name => {
    const src = q(checkPath(sources[name])), dst = q(`${dir}/${name}`), tmp = q(`${dir}/.${name}.new`);
    return `{ cmp -s ${src} ${dst} || { cp ${src} ${tmp} && chown root:wheel ${tmp} && chmod 0755 ${tmp} && mv -f ${tmp} ${dst}; }; }`;
  });
  return [`mkdir -p ${q(dir)}`, `chown root:wheel ${q(support)} ${q(dir)}`, `chmod 0755 ${q(support)} ${q(dir)}`, ...install].join(' && ')
    + ` || { echo 'novrin-vpn-helper: could not install the helper' >&2; exit 1; }; exec /bin/bash --noprofile --norc ${[`${dir}/novrin-vpn-helper`, ...args].map(q).join(' ')}`;
}
// The root shell command: that script in an emptied environment. rootPath: the tests' stand-ins first.
function privilegedCommand(sources, args, support = SUPPORT, rootPath = ROOT_PATH) {
  if (!/^\/[A-Za-z0-9/._-]*(:\/[A-Za-z0-9/._-]*)*$/.test(rootPath)) throw new Error('A PATH the helper cannot take.');
  return `exec /usr/bin/env -i PATH=${rootPath} HOME=/var/root /bin/sh -c ${shellQuote(rootScript(sources, args, support))}`;
}
// The AppleScript for osascript -e: that command, as root after the admin prompt.
function osascript(sources, args) {
  const quoted = privilegedCommand(sources, args).replace(/\\/g, '\\\\').replace(/"/g, '\\"');
  return `do shell script "${quoted}" with administrator privileges with prompt "Novrin VPN needs your password to change the network."`;
}
// osascript itself gets only ROOT_PATH from the app's environment. execFile: child_process.execFile.
function runAdmin(execFile, sources, args) {
  return new Promise((resolve, reject) => execFile('/usr/bin/osascript', ['-e', osascript(sources, args)], { maxBuffer: 1 << 20, env: { PATH: ROOT_PATH } },
    (err, stdout, stderr) => (err ? reject(Object.assign(err, { stderr: `${stderr || ''}` })) : resolve(stdout))));
}
// osascript's answer to a cancelled password prompt.
const cancelled = err => /-128|User canceled/i.test(String(err && (err.stderr || err.message) || ''));

module.exports = { upArgs, downArgs, killswitchOnArgs, killswitchOffArgs, shellQuote, rootScript, privilegedCommand, osascript, runAdmin, ROOT_PATH, cancelled, checkEndpoint, SUPPORT };
