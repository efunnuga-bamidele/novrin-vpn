// Draws the menu-bar icons into assets/: a globe at 18 and 36 px, black (template: macOS tints it).
// trayOnTemplate is the filled globe (connected), trayOffTemplate its outline (off or connecting).
// Run: node scripts/make-icons.js
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');

function png(size, rgba) {
  const crcTable = Array.from({ length: 256 }, (_, n) => { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; return c >>> 0; });
  const crc = b => { let c = 0xffffffff; for (const x of b) c = crcTable[(c ^ x) & 255] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0; };
  const chunk = (type, body) => { const len = Buffer.alloc(4); len.writeUInt32BE(body.length); const tb = Buffer.concat([Buffer.from(type), body]);
    const c = Buffer.alloc(4); c.writeUInt32BE(crc(tb)); return Buffer.concat([len, tb, c]); };
  const ihdr = Buffer.alloc(13); ihdr.writeUInt32BE(size, 0); ihdr.writeUInt32BE(size, 4); ihdr[8] = 8; ihdr[9] = 6;
  const raw = Buffer.alloc(size * (size * 4 + 1));
  for (let y = 0; y < size; y++) rgba.copy(raw, y * (size * 4 + 1) + 1, y * size * 4, (y + 1) * size * 4);
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ihdr), chunk('IDAT', zlib.deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]);
}
// The globe in a 512 box: a circle, the equator and one meridian (an ellipse).
const C = 256, R = 220, RX = 96, W = 18;  // W: half a line's width
const lines = (x, y) => {
  const dx = x - C, dy = y - C, d = Math.hypot(dx, dy);
  const e = Math.hypot(dx / RX, dy / R);
  return Math.abs(dy) < W || Math.abs(e - 1) * RX < W || Math.abs(dx) < W;
};
const SHAPES = {
  off: (x, y) => { const d = Math.hypot(x - C, y - C); return Math.abs(d - (R - W)) < W || (d < R && lines(x, y)); },
  on: (x, y) => Math.hypot(x - C, y - C) < R && !lines(x, y) || Math.abs(Math.hypot(x - C, y - C) - (R - W)) < W,
};
function draw(size, shape) {
  const out = Buffer.alloc(size * size * 4), S = 4;
  for (let py = 0; py < size; py++) for (let px = 0; px < size; px++) {
    let hit = 0;
    for (let sy = 0; sy < S; sy++) for (let sx = 0; sx < S; sx++) {
      if (SHAPES[shape](((px + (sx + 0.5) / S) / size) * 512, ((py + (sy + 0.5) / S) / size) * 512)) hit++;
    }
    out.set([0, 0, 0, Math.round(255 * hit / (S * S))], (py * size + px) * 4);
  }
  return out;
}
const dir = path.join(__dirname, '..', 'assets');
fs.mkdirSync(dir, { recursive: true });
for (const [name, shape] of [['trayOnTemplate', 'on'], ['trayOffTemplate', 'off']]) {
  for (const [suffix, size] of [['', 18], ['@2x', 36]]) fs.writeFileSync(path.join(dir, `${name}${suffix}.png`), png(size, draw(size, shape)));
}
