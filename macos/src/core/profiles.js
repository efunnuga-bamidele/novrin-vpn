'use strict';
// Imported profiles, each encrypted (Electron safeStorage, backed by the login Keychain) in
// profiles/NAME.conf.enc, mode 0600, in a 0700 folder. index.json keeps each one's server, no key.
const fs = require('node:fs');
const path = require('node:path');
const { NAME_RE, ConfError, parseConf, summary } = require('./conf');

class ProfileStore {
  // crypto: { available(), encrypt(string) -> Buffer, decrypt(Buffer) -> string }
  constructor(dir, crypto) { this.dir = dir; this.crypto = crypto; this.index = path.join(dir, 'index.json'); }
  ensure() { fs.mkdirSync(this.dir, { recursive: true, mode: 0o700 }); fs.chmodSync(this.dir, 0o700); }
  readIndex() {
    try {
      const raw = JSON.parse(fs.readFileSync(this.index, 'utf8'));
      return Object.fromEntries(Object.entries(raw).filter(([n, v]) => NAME_RE.test(n) && v && typeof v.endpoint === 'string'));
    } catch { return {}; }
  }
  writeIndex(idx) {
    this.ensure();
    const tmp = `${this.index}.tmp`;
    fs.writeFileSync(tmp, JSON.stringify(idx, null, 2) + '\n', { mode: 0o600 });
    fs.renameSync(tmp, this.index);
  }
  file(name) { return path.join(this.dir, `${name}.conf.enc`); }
  list() {
    const idx = this.readIndex();
    return Object.keys(idx).sort().filter(n => fs.existsSync(this.file(n))).map(n => ({ name: n, endpoint: idx[n].endpoint }));
  }
  // A name from a file name: "home.conf" -> "home"; anything else becomes "_".
  static nameFrom(file) {
    const base = path.basename(file).replace(/\.conf$/i, '').replace(/[^A-Za-z0-9_.-]/g, '_').replace(/^[.-]+/, '').slice(0, 48);
    return base || 'profile';
  }
  add(name, text) {
    if (!NAME_RE.test(name)) throw new ConfError('A profile name is 1-48 letters, digits, _ . or -, not starting with . or -.');
    const conf = parseConf(text);
    if (!this.crypto.available()) throw new ConfError('The Keychain is not available, so the profile cannot be stored safely.');
    const idx = this.readIndex();
    if (idx[name]) throw new ConfError(`A profile named ${name} already exists. Remove it first, or choose another name.`);
    this.ensure();
    fs.writeFileSync(this.file(name), this.crypto.encrypt(text), { mode: 0o600 });
    idx[name] = { endpoint: summary(conf).endpoint };
    this.writeIndex(idx);
    return { name, endpoint: idx[name].endpoint };
  }
  read(name) {
    if (!NAME_RE.test(name) || !this.readIndex()[name]) throw new ConfError(`There is no profile named ${name}.`);
    return parseConf(this.crypto.decrypt(fs.readFileSync(this.file(name))));
  }
  remove(name) {
    const idx = this.readIndex();
    if (!NAME_RE.test(name) || !idx[name]) throw new ConfError(`There is no profile named ${name}.`);
    fs.rmSync(this.file(name), { force: true });
    delete idx[name];
    this.writeIndex(idx);
  }
}

module.exports = { ProfileStore };
