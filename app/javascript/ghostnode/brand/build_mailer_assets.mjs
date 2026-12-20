// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode: placeholder art for the e-mails (stage R3): header/footer logo, header backgrounds, welcome
// wave and the four welcome illustrations, replacing the Mastodon logo and the app screenshots.
// Own drawing (same ghost symbol as build_assets.mjs). Run from the repository root:
//   node app/javascript/ghostnode/brand/build_mailer_assets.mjs
// The tile-style heading icons (mailer-new/heading, welcome-icons) are based on Tabler icons (MIT) and are kept.
/* eslint-disable import/no-extraneous-dependencies, no-undef, no-console */
import { chromium } from 'playwright';

const CYAN = '#38d5e6';
const GOLD = '#f3c262';
const INK = '#040609';
const SURFACE = '#0b121b';
const DEEP = '#0e3439';
const SOFT = '#eaf6f9';
const dir = 'app/javascript/images/mailer-new/';

const ghost = (body = CYAN, eyes = INK, node = GOLD) =>
  `<path d="M32 6C20.4 6 11 15.4 11 27v27l6-5 7 6 8-6 8 6 7-6 6 5V27C53 15.4 43.6 6 32 6Z" fill="${body}" stroke="${body}" stroke-width="2" stroke-linejoin="round"/>` +
  `<circle cx="24" cy="28" r="4" fill="${eyes}"/><circle cx="40" cy="28" r="4" fill="${eyes}"/>` +
  `<path d="M54 10l-9 8" stroke="${node}" stroke-width="2.5" stroke-linecap="round"/>` +
  `<circle cx="55" cy="9" r="5" fill="${node}"/>`;
const sym = (size) =>
  `<svg style="flex:none" xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 64 64">${ghost()}</svg>`;

const shot = async (browser, w, h, html, path, transparent) => {
  const p = await browser.newPage({ viewport: { width: w, height: h } });
  await p.setContent(
    `<body style="margin:0;background:transparent;font-family:system-ui,'Segoe UI',Roboto,sans-serif">${html}</body>`,
  );
  await p.screenshot({ path, omitBackground: transparent });
  await p.close();
};

const browser = await chromium.launch({
  executablePath: process.env.CHROME_BIN || undefined,
  args: ['--no-sandbox'],
});

// header logo (shown at 157x40 on the dark header), footer logo (shown at 44x44)
await shot(
  browser,
  314,
  80,
  `<div style="width:314px;height:80px;display:flex;align-items:center;gap:14px">${sym(72)}<div style="font-size:46px;font-weight:800;color:#e2e8f0;line-height:1">Ghost<span style="color:${CYAN}">Sozial</span></div></div>`,
  `${dir}common/logo-header.png`,
  true,
);
await shot(
  browser,
  88,
  88,
  `<div style="width:88px;height:88px;background:${SURFACE};display:grid;place-items:center;border-radius:0">${sym(64)}</div>`,
  `${dir}common/logo-footer.png`,
  false,
);

// header backgrounds: dark gradient (start) and wavy lower edge (end)
await shot(
  browser,
  740,
  200,
  `<div style="width:740px;height:200px;background:linear-gradient(160deg,${SURFACE} 20%,${DEEP})"></div>`,
  `${dir}common/header-bg-start.png`,
  false,
);
const wave = (c1, c2, h, d1, d2) =>
  `<svg xmlns="http://www.w3.org/2000/svg" width="740" height="${h}" viewBox="0 0 740 ${h}"><path d="${d1}" fill="${c2}"/><path d="${d2}" fill="${c1}"/></svg>`;
