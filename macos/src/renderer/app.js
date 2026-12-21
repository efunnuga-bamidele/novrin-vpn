// A placeholder page over window.vpn (see preload.js): enough to drive every action.
'use strict';
const $ = id => document.getElementById(id);
let current = null;

function render(s) {
  current = s;
  $('status').textContent = s.state === 'connected' ? `Connected to ${s.profile} (${s.server})`
    : s.state === 'connecting' ? `Connecting to ${s.profile}…` : 'Off';
  $('detail').textContent = s.state === 'connected' ? `Handshake ${s.handshakeText} · received ${s.rxText} · sent ${s.txText}` : '';
  $('message').textContent = s.message || '';
  $('connect').disabled = !!s.busy || s.state !== 'off' || !s.connectProfile;
  $('connect').textContent = s.connectProfile ? `Connect to ${s.connectProfile}` : 'Connect';
  $('disconnect').disabled = !!s.busy || s.state !== 'connected';
  $('killswitch').checked = s.killswitch === 'on';
  $('killswitch').disabled = !!s.busy;
  $('reconnectLast').checked = s.settings.reconnectLast;
  $('openAtLogin').checked = s.settings.openAtLogin;
  $('open').hidden = new URLSearchParams(location.search).get('view') === 'main';
  const ul = $('profiles');
  ul.replaceChildren(...s.profiles.map(p => {
    const li = document.createElement('li');
    li.textContent = `${p.name} (${p.endpoint}) `;
    const c = document.createElement('button'); c.textContent = 'Connect'; c.disabled = !!s.busy || s.state !== 'off';
    c.onclick = () => act('connect', { name: p.name });
    const r = document.createElement('button'); r.textContent = 'Remove'; r.onclick = () => act('remove', { name: p.name });
    li.append(c, r);
    return li;
  }));
}
async function act(action, args) {
  const r = await window.vpn.invoke(action, args);
  render(r.state);
}

$('connect').onclick = () => act('connect', {});
$('disconnect').onclick = () => act('disconnect');
$('killswitch').onchange = e => act('killswitch', { on: e.target.checked });
$('import').onclick = () => act('import', {});
$('reconnectLast').onchange = e => act('settings', { reconnectLast: e.target.checked });
$('openAtLogin').onchange = e => act('settings', { openAtLogin: e.target.checked });
$('open').onclick = () => act('openWindow');
$('quit').onclick = () => act('quit');

const drop = $('drop');
drop.addEventListener('dragover', e => { e.preventDefault(); drop.classList.add('over'); });
drop.addEventListener('dragleave', () => drop.classList.remove('over'));
drop.addEventListener('drop', async e => {
  e.preventDefault(); drop.classList.remove('over');
  for (const f of e.dataTransfer.files) await act('import', { path: window.vpn.pathForFile(f) });
});

window.vpn.onStatus(render);
act('state');
