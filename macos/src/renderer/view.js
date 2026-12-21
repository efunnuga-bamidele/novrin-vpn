// What the pages say, from the app's state (appstate.view() in main): the hero's lines, the round
// action, the tiles' captions, the popover's lines and the profiles sheet's rows. Plain functions
// with no DOM, so the tests load this file from node; the page loads it as a script (NovrinView).
// The wording follows Novrin VPN on Linux (FullView.qml). Original Novrin work.
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.NovrinView = factory();
}(typeof self !== 'undefined' ? self : this, function () {
  'use strict';

  const STYLES = ['novrin', 'violet', 'emerald', 'ember'];
  const STYLE_NAMES = { novrin: 'Novrin', violet: 'Violet', emerald: 'Emerald', ember: 'Ember' };
  const EMPTY = 'Add your home server: on your Novrin Server PC open Novrin VPN → Add a device, then import the .conf file it made, or drop it here.';
  const BLOCKING = 'The kill switch is blocking the internet until the VPN connects.';

  // The host of host:port (an IPv6 host comes in brackets).
  function host(endpoint) {
    const e = endpoint || '';
    const v6 = e.match(/^\[(.*)\](:\d+)?$/);
    return v6 ? v6[1] : e.replace(/:\d+$/, '');
  }

  // "mm:ss" since a time (seconds), "h:mm:ss" from an hour on; "" without a start.
  function elapsed(since, now) {
    if (typeof since !== 'number' || !isFinite(since)) return '';
    const s = Math.max(0, Math.floor(now - since));
    const two = n => (n < 10 ? '0' : '') + n;
    const h = Math.floor(s / 3600);
    return (h > 0 ? `${h}:${two(Math.floor(s / 60) % 60)}` : two(Math.floor(s / 60))) + ':' + two(s % 60);
  }

  const plural = (n, one, many) => `${n} ${n === 1 ? one : many}`;
  // The kill switch is blocking while it is on and no tunnel is up.
  const blocking = v => v.killswitch === 'on' && v.state !== 'connected';

  // On, but the helper could not put it in force at boot: never shown as off, nor as blocking.
  const failed = v => v.killswitch === 'failed';

  // The hero card: its mode (the gradient), the chip's word and three lines.
  function hero(v, now) {
    const mode = v.state;
    const overline = mode === 'connected' ? 'Connected' : mode === 'connecting' ? 'Connecting' : 'Off';
    const none = v.profiles.length === 0;
    const headline = mode === 'connected' ? `Connected · ${v.profile}`
      : mode === 'connecting' ? 'Connecting…'
      : none ? 'No server added yet' : 'Not connected';
    const subline = mode !== 'off' ? (v.server ? `Exit: ${host(v.server)}` : '')
      : none ? EMPTY
      : v.connectProfile ? `Profile: ${v.connectProfile}` : '';
    const detail = mode === 'connected' ? `WireGuard · connected for ${elapsed(v.since, now)}`
      : mode === 'connecting' ? 'Your Mac asks for your password to start the tunnel.'
      : blocking(v) ? BLOCKING : '';
    return { mode, overline, headline, subline, detail };
  }

  // The round action (and the popover's pill): what it says, what it does, whether it can be pressed.
  // repair: the window's "Restore network settings" button, while off with DNS servers left to put back.
  function action(v) {
    if (v.state === 'connecting') return { mode: 'connecting', label: 'Connecting…', action: '', disabled: true, repair: null };
    if (v.state === 'connected') {
      const stopping = v.busy === 'disconnect';
      return { mode: 'connected', label: stopping ? 'Disconnecting…' : 'Disconnect', action: 'disconnect', disabled: !!v.busy, repair: null };
    }
    const repair = v.dnsSaved
      ? { label: v.busy === 'repair' ? 'Restoring…' : 'Restore network settings', action: 'repair', disabled: !!v.busy } : null;
    return { mode: 'idle', label: 'Connect', action: 'connect', disabled: !!v.busy || !v.connectProfile, repair };
  }

  // The four tiles of Home.
  function tiles(v) {
    const n = v.profiles.length;
    const up = v.state === 'connected';
    return {
      profiles: { status: n ? plural(n, 'profile', 'profiles') : 'None yet', kind: n ? 'ok' : 'off' },
      killswitch: {
        on: v.killswitch === 'on' || failed(v), disabled: !!v.busy,
        status: failed(v) ? v.killswitchWarning : blocking(v) ? 'Blocking the internet' : 'Blocks the internet if the tunnel drops',
        kind: failed(v) || blocking(v) ? 'attn' : v.killswitch === 'on' ? 'ok' : 'off',
        ...(failed(v) ? { retry: { label: 'Try again', action: 'killswitch', args: { on: true }, disabled: !!v.busy } } : {}),
      },
      reconnect: {
        on: !!v.settings.reconnectLast,
        status: v.settings.lastProfile ? `Last: ${v.settings.lastProfile}` : 'Nothing yet',
        kind: '',
      },
      server: {
        status: up ? host(v.server) : v.state === 'connecting' ? 'Connecting…' : 'Not connected',
        kind: up ? 'ok' : v.state === 'connecting' ? 'connecting' : 'off',
        rows: up ? [['Handshake', v.handshakeText], ['Received', v.rxText], ['Sent', v.txText]] : [],
      },
    };
  }

  // The popover: a status dot, a state line and a line under it.
  function compact(v, now) {
    const h = hero(v, now);
    const dot = failed(v) ? 'attn' : v.state === 'connected' ? 'ok' : v.state === 'connecting' ? 'connecting' : blocking(v) ? 'attn' : 'off';
    const line = v.state === 'connected' ? 'Connected' : h.headline;
    const sub = v.state === 'off' ? (v.profiles.length ? h.subline : '')
      : `${v.profile}${v.server ? ` · exit ${host(v.server)}` : ''}`;
    const detail = v.state === 'connected' ? `WireGuard · ${elapsed(v.since, now)}` : '';
    const hint = failed(v) ? v.killswitchWarning : v.state !== 'off' ? '' : blocking(v) ? BLOCKING : v.profiles.length ? '' : 'Open Novrin VPN to import a profile.';
    return { dot, line, sub, detail, hint };
  }

  // The rows of the Profiles sheet.
  function profileRows(v) {
    return v.profiles.map(p => {
      const current = v.state !== 'off' && v.profile === p.name;
      return { name: p.name, host: host(p.endpoint), current,
        canConnect: v.state === 'off' && !v.busy, canRemove: !current && !v.busy };
    });
  }

  // A message from an action: attention when it failed (a dismissed password prompt is not a failure).
  const tone = r => (r && r.ok === false && !r.cancelled ? 'attn' : 'calm');
  // Only .conf files are offered for import by drag and drop.
  const isConf = name => /\.conf$/i.test(name || '');
  // The page is the popover or the window (?view=popover|main); the window by default.
  const viewKind = search => (new URLSearchParams(search || '').get('view') === 'popover' ? 'popover' : 'main');
  const styleOf = settings => (settings && STYLES.includes(settings.colourStyle) ? settings.colourStyle : 'novrin');

  return { STYLES, STYLE_NAMES, host, elapsed, hero, action, tiles, compact, profileRows, tone, isConf, viewKind, styleOf };
}));
