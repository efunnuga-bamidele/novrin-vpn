// The window and the popover over window.vpn (preload.js): invoke(action, args) → { ok, message,
// cancelled, state }, onStatus(state) and pathForFile(file). What the lines say comes from view.js
// (NovrinView); this file only puts it on the page and sends the actions. Original Novrin work.
'use strict';
const V = window.NovrinView;
const $ = id => document.getElementById(id);
const KIND = V.viewKind(location.search);
const GLOBE = { off: 'images/globe-off.svg', connecting: 'images/globe.svg', connected: 'images/globe-connected.svg' };
const SWATCH = { novrin: ['#4a6cf0', '#14a89a'], violet: ['#9d6bff', '#c026d3'], emerald: ['#34d399', '#0f766e'], ember: ['#fb923c', '#d97706'] };
const nowSec = () => Date.now() / 1000;

let current = null;
// The message line: its text, its tone, and the text the person closed (hidden until it changes).
const note = { text: '', tone: 'calm', closed: '' };

const text = (el, s) => { if (el.textContent !== s) el.textContent = s; };
const setSrc = (img, src) => { if (img.getAttribute('src') !== src) img.setAttribute('src', src); };
const setSwitch = (el, on, disabled) => { el.setAttribute('aria-checked', String(!!on)); el.disabled = !!disabled; };
function tileStatus(tile, status, kind) {
  const dot = tile.querySelector('.tile-status .dot');
  if (dot) dot.dataset.kind = kind || '';
  text(tile.querySelector('.tile-status span:last-child'), status);
}

// --- Rendering -------------------------------------------------------------------------------------
function render(v) {
  current = v;
  document.documentElement.dataset.style = V.styleOf(v.settings);
  if (v.message !== note.text) { note.text = v.message; note.closed = ''; if (!v.message) note.tone = 'calm'; }
  renderNote();
  if (KIND === 'popover') renderPopover(v); else renderWindow(v);
}
function renderNote() {
  for (const el of document.querySelectorAll('.note')) {
    el.hidden = !note.text || note.closed === note.text;
    el.dataset.tone = note.tone;
    text(el.querySelector('.note-text'), note.text);
  }
}
function renderClock() {
  if (!current || current.state !== 'connected') return;
  if (KIND === 'popover') text($('pop-detail'), V.compact(current, nowSec()).detail);
  else text($('detail'), V.hero(current, nowSec()).detail);
}

function renderWindow(v) {
  const h = V.hero(v, nowSec());
  $('hero').dataset.mode = h.mode;
  $('hero').querySelector('.chip .dot').dataset.kind = h.mode === 'connected' ? 'ok' : h.mode === 'connecting' ? 'connecting' : 'off';
  text($('overline'), h.overline); text($('headline'), h.headline); text($('subline'), h.subline); text($('detail'), h.detail);
  setSrc($('globe'), GLOBE[h.mode]);

  const t = V.tiles(v);
  tileStatus($('tile-profiles'), t.profiles.status, t.profiles.kind);
  tileStatus($('tile-kill'), t.killswitch.status, t.killswitch.kind);
  setSwitch($('kill-switch'), t.killswitch.on, t.killswitch.disabled);
  tileStatus($('tile-reconnect'), t.reconnect.status, t.reconnect.kind);
  setSwitch($('reconnect-switch'), t.reconnect.on, false);
  tileStatus($('tile-server'), t.server.status, t.server.kind);
  const rows = $('tile-server').querySelector('.tile-rows');
  rows.replaceChildren(...t.server.rows.flatMap(([k, val]) => {
    const dt = document.createElement('dt'); dt.textContent = k;
    const dd = document.createElement('dd'); dd.textContent = val;
    return [dt, dd];
  }));

  const a = V.action(v);
  const round = $('round');
  round.dataset.mode = a.mode; round.dataset.action = a.action; round.disabled = a.disabled;
  text($('round-label'), a.label);
  const repair = $('repair');
  repair.hidden = !a.repair;
  repair.dataset.action = a.repair ? a.repair.action : ''; repair.disabled = !a.repair || a.repair.disabled;
  if (a.repair) text(repair, a.repair.label);

  renderProfiles(v);
  renderSettings(v);
}

