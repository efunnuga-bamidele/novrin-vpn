'use strict';
// The window's motion: ui.js's curves and timings (from the Linux kit) and the CSS that uses them.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const U = require('../src/renderer/ui');

const dir = path.join(__dirname, '../src/renderer');
const css = fs.readFileSync(path.join(dir, 'style.css'), 'utf8');
const html = fs.readFileSync(path.join(dir, 'index.html'), 'utf8');
const sec = ms => `${ms / 1000}s`.replace(/^0\./, '.');

test('ui: Qt curves end where they should; the springs overshoot', () => {
  for (const f of Object.values(U.EASINGS)) { assert.ok(Math.abs(f(0)) < 1e-12); assert.ok(Math.abs(f(1) - 1) < 1e-12); }
  const peak = name => Math.max(...[...Array(100)].map((_, i) => U.EASINGS[name](i / 100)));
  assert.ok(peak('outBack') > 1.09);
  assert.ok(peak('outBack12') > 1.05 && peak('outBack12') < peak('outBack'));
  assert.ok(Math.abs(U.EASINGS.inOutSine(0.5) - 0.5) < 1e-12);
  assert.match(U.cssEasing('outCubic'), /^linear\(0, 0\.1199, .*, 1\)$/);
  assert.equal(U.cssVar('outBack12'), '--ease-out-back-12');
  for (const t of Object.values(U.TIMING)) assert.ok(U.EASINGS[t.ease], t.from);
});

test('ui: the timings are the Linux tokens (Tokens.qml:212-231)', () => {
  const T = U.TIMING;
  assert.deepEqual([T.hover.ms, T.press.ms, T.ringStep.ms, T.labelPop.ms, T.face.ms, T.layout.ms, T.hero.ms],
    [200, 250, 450, 450, 500, 750, 900]);
  assert.deepEqual([T.ripple.ms, T.rippleStagger.ms, T.breathe.ms, T.float.ms, T.drift.ms, T.turn.ms, T.dotPulse.ms],
    [2100, 700, 3600, 6000, 24000, 5000, 500]);
  assert.equal(U.rippleCycle(), 3500);
  assert.deepEqual(['idle', 'connecting', 'connected'].map(U.progress), [0, 0.62, 1]);
});

test('ui: the CSS curves are the ones ui.js samples, and nothing else eases', () => {
  for (const name of Object.keys(U.EASINGS)) {
    const v = `${U.cssVar(name)}: ${U.cssEasing(name)};`;
    assert.ok(css.includes(v), v);
  }
  assert.doesNotMatch(css, /cubic-bezier|(?<![-\w])ease-in-out(?![-\w])|var\(--ease\)|var\(--spring\)/);
});

