// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode: generates the neutral GhostNode placeholder art that replaces the Mastodon logos, mascot,
// icons and preview image (stage R3, list: docs/branding.md and docs/upstream-patches.md).
// Own drawing (simple geometric ghost + node dot), no third-party art. Run from the repository root:
//   node app/javascript/ghostnode/brand/build_assets.mjs
// SVG files are written directly; PNG/GIF files are rendered with headless Chrome through Playwright
// (a dev dependency already in package.json), so no extra tools are needed.
/* eslint-disable import/no-extraneous-dependencies, no-undef, no-console */
import { writeFileSync } from 'node:fs';

import { chromium } from 'playwright';

const CYAN = '#38d5e6';
const GOLD = '#f3c262';
const INK = '#040609';
const SURFACE = '#0b121b';

// Ghost body (64x64 grid): rounded head, wavy hem; two eyes; one gold node dot with a thin link.
const ghost = (body = CYAN, eyes = INK, node = GOLD) =>
  `<path d="M32 6C20.4 6 11 15.4 11 27v27l6-5 7 6 8-6 8 6 7-6 6 5V27C53 15.4 43.6 6 32 6Z" fill="${body}" stroke="${body}" stroke-width="2" stroke-linejoin="round"/>` +
  `<circle cx="24" cy="28" r="4" fill="${eyes}"/><circle cx="40" cy="28" r="4" fill="${eyes}"/>` +
  `<path d="M54 10l-9 8" stroke="${node}" stroke-width="2.5" stroke-linecap="round"/>` +
  `<circle cx="55" cy="9" r="5" fill="${node}"/>`;

const svg = (w, h, vb, inner) =>
  `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="${vb}" fill="none">${inner}</svg>\n`;

// ---- SVG files (same names as upstream so imports keep working)
const scaled = (w, h, scale) => {
  const s = (Math.min(w, h) / 64) * scale;
  const tx = (w - 64 * s) / 2;
  const ty = (h - 64 * s) / 2;
  return `<g transform="translate(${tx} ${ty}) scale(${s})">${ghost()}</g>`;
};
const files = {
  'app/javascript/images/logo.svg': svg(64, 64, '0 0 64 64', ghost()),
  'app/javascript/images/logo-symbol-icon.svg': svg(
    79,
    79,
    '0 0 79 79',
    scaled(79, 79, 1),
  ),
  'app/javascript/images/app-icon.svg': svg(
    130,
    130,
    '0 0 130 130',
    scaled(130, 130, 1),
  ),
  'app/javascript/images/logo-symbol-wordmark.svg': svg(
    290,
    66,
    '0 0 290 66',
    `<g transform="translate(1 1) scale(1)">${ghost()}</g>` +
      `<text x="72" y="45" font-family="system-ui, -apple-system, 'Segoe UI', Roboto, sans-serif" font-size="34" font-weight="800" fill="currentColor">Ghost<tspan fill="${CYAN}">Sozial</tspan></text>`,
  ),
};
// Empty-state illustrations (upstream: elephant mascot) -> neutral ghost, same sizes as upstream files
const illustrations = {
  elephant_ui: [334, 353],
  elephant_ui_conversation: [293, 264],
  elephant_ui_disappointed: [134.6, 134.1],
  elephant_ui_greeting: [464, 266.9],
  elephant_ui_plane: [252.9, 194.5],
  elephant_ui_working: [124.1, 127.9],
};
for (const [name, [w, h]] of Object.entries(illustrations)) {
  files[`app/javascript/images/${name}.svg`] = svg(
    w,
    h,
    `0 0 ${w} ${h}`,
    scaled(w, h, 0.8),
  );
}
for (const [path, content] of Object.entries(files))
  writeFileSync(path, content);

// ---- PNG / GIF (rendered)
const page = async (
  browser,
  width,
  height,
  html,
  path,
  { transparent = true } = {},
) => {
  const p = await browser.newPage({ viewport: { width, height } });
  await p.setContent(
    `<body style="margin:0;background:transparent">${html}</body>`,
  );
  await p.screenshot({ path, omitBackground: transparent });
  await p.close();
};
const inline = (size, inner, bg) =>
  `<div style="width:${size}px;height:${size}px;${bg ? `background:${bg};` : ''}display:grid;place-items:center">` +
  `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 64 64">${inner}</svg></div>`;
