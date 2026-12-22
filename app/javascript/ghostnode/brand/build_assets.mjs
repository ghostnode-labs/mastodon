// GhostNode: generates the logos, icons, illustrations and preview image (stage R3, list: docs/branding.md and
// docs/upstream-patches.md) from the wolf head logo (wolf-original.png, see wolf.mjs). Only the default avatar of
// users without a picture stays a neutral ghost, so that such accounts do not look like the service itself.
// Run from the repository root (needs ImageMagick `convert` for the two still GIFs; CHROME_BIN can point to Chrome):
//   node app/javascript/ghostnode/brand/build_assets.mjs
// SVG files embed a small PNG or WebP (allowed by the content security policy: img-src data:); PNG files are rendered with
// headless Chrome through Playwright (a dev dependency already in package.json).
/* eslint-disable import/no-extraneous-dependencies, no-undef, no-console */
import { execFileSync } from 'node:child_process';
import { writeFileSync } from 'node:fs';

import { chromium } from 'playwright';

import { loadWolf } from './wolf.mjs';

const CYAN = '#38d5e6';
const GOLD = '#f3c262';
const INK = '#040609';
const SURFACE = '#0b121b';

// Default avatar only: neutral ghost (64x64 grid), own drawing.
const ghost = (body = CYAN, eyes = INK, node = GOLD) =>
  `<path d="M32 6C20.4 6 11 15.4 11 27v27l6-5 7 6 8-6 8 6 7-6 6 5V27C53 15.4 43.6 6 32 6Z" fill="${body}" stroke="${body}" stroke-width="2" stroke-linejoin="round"/>` +
  `<circle cx="24" cy="28" r="4" fill="${eyes}"/><circle cx="40" cy="28" r="4" fill="${eyes}"/>` +
  `<path d="M54 10l-9 8" stroke="${node}" stroke-width="2.5" stroke-linecap="round"/>` +
  `<circle cx="55" cy="9" r="5" fill="${node}"/>`;

const browser = await chromium.launch({
  executablePath: process.env.CHROME_BIN || undefined,
  args: ['--no-sandbox'],
});
const wolf = await loadWolf(browser);

const svg = (w, h, vb, inner) =>
  `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="${vb}" fill="none">${inner}</svg>\n`;
const image = (href, x, y, size) =>
  `<image href="${href}" x="${x}" y="${y}" width="${size}" height="${size}"/>`;