function renderPopover(v) {
  const c = V.compact(v, nowSec()), h = V.hero(v, nowSec()), a = V.action(v);
  $('pop').dataset.mode = h.mode;
  text($('pop-overline'), h.overline);
  setSrc($('pop-globe'), GLOBE[h.mode]);
  $('pop-dot').dataset.kind = c.dot;
  text($('pop-line'), c.line); text($('pop-sub'), c.sub); text($('pop-detail'), c.detail); text($('pop-hint'), c.hint);
  const b = $('pop-action');
  b.dataset.mode = a.mode; b.dataset.action = a.action; b.disabled = a.disabled;
  text(b, a.label);
}

function renderProfiles(v) {
  const rows = V.profileRows(v);
  $('profiles-empty').hidden = rows.length > 0;
  $('profile-list').replaceChildren(...rows.map(r => {
    const li = document.createElement('li');
    li.setAttribute('aria-current', String(r.current));
    const who = document.createElement('div'); who.className = 'who';
    const name = document.createElement('p'); name.className = 'name';
    if (r.current) { const d = document.createElement('i'); d.className = 'dot'; d.dataset.kind = v.state === 'connected' ? 'ok' : 'connecting'; name.append(d); }
    name.append(r.name);
    const hostLine = document.createElement('p'); hostLine.className = 'host'; hostLine.textContent = r.host;
    who.append(name, hostLine);
    const connect = document.createElement('button');
    connect.className = 'pill small primary'; connect.textContent = 'Connect'; connect.disabled = !r.canConnect;
    connect.setAttribute('aria-label', `Connect to ${r.name}`);
    connect.onclick = () => { $('sheet-profiles').close(); act('connect', { name: r.name }); };
    const remove = document.createElement('button');
    remove.className = 'pill small'; remove.textContent = 'Remove…'; remove.disabled = !r.canRemove;
    remove.setAttribute('aria-label', `Remove ${r.name}`);
    remove.onclick = () => confirmRemove(r.name);
    li.append(who, connect, remove);
    return li;
  }));
}

function renderSettings(v) {
  const style = V.styleOf(v.settings);
  text($('style-name'), V.STYLE_NAMES[style]);
  const box = $('swatches');
  if (!box.children.length) {
    for (const s of V.STYLES) {
      const b = document.createElement('button');
      b.className = 'swatch'; b.dataset.style = s; b.setAttribute('role', 'radio');
      b.setAttribute('aria-label', V.STYLE_NAMES[s]); b.title = V.STYLE_NAMES[s];
      const i = document.createElement('i'); i.style.background = `linear-gradient(135deg, ${SWATCH[s][0]}, ${SWATCH[s][1]})`;
      b.append(i);
      b.onclick = () => act('settings', { colourStyle: s });
      box.append(b);
    }
  }
  for (const b of box.children) {
    const on = b.dataset.style === style;
    b.setAttribute('aria-checked', String(on)); b.tabIndex = on ? 0 : -1;
  }
  setSwitch($('login-switch'), v.settings.openAtLogin, false);
}

// --- Actions ---------------------------------------------------------------------------------------
async function act(action, args) {
  let r;
  try { r = await window.vpn.invoke(action, args); } catch { r = { ok: false, message: 'That did not work.', state: current }; }
  note.tone = V.tone(r);
  if (r.state) {
    if (action !== 'state' && r.message === note.text) note.closed = '';  // the same message again shows again
    render(r.state);
  }
  return r;
}
function showNote(message, tone) { note.text = message; note.tone = tone; note.closed = ''; renderNote(); }

let removing = '';
function confirmRemove(name) {
  removing = name;
  text($('remove-title'), `Remove ${name}?`);
  $('confirm-remove').showModal();
}
$('remove-yes').onclick = () => { $('confirm-remove').close(); if (removing) act('remove', { name: removing }); removing = ''; };

