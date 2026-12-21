'use strict';
// Novrin VPN for Mac: the window's motion (no DOM), ported from the Linux plasmoid's kit
// (contents/ui/kit/*.qml, FullView.qml) so node --test can pin it. Loaded by index.html as a plain
// script (window.ui) and by the tests via require. Original Novrin work.
(function (root) {
  // --- easing: Qt's curves, sampled into CSS linear() so the CSS moves like the QML -------------------
  const outBack = s => t => { const u = t - 1; return u * u * ((s + 1) * u + s) + 1; };
  const EASINGS = {
    linear: t => t,
    outCubic: t => { const u = t - 1; return u * u * u + 1; },            // Tokens.easeDecelerate
    inOutSine: t => -0.5 * (Math.cos(Math.PI * t) - 1),
    outBack: outBack(1.70158),                                           // Tokens.easeSpring, Qt's overshoot
    outBack12: outBack(1.2),                                             // easeSpring with springOvershoot 1.2
  };
  /** A CSS linear() easing of n + 1 samples of a named Qt curve. */
  function cssEasing(name, n = 24) {
    const f = EASINGS[name];
    const pts = [];
    for (let i = 0; i <= n; i++) pts.push(+f(i / n).toFixed(4));
    return `linear(${pts.join(', ')})`;
  }
  /** The CSS custom property of a curve: outBack12 -> --ease-out-back-12. */
  const cssVar = name => `--ease-${name.replace(/[A-Z0-9]+/g, m => `-${m.toLowerCase()}`)}`;

  // --- timing: every animation, its duration (ms), curve and where it comes from (kit/ unless named) -----
  const TIMING = {
    hover: { ms: 200, ease: 'linear', from: 'Tokens.qml:215; NovrinSwitch.qml:32 (switch fill fade)' },
    press: { ms: 250, ease: 'outBack', from: 'Tokens.qml:216; RoundAction.qml:110-111 (face 0.95 pressed, 1.04 hover)' },
    switchKnob: { ms: 250, ease: 'outBack12', from: 'NovrinSwitch.qml:61-65 (knob x, overshoot 1.2)' },
    sheet: { ms: 300, ease: 'outCubic', from: 'FullView.qml:382 (sheet opacity, durationFade)' },
    ringStep: { ms: 450, ease: 'outCubic', from: 'RoundAction.qml:28-29 (progress ring)' },
    labelPop: { ms: 450, ease: 'outBack12', from: 'RoundAction.qml:170-175 (scale 0.7 to 1; opacity 0 to 1 linear)' },
    face: { ms: 500, ease: 'linear', from: 'RoundAction.qml:123 (face cross-fade)' },
    layout: { ms: 750, ease: 'outBack12', from: 'FullView.qml:602,611 (tile gap 16 to 10, hero height +24)' },
    hero: { ms: 900, ease: 'linear', from: 'HeroCard.qml:38,122 (face cross-fade, globe opacity)' },
    ripple: { ms: 2100, ease: 'outCubic', from: 'HeroCard.qml:76-85 (scale 0.95 to 1.9; opacity 0.9 to 0 linear)' },
    rippleStagger: { ms: 700, ease: 'linear', from: 'Tokens.qml:227' },
    breathe: { ms: 3600, ease: 'inOutSine', from: 'HeroCard.qml:212-222, RoundAction.qml:186-196 (half each way)' },
    float: { ms: 6000, ease: 'inOutSine', from: 'HeroCard.qml:225-230 (-4 to 4 px, half each way)' },
    turn: { ms: 5000, ease: 'linear', from: 'HeroCard.qml:232-237, GlobeEmblem.qml (meridians turn)' },
    drift: { ms: 24000, ease: 'inOutSine', from: 'NovrinBackdrop.qml:95-104 (-40 to 40 px each way)' },
    dotPulse: { ms: 500, ease: 'inOutSine', from: 'StatusDot.qml:62-67 (opacity 1 to 0.35 each way)' },
  };
  const ease = name => EASINGS[TIMING[name].ease];
  /** A whole ripple cycle: its pause before, the ripple, its pause after (HeroCard.qml:79-84). */
  const rippleCycle = () => TIMING.ripple.ms + 2 * TIMING.rippleStagger.ms;

  // --- the round action's progress ring (FullView.qml:805) --------------------------------------------
  /** 0 off, 1 connected; part way while connecting. */
  const progress = mode => (mode === 'connected' ? 1 : mode === 'connecting' ? 0.62 : 0);

  // --- the globe turning (GlobeEmblem.qml:73-86): six meridians a sixth of a half-turn apart ------------
  /** At phase (radians) per meridian: its half-width as a share of the radius, which half it draws
   * (left when other) and its opacity, fainter towards the rim. */
  function meridians(phase) {
    const out = [];
    for (let i = 0; i < 6; i++) {
      const lon = ((((phase + i * Math.PI / 6) % Math.PI) + Math.PI) % Math.PI) - Math.PI / 2;
      out.push({ rx: Math.abs(Math.sin(lon)), other: lon < 0, opacity: 0.35 + 0.65 * Math.cos(lon) });
    }
    return out;
  }
  /** A meridian's front half as an SVG path on a sphere at cx, cy of radius r. */
  function meridianPath(m, cx, cy, r) {
    const rx = Math.max(0.01, m.rx * r);
    return `M${cx} ${cy - r}A${+rx.toFixed(2)} ${r} 0 0 ${m.other ? 0 : 1} ${cx} ${cy + r}`;
  }
  /** The phase at t ms into turning. */
  const phaseAt = t => ((t % TIMING.turn.ms) / TIMING.turn.ms) * 2 * Math.PI;

  const api = { EASINGS, cssEasing, cssVar, TIMING, ease, rippleCycle, progress, meridians, meridianPath, phaseAt };
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.ui = api;
}(typeof window === 'undefined' ? globalThis : window));