// ---- SVG files (same names as upstream so imports keep working)
const small = await wolf.png(96, 8);
const files = {
  'app/javascript/images/logo.svg': svg(
    64,
    64,
    '0 0 64 64',
    image(small, 0, 0, 64),
  ),
  'app/javascript/images/logo-symbol-icon.svg': svg(
    79,
    79,
    '0 0 79 79',
    image(small, 0, 0, 79),
  ),
  // dark background and safe zone: the source of the app icons (rake task branding:generate_app_icons)
  'app/javascript/images/app-icon.svg': svg(
    512,
    512,
    '0 0 512 512',
    `<rect width="512" height="512" fill="${SURFACE}"/>` +
      image(
        await wolf.png(512, 8),
        (512 * (1 - wolf.safe)) / 2,
        (512 * (1 - wolf.safe)) / 2,
        512 * wolf.safe,
      ),
  ),
  // wolf head in front of the word; textLength keeps the width the same with every system font
  'app/javascript/images/logo-symbol-wordmark.svg': svg(
    320,
    66,
    '0 0 320 66',
    image(small, 0, 1, 64) +
      `<text x="74" y="45" textLength="242" lengthAdjust="spacingAndGlyphs" font-family="system-ui, -apple-system, 'Segoe UI', Roboto, sans-serif" font-size="34" font-weight="800" fill="currentColor">Ghost<tspan fill="${CYAN}">Socials</tspan></text>`,
  ),
};
// Empty-state illustrations (upstream: elephant mascot), same sizes as upstream files
const illustrations = {
  elephant_ui: [334, 353],
  elephant_ui_conversation: [293, 264],
  elephant_ui_disappointed: [134.6, 134.1],
  elephant_ui_greeting: [464, 266.9],
  elephant_ui_plane: [252.9, 194.5],
  elephant_ui_working: [124.1, 127.9],
};
// WebP keeps the six illustrations small; only browsers show them (the rake tasks never read these files)
const medium = await wolf.webp(256);
for (const [name, [w, h]] of Object.entries(illustrations)) {
  const size = Math.round(Math.min(w, h) * 0.8 * 10) / 10;
  files[`app/javascript/images/${name}.svg`] = svg(
    w,
    h,
    `0 0 ${w} ${h}`,
    image(medium, (w - size) / 2, (h - size) / 2, size),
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
// square picture with the logo at `ratio` of the side, optionally on a background
const logo = async (size, ratio, bg) =>
  `<div style="width:${size}px;height:${size}px;${bg ? `background:${bg};` : ''}display:grid;place-items:center">` +
  `<img src="${await wolf.png(Math.round(size * ratio))}" width="${Math.round(size * ratio)}" height="${Math.round(size * ratio)}" alt=""></div>`;

// icons: transparent for the favicon; android (maskable) and apple-touch on dark with a safe margin
const icons = 'app/javascript/icons/';
for (const n of [16, 32, 48])
  await page(browser, n, n, await logo(n, 1), `${icons}favicon-${n}x${n}.png`);
for (const n of [36, 48, 72, 96, 144, 192, 256, 384, 512])
  await page(
    browser,
    n,
    n,
    await logo(n, wolf.safe, SURFACE),
    `${icons}android-chrome-${n}x${n}.png`,
    { transparent: false },
  );
for (const n of [57, 60, 72, 76, 114, 120, 144, 152, 167, 180, 1024])
  await page(
    browser,
    n,
    n,
    await logo(n, 0.82, SURFACE),
    `${icons}apple-touch-icon-${n}x${n}.png`,
    { transparent: false },
  );

// notification badge (white silhouette, transparent) and web push action icons
await page(
  browser,
  192,
  192,
  (await logo(192, 0.94)).replace(
    '<img ',
    '<img style="filter:brightness(0) invert(1)" ',
  ),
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

// default avatar (neutral ghost), error / loading pictures, Open Graph preview
await page(
  browser,
  400,
  400,
  `<div style="width:400px;height:400px;background:#121c2a;display:grid;place-items:center">` +
    `<svg xmlns="http://www.w3.org/2000/svg" width="400" height="400" viewBox="0 0 64 64"><g transform="translate(6.4 6.4) scale(0.8)">${ghost()}</g></svg></div>`,
  'public/avatars/original/missing.png',
  { transparent: false },
);
for (const [name, n] of [
  ['oops', 578],
  ['loading', 700],
]) {
  await page(browser, n, n, await logo(n, 0.7), `public/${name}.png`);
  // still GIF of the same picture (the web app loads it as the "animated" variant)
  execFileSync('convert', [`public/${name}.png`, `public/${name}.gif`]);
}
await page(
  browser,
  1200,
  620,
  `<div style="width:1200px;height:620px;background:linear-gradient(135deg,${INK},#0e3439);display:flex;align-items:center;gap:56px;padding:0 90px;box-sizing:border-box;font-family:system-ui,'Segoe UI',Roboto,sans-serif">` +
    `<img src="${await wolf.png(360)}" width="360" height="360" alt="">` +
    `<div><div style="font-size:92px;font-weight:800;color:#e2e8f0;line-height:1">Ghost<span style="color:${CYAN}">Socials</span></div>` +
    `<div style="font-size:30px;color:#8696ab;margin-top:20px">Föderiertes soziales Netzwerk von GhostNode</div></div></div>`,
  'app/javascript/images/preview.png',
  { transparent: false },
);
await browser.close();
console.log('GhostNode brand assets written.');
