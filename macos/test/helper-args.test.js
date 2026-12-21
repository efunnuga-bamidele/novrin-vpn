'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const h = require('../src/core/helper');

const RES = '/Applications/Novrin VPN.app/Contents/Resources';
const SOURCES = { 'novrin-vpn-helper': `${RES}/novrin-vpn-helper`, wg: `${RES}/bin/wg`, 'wireguard-go': `${RES}/bin/wireguard-go` };
const INSTALLED = '/Library/Application Support/Novrin VPN/bin';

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
test('osascript: the privileged command, quoted for AppleScript, with the admin prompt', () => {
  const cmd = h.privilegedCommand(SOURCES, ['down']);
  const s = h.osascript(SOURCES, ['down']);
  assert.equal(s, `do shell script "${cmd.replace(/\\/g, '\\\\').replace(/"/g, '\\"')}" with administrator privileges with prompt "Novrin VPN needs your password to change the network."`);
  assert.equal(h.shellQuote("a'b"), `'a'\\''b'`);
  assert.throws(() => h.osascript({ ...SOURCES, wg: '/x/"; do shell script "id' }, ['down']));
});
test('privileged command: an emptied environment, then the install script; bash runs the installed helper without startup files', () => {
  const script = h.rootScript(SOURCES, ['down']);
  assert.equal(h.privilegedCommand(SOURCES, ['down']), `exec /usr/bin/env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin HOME=/var/root /bin/sh -c ${h.shellQuote(script)}`);
  assert.ok(script.endsWith(`; exec /bin/bash --noprofile --norc '${INSTALLED}/novrin-vpn-helper' 'down'`), script);
  assert.throws(() => h.privilegedCommand(SOURCES, ['down'], h.SUPPORT, '/x;id'));
});
test("osascript runs with only PATH from the app's environment", async () => {
  const seen = [];
  const fake = (file, args, opts, cb) => { seen.push({ file, args, opts }); cb(seen.length > 1 ? new Error('x') : null, 'ok', 'User canceled'); };
  assert.equal(await h.runAdmin(fake, SOURCES, ['down']), 'ok');
  await assert.rejects(h.runAdmin(fake, SOURCES, ['down']), e => e.stderr === 'User canceled');
  assert.equal(seen[0].file, '/usr/bin/osascript');
  assert.deepEqual(seen[0].args, ['-e', h.osascript(SOURCES, ['down'])]);
  assert.deepEqual(seen[0].opts.env, { PATH: '/usr/bin:/bin:/usr/sbin:/sbin' });
});
test('privileged command: installs into the root-owned bin/, then runs the installed helper, never the bundle copy', () => {
  const cmd = h.rootScript(SOURCES, ['down']);
  assert.ok(cmd.startsWith(`mkdir -p '${INSTALLED}' && chown root:wheel '/Library/Application Support/Novrin VPN' '${INSTALLED}' && chmod 0755 `), cmd);
  for (const [name, src] of Object.entries(SOURCES)) {
    const dst = `'${INSTALLED}/${name}'`, tmp = `'${INSTALLED}/.${name}.new'`;
    assert.ok(cmd.includes(`{ cmp -s '${src}' ${dst} || { cp '${src}' ${tmp} && chown root:wheel ${tmp} && chmod 0755 ${tmp} && mv -f ${tmp} ${dst}; }; }`), name);
    // The bundle's files are only ever read (cmp, cp), never run.
    const uses = cmd.split(`'${src}'`).slice(0, -1).map(before => before.match(/(cmp -s|cp) $/)?.[1]);
    assert.deepEqual(uses, ['cmp -s', 'cp'], `${name}: ${uses}`);
  }
  assert.ok(cmd.indexOf('mv -f') < cmd.indexOf('; exec '), 'installed before it runs');
});
test('paths with parentheses ("Novrin VPN (1).app") are taken and quoted', () => {
  const res = '/Applications/Novrin VPN (1).app/Contents/Resources';
  const s = h.osascript({ 'novrin-vpn-helper': `${res}/novrin-vpn-helper`, wg: `${res}/bin/wg`, 'wireguard-go': `${res}/bin/wireguard-go` },
    h.killswitchOnArgs('/Users/a/Novrin VPN (1)/r.pf', 501));
  const script = h.rootScript({ 'novrin-vpn-helper': `${res}/novrin-vpn-helper`, wg: `${res}/bin/wg`, 'wireguard-go': `${res}/bin/wireguard-go` },
    h.killswitchOnArgs('/Users/a/Novrin VPN (1)/r.pf', 501));
  assert.ok(script.includes(`cmp -s '${res}/novrin-vpn-helper'`));
  assert.ok(script.endsWith(`exec /bin/bash --noprofile --norc '${INSTALLED}/novrin-vpn-helper' 'killswitch-on' '--rules' '/Users/a/Novrin VPN (1)/r.pf' '--uid' '501'`));
  assert.ok(s.endsWith(`'" with administrator privileges with prompt "Novrin VPN needs your password to change the network."`), s);
  assert.throws(() => h.osascript({ ...SOURCES, 'novrin-vpn-helper': '/x/$(id)' }, ['down']));
});
test('privileged command, run with stand-ins under a test folder: installs when missing or different, not when equal', () => {
  const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'novrin-vpn-install-')));
  try {
    const src = path.join(root, 'app'); const stubs = path.join(root, 'stubs'); const support = path.join(root, 'Novrin VPN'); const bin = path.join(support, 'bin');
    fs.mkdirSync(src); fs.mkdirSync(stubs);
    // chown: logged only (root:wheel needs root). The bundle's helper is not even executable: only the installed copy can run.
    fs.writeFileSync(path.join(stubs, 'chown'), `#!/bin/bash\necho "$*" >> "${root}/chown.log"\n`, { mode: 0o755 });
    fs.copyFileSync(path.join(__dirname, '..', 'resources', 'novrin-vpn-helper'), path.join(src, 'novrin-vpn-helper'));
    fs.chmodSync(path.join(src, 'novrin-vpn-helper'), 0o644);
    fs.writeFileSync(path.join(src, 'wg'), 'wg 1\n', { mode: 0o644 });
    fs.writeFileSync(path.join(src, 'wireguard-go'), 'wireguard-go 1\n', { mode: 0o644 });
    const sources = Object.fromEntries(['novrin-vpn-helper', 'wg', 'wireguard-go'].map(n => [n, path.join(src, n)]));
    const run = () => {
      fs.rmSync(path.join(root, 'chown.log'), { force: true });
      // A caller's PATH (the wrapper replaces it): the install works with or without env -i, so only the
      // BASH_ENV check below depends on it.
      const r = spawnSync('/bin/sh', ['-c', h.privilegedCommand(sources, ['version'], support, `${stubs}:/usr/bin:/bin`)],
        { encoding: 'utf8', env: { PATH: `${stubs}:/usr/bin:/bin` } });
      assert.equal(r.status, 0, r.stderr);
      assert.equal(r.stdout, '1\n', 'the installed helper ran');
      return fs.existsSync(path.join(root, 'chown.log')) ? fs.readFileSync(path.join(root, 'chown.log'), 'utf8') : '';
    };
    const ino = n => fs.statSync(path.join(bin, n)).ino;
    let chowned = run();
    for (const n of Object.keys(sources)) {
      assert.equal(fs.readFileSync(path.join(bin, n), 'utf8'), fs.readFileSync(sources[n], 'utf8'), n);
      assert.equal(fs.statSync(path.join(bin, n)).mode & 0o777, 0o755, n);
      assert.ok(chowned.includes(`root:wheel ${bin}/.${n}.new\n`), `${n} made root's before it is moved in`);
    }
    for (const d of [support, bin]) assert.equal(fs.statSync(d).mode & 0o777, 0o755, d);
    assert.ok(chowned.startsWith(`root:wheel ${support} ${bin}\n`));
    assert.deepEqual(fs.readdirSync(bin).sort(), ['novrin-vpn-helper', 'wg', 'wireguard-go'], 'no temp file left');
    const before = Object.fromEntries(Object.keys(sources).map(n => [n, ino(n)]));
    chowned = run();
    assert.equal(chowned, `root:wheel ${support} ${bin}\n`, 'equal bytes: nothing installed again');
    for (const n of Object.keys(sources)) assert.equal(ino(n), before[n], `${n} left as it was`);
    fs.writeFileSync(sources.wg, 'wg 2\n');
    fs.rmSync(path.join(bin, 'wireguard-go'));
    chowned = run();
    assert.equal(fs.readFileSync(path.join(bin, 'wg'), 'utf8'), 'wg 2\n', 'different bytes: installed again');
    assert.notEqual(ino('wg'), before.wg);
    assert.equal(fs.readFileSync(path.join(bin, 'wireguard-go'), 'utf8'), 'wireguard-go 1\n', 'missing: installed again');
    assert.equal(ino('novrin-vpn-helper'), before['novrin-vpn-helper'], 'the unchanged helper is left as it was');
    assert.ok(!chowned.includes('novrin-vpn-helper.new'));
    // The caller's BASH_ENV: bash would run it (the control), the privileged command never does.
    const marker = path.join(root, 'marker'), bashEnv = path.join(root, 'bash-env.sh');
    fs.writeFileSync(bashEnv, `: > '${marker}'\n`);
    const env = { PATH: `${stubs}:/usr/bin:/bin`, BASH_ENV: bashEnv, HOME: root };
    spawnSync('/bin/bash', [path.join(bin, 'novrin-vpn-helper'), 'version'], { env });
    assert.ok(fs.existsSync(marker), 'control: bash runs BASH_ENV');
    fs.rmSync(marker);
    const r = spawnSync('/bin/sh', ['-c', h.privilegedCommand(sources, ['version'], support, `${stubs}:/usr/bin:/bin`)], { encoding: 'utf8', env });
    assert.equal(r.stdout, '1\n', r.stderr);
    assert.ok(!fs.existsSync(marker), "the caller's BASH_ENV never runs");
  } finally { fs.rmSync(root, { recursive: true, force: true }); }
});
test('a cancelled password prompt is recognised', () => {
  assert.ok(h.cancelled({ stderr: 'execution error: User canceled. (-128)' }));
  assert.ok(!h.cancelled({ stderr: 'novrin-vpn-helper: pf refused' }));
});