await shot(
  browser,
  740,
  73,
  wave(
    SURFACE,
    DEEP,
    73,
    'M0 0H740V40C700 70 640 20 590 40C540 60 470 40 390 50C300 62 200 70 120 62C60 56 30 40 0 30Z',
    'M0 0H740V26C700 56 640 6 590 26C540 46 470 26 390 36C300 48 200 56 120 48C60 42 30 26 0 16Z',
  ),
  `${dir}common/header-bg-end.png`,
  true,
);
await shot(
  browser,
  740,
  42,
  `<svg xmlns="http://www.w3.org/2000/svg" width="740" height="42" viewBox="0 0 740 42"><path d="M0 42V14C70 40 110 40 150 24C190 8 230 24 290 22C380 18 430 4 480 12C540 22 600 28 660 18C700 10 720 22 740 34V42Z" fill="${SOFT}"/></svg>`,
  `${dir}welcome/purple-extra-soft-wave.png`,
  true,
);
await shot(
  browser,
  10,
  10,
  `<div style="width:10px;height:10px;background:${SOFT}"></div>`,
  `${dir}welcome/purple-extra-soft-spacer.png`,
  false,
);

// welcome illustrations (480x460): symbol on a soft card, one simple emblem per topic
const emblem = {
  control:
    '<path d="M12 3l7 3v5c0 5-3 8-7 10-4-2-7-5-7-10V6z" fill="none" stroke="#07688a" stroke-width="1.6" stroke-linejoin="round"/>',
  audience:
    '<circle cx="8" cy="9" r="3" fill="none" stroke="#07688a" stroke-width="1.6"/><circle cx="16" cy="9" r="3" fill="none" stroke="#07688a" stroke-width="1.6"/><path d="M3 20c0-3 2-5 5-5s5 2 5 5M11 20c0-3 2-5 5-5s5 2 5 5" fill="none" stroke="#07688a" stroke-width="1.6" stroke-linecap="round"/>',
  moderation:
    '<circle cx="12" cy="12" r="8" fill="none" stroke="#07688a" stroke-width="1.6"/><path d="M12 7v6M12 16v1" stroke="#07688a" stroke-width="1.8" stroke-linecap="round"/>',
  creativity:
    '<path d="M4 20l4-1L19 8l-3-3L5 16z" fill="none" stroke="#07688a" stroke-width="1.6" stroke-linejoin="round"/>',
};
for (const [name, glyph] of Object.entries(emblem))
  await shot(
    browser,
    480,
    460,
    `<div style="width:480px;height:460px;display:grid;place-items:center"><div style="position:relative;width:360px;height:340px;background:${SOFT};border:2px solid #c9e3ea;border-radius:36px;display:grid;place-items:center"><div style="transform:translateY(-8px)">${sym(190)}</div><svg style="position:absolute;right:28px;bottom:26px" xmlns="http://www.w3.org/2000/svg" width="84" height="84" viewBox="0 0 24 24">${glyph}</svg></div></div>`,
    `${dir}welcome/feature_${name}.png`,
    true,
  );

// legacy mailer images
await shot(
  browser,
  72,
  72,
  `<div style="width:72px;height:72px">${sym(72)}</div>`,
  'app/javascript/images/mailer/logo.png',
  true,
);
await shot(
  browser,
  403,
  102,
  `<div style="width:403px;height:102px;display:flex;align-items:center;gap:14px">${sym(90)}<div style="font-size:58px;font-weight:800;color:#0b121b;line-height:1">Ghost<span style="color:#07688a">Sozial</span></div></div>`,
  'app/javascript/images/mailer/wordmark.png',
  true,
);
// wordmark PNGs of the branding rake task (lib/assets): light text for dark backgrounds and dark text for light ones
for (const [variant, ink, accent] of [
  ['dark', '#e2e8f0', CYAN],
  ['light', '#0b121b', '#07688a'],
])
  await shot(
    browser,
    403,
    102,
    `<div style="width:403px;height:102px;display:flex;align-items:center;gap:14px">${sym(90)}<div style="font-size:58px;font-weight:800;color:${ink};line-height:1">Ghost<span style="color:${accent}">Sozial</span></div></div>`,
    `lib/assets/wordmark.${variant}.png`,
    true,
  );
await browser.close();
console.log('GhostNode mailer assets written.');