const padded = (size, ratio) =>
  `<div style="width:${size}px;height:${size}px;display:grid;place-items:center"><svg xmlns="http://www.w3.org/2000/svg" width="${size * ratio}" height="${size * ratio}" viewBox="0 0 64 64">${ghost()}</svg></div>`;

const browser = await chromium.launch({
  executablePath: process.env.CHROME_BIN || undefined,
  args: ['--no-sandbox'],
});

// icons: transparent for favicon/android, dark opaque for apple-touch
const icons = 'app/javascript/icons/';
for (const n of [16, 32, 48])
  await page(browser, n, n, padded(n, 1), `${icons}favicon-${n}x${n}.png`);
for (const n of [36, 48, 72, 96, 144, 192, 256, 384, 512])
  await page(
    browser,
    n,
    n,
    inline(n, ghost(), SURFACE),
    `${icons}android-chrome-${n}x${n}.png`,
    { transparent: false },
  );
for (const n of [57, 60, 72, 76, 114, 120, 144, 152, 167, 180, 1024])
  await page(
    browser,
    n,
    n,
    inline(n, ghost(), SURFACE),
    `${icons}apple-touch-icon-${n}x${n}.png`,
    { transparent: false },
  );

// notification badge (white silhouette, transparent) and web push action icons
await page(
  browser,
  192,
  192,
  padded(192, 0.9)
    .replace(/#38d5e6|#f3c262/g, '#fff')
    .replace(/#040609/g, '#000'),
  'public/badge.png',
);
const glyph = (d) =>
  `<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 24 24" fill="none" stroke="${CYAN}" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">${d}</svg>`;
const glyphs = {
  expand: '<path d="M14 4h6v6M10 20H4v-6M20 4l-7 7M4 20l7-7"/>',
  favourite:
    '<path d="M12 3.5l2.6 5.4 5.9.8-4.3 4.1 1 5.9L12 16.9 6.8 19.7l1-5.9L3.5 9.7l5.9-.8L12 3.5z"/>',
  reblog:
    '<path d="M4 11V9a3 3 0 0 1 3-3h11M15 3l3 3-3 3M20 13v2a3 3 0 0 1-3 3H6M9 21l-3-3 3-3"/>',
};
for (const [n, d] of Object.entries(glyphs))
  await page(
    browser,
    64,
    64,
    `<div style="width:64px;height:64px">${glyph(d)}</div>`,
    `public/web-push-icon_${n}.png`,
  );

// default avatar, error / loading pictures, Open Graph preview
await page(
  browser,
  400,
  400,
  inline(
    400,
    `<g transform="translate(6.4 6.4) scale(0.8)">${ghost()}</g>`,
    '#121c2a',
  ),
  'public/avatars/original/missing.png',
  { transparent: false },
);
for (const [name, n] of [
  ['oops', 578],
  ['loading', 700],
])
  await page(browser, n, n, padded(n, 0.7), `public/${name}.png`);
await page(
  browser,
  1200,
  620,
  `<div style="width:1200px;height:620px;background:linear-gradient(135deg,${INK},#0e3439);display:flex;align-items:center;gap:56px;padding:0 100px;box-sizing:border-box;font-family:system-ui,'Segoe UI',Roboto,sans-serif">` +
    `<svg xmlns="http://www.w3.org/2000/svg" width="300" height="300" viewBox="0 0 64 64">${ghost()}</svg>` +
    `<div><div style="font-size:92px;font-weight:800;color:#e2e8f0;line-height:1">Ghost<span style="color:${CYAN}">Sozial</span></div>` +
    `<div style="font-size:34px;color:#8696ab;margin-top:20px">Föderiertes soziales Netzwerk von GhostNode</div></div></div>`,
  'app/javascript/images/preview.png',
  { transparent: false },
);
await browser.close();
console.log('GhostNode brand assets written.');