function openPage(page) {
  for (const id of ['sheet-profiles', 'sheet-settings']) if ($(id).open) $(id).close();
  if (page === 'profiles') $('sheet-profiles').showModal();
  if (page === 'settings') $('sheet-settings').showModal();
  for (const b of document.querySelectorAll('.rail-btn')) {
    if (b.dataset.open === page) b.setAttribute('aria-current', 'page'); else b.removeAttribute('aria-current');
  }
}
for (const id of ['sheet-profiles', 'sheet-settings']) $(id).addEventListener('close', () => {
  if (!$('sheet-profiles').open && !$('sheet-settings').open) openPage('home');
});
for (const b of document.querySelectorAll('[data-open]')) b.addEventListener('click', () => openPage(b.dataset.open));
for (const b of document.querySelectorAll('[data-close]')) b.addEventListener('click', () => b.closest('dialog').close());
// A click on the scrim (the dialog element itself, outside its content) closes it.
for (const d of document.querySelectorAll('dialog')) d.addEventListener('click', e => {
  if (e.target !== d) return;
  const r = d.getBoundingClientRect();
  if (e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom) d.close();
});
for (const b of document.querySelectorAll('.note-close')) b.addEventListener('click', () => { note.closed = note.text; renderNote(); });

$('tile-profiles').onclick = () => openPage('profiles');
$('import').onclick = () => act('import', {});
$('kill-switch').onclick = () => act('killswitch', { on: $('kill-switch').getAttribute('aria-checked') !== 'true' });
$('reconnect-switch').onclick = () => act('settings', { reconnectLast: $('reconnect-switch').getAttribute('aria-checked') !== 'true' });
$('login-switch').onclick = () => act('settings', { openAtLogin: $('login-switch').getAttribute('aria-checked') !== 'true' });
const runAction = b => () => { if (b.dataset.action) act(b.dataset.action, {}); };
$('round').onclick = runAction($('round'));
$('pop-action').onclick = runAction($('pop-action'));
$('repair').onclick = runAction($('repair'));
$('pop-open').onclick = () => act('openWindow');
$('pop-quit').onclick = () => act('quit');
// Arrow keys move between the colour swatches (a radio group).
$('swatches').addEventListener('keydown', e => {
  const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
  if (!step) return;
  e.preventDefault();
  const style = V.STYLES[(V.STYLES.indexOf(V.styleOf(current && current.settings)) + step + V.STYLES.length) % V.STYLES.length];
  act('settings', { colourStyle: style }).then(() => { const b = $('swatches').querySelector(`[data-style="${style}"]`); if (b) b.focus(); });
});

// --- Drag and drop a .conf file onto the window ------------------------------------------------------
let dragDepth = 0;
const hasFiles = e => e.dataTransfer && Array.from(e.dataTransfer.types || []).includes('Files');
document.addEventListener('dragenter', e => { if (!hasFiles(e) || KIND !== 'main') return; e.preventDefault(); dragDepth++; $('drop').hidden = false; });
document.addEventListener('dragover', e => { if (hasFiles(e)) e.preventDefault(); });
document.addEventListener('dragleave', () => { dragDepth = Math.max(0, dragDepth - 1); if (!dragDepth) $('drop').hidden = true; });
document.addEventListener('drop', async e => {
  e.preventDefault();
  dragDepth = 0; $('drop').hidden = true;
  if (KIND !== 'main') return;
  const files = Array.from(e.dataTransfer.files || []);
  const confs = files.filter(f => V.isConf(f.name));
  if (!confs.length) { if (files.length) showNote('Drop a .conf file to import it.', 'calm'); return; }
  for (const f of confs) await act('import', { path: window.vpn.pathForFile(f) });
});

// --- Start ---------------------------------------------------------------------------------------------
$(KIND === 'popover' ? 'pop' : 'app').hidden = false;
document.body.classList.add(KIND);
window.vpn.onStatus(render);
setInterval(renderClock, 1000);
act('state');