test('ui: each animation in the CSS has its Linux duration and curve', () => {
  const T = U.TIMING;
  const rules = [
    ['hover', `--t-hover: ${T.hover.ms}ms`], ['press', `--t-press: ${T.press.ms}ms`],
    ['ringStep', `--t-ring-step: ${T.ringStep.ms}ms`], ['labelPop', `--t-label-pop: ${T.labelPop.ms}ms`],
    ['face', `--t-face: ${T.face.ms}ms`], ['layout', `--t-layout: ${T.layout.ms}ms`], ['hero', `--t-hero: ${T.hero.ms}ms`],
    ['drift', `drift ${sec(T.drift.ms)} var(--ease-in-out-sine) infinite alternate`],
    ['dotPulse', `pulse ${sec(T.dotPulse.ms)} var(--ease-in-out-sine) infinite alternate`],
    ['ripple', `ripple-grow ${sec(U.rippleCycle())} var(--ease-out-cubic) infinite, ripple-fade ${sec(U.rippleCycle())} var(--ease-linear) infinite`],
    ['rippleStagger', `.ripple-2 { animation-delay: ${sec(T.rippleStagger.ms)}; }`],
    ['rippleStagger', `.ripple-3 { animation-delay: ${sec(2 * T.rippleStagger.ms)}; }`],
    ['breathe', `breathe ${sec(T.breathe.ms / 2)} var(--ease-in-out-sine) infinite alternate`],
    ['float', `float ${sec(T.float.ms / 2)} var(--ease-in-out-sine) infinite alternate`],
    ['ringStep', 'stroke-dashoffset var(--t-ring-step) var(--ease-out-cubic)'],
    ['switchKnob', 'transform var(--t-press) var(--ease-out-back-12)'],
    ['press', 'transform var(--t-press) var(--ease-out-back)'],
    ['face', '.face-bg { position: absolute; inset: 0; border-radius: 50%; opacity: 0; transition: opacity var(--t-face) var(--ease-linear)'],
    ['hero', '.hero-bg { position: absolute; inset: 0; opacity: 0; transition: opacity var(--t-hero) var(--ease-linear)'],
    ['labelPop', 'label-pop var(--t-label-pop) var(--ease-out-back-12), label-fade var(--t-label-pop) var(--ease-linear)'],
    ['layout', 'min-height var(--t-layout) var(--ease-out-back-12)'], ['layout', 'gap var(--t-layout) var(--ease-out-back-12)'],
    ['sheet', 'opacity var(--t-fade) var(--ease-out-cubic), overlay var(--t-fade) allow-discrete'],
  ];
  for (const [k, rule] of rules) { assert.ok(U.TIMING[k], k); assert.ok(css.includes(rule), `${k}: ${rule}`); }
  assert.ok(css.includes('--t-fade: 300ms'));
  // The ripple grows for TIMING.ripple of its cycle, then waits.
  assert.ok(css.includes(`${Math.round((100 * U.TIMING.ripple.ms) / U.rippleCycle())}%, 100% { transform: scale(1.9); }`));
  assert.ok(css.includes('0% { transform: scale(.95); }') && css.includes('0% { opacity: .9; }'));
  assert.ok(css.includes('@keyframes breathe { from { transform: scale(1); opacity: .85; } to { transform: scale(1.06); opacity: 1; } }'));
  assert.ok(css.includes('@keyframes float { from { transform: translateY(-4px); } to { transform: translateY(4px); } }'));
  assert.ok(css.includes('@keyframes pulse { from { opacity: 1; } to { opacity: .35; } }'));
  // Keyframes move only transform and opacity.
  for (const [, body] of css.matchAll(/@keyframes [\w-]+ \{(.*)\}\s*$/gm)) {
    for (const [, prop] of body.matchAll(/([a-z-]+):/g)) assert.ok(['transform', 'opacity'].includes(prop), prop);
  }
});

test('ui: reduced motion stops every loop and makes every change instant', () => {
  const m = css.match(/@media \(prefers-reduced-motion: reduce\) \{([^}]*)\}/);
  assert.ok(m);
  assert.match(m[1], /animation: none !important/);
  assert.match(m[1], /transition-duration: 1ms !important/);
});

test('ui: the globe turns its six meridians a half-turn apart, fainter at the rim', () => {
  const m0 = U.meridians(0);
  assert.equal(m0.length, 6);
  for (const m of m0) { assert.ok(m.rx >= 0 && m.rx <= 1); assert.ok(m.opacity >= 0.35 - 1e-9 && m.opacity <= 1 + 1e-9); }
  assert.ok(Math.abs(m0[0].rx - 1) < 1e-12 && m0[0].other);               // lon -90 degrees: at the rim
  assert.ok(Math.abs(m0[3].rx) < 1e-12 && Math.abs(m0[3].opacity - 1) < 1e-12); // lon 0: the middle
  U.meridians(Math.PI + 0.3).forEach((m, i) => assert.ok(Math.abs(m.rx - U.meridians(0.3)[i].rx) < 1e-9)); // a half-turn repeats
  const q = U.meridians(Math.PI / 12);
  assert.notDeepEqual(q, m0);
  assert.equal(U.phaseAt(0), 0);
  assert.ok(Math.abs(U.phaseAt(U.TIMING.turn.ms / 2) - Math.PI) < 1e-12);
  assert.equal(U.phaseAt(U.TIMING.turn.ms), 0);
  assert.equal(U.meridianPath({ rx: 0.5, other: false }, 100, 100, 62), 'M100 38A31 62 0 0 1 100 162');
  assert.equal(U.meridianPath({ rx: 0.5, other: true }, 100, 100, 62), 'M100 38A31 62 0 0 0 100 162');
});

test('ui: the page loads ui.js and has what the motion moves', () => {
  assert.ok(html.indexOf('src="ui.js"') > 0 && html.indexOf('src="ui.js"') < html.indexOf('src="app.js"'));
  assert.equal((html.match(/class="ripple ripple-\d"/g) || []).length, 3);
  assert.equal((html.match(/<svg class="meridians"[^>]*>(<path\/>){6}<\/svg>/g) || []).length, 2);
  assert.match(html, /class="ring-arc"[^>]*pathLength="1"/);
  assert.equal((html.match(/class="face-bg face-(idle|connecting|connected)"/g) || []).length, 3);
  assert.ok(html.includes(`content="default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:"`));
  assert.ok(fs.existsSync(path.join(dir, 'images/globe-turning.svg')));
});
