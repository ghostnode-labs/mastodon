// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode: the wolf head logo (owner decision 2026-12-22, source file wolf-original.png, supplied by the owner).
// Cleans only the very faint alpha specks around the motif (colours and shape stay as they are), crops to the motif,
// pads it to a square and scales it. Used by build_assets.mjs and build_mailer_assets.mjs, which run in headless Chrome.
import { readFileSync } from 'node:fs';

const source = `data:image/png;base64,${readFileSync(
  new URL('./wolf-original.png', import.meta.url),
).toString('base64')}`;

// Returns `png(size, step)` / `webp(size)` (data URL of the square motif; step > 1 rounds colours so embedded
// copies stay small)
// and `safe` (largest scale at which the whole motif stays inside the maskable safe zone, a circle of 80 %).
export const loadWolf = async (browser) => {
  const page = await browser.newPage();
  await page.setContent('<body></body>');
  const safe = await page.evaluate(async (src) => {
    const img = new Image();
    img.src = src;
    await img.decode();
    const { width, height } = img;
    const canvas = (w, h) =>
      Object.assign(document.createElement('canvas'), {
        width: w,
        height: h,
      });
    const full = canvas(width, height);
    const ctx = full.getContext('2d', { willReadFrequently: true });
    ctx.drawImage(img, 0, 0);
    const data = ctx.getImageData(0, 0, width, height);
    const px = data.data;
    const alpha = (x, y) => px[(y * width + x) * 4 + 3];
    const solid = new Uint8Array(width * height);
    for (let y = 0; y < height; y++)
      for (let x = 0; x < width; x++)
        if (alpha(x, y) >= 128)
          for (let dy = -2; dy <= 2; dy++)
            for (let dx = -2; dx <= 2; dx++)
              if (
                x + dx >= 0 &&
                x + dx < width &&
                y + dy >= 0 &&
                y + dy < height
              )
                solid[(y + dy) * width + x + dx] = 1;
    let [minX, minY, maxX, maxY] = [width, height, 0, 0];
    for (let y = 0; y < height; y++)
      for (let x = 0; x < width; x++) {
        const a = alpha(x, y);
        // faint leftovers: below 8 everywhere, below 32 away from the motif (keeps its anti-aliased edge)
        if (a < 8 || (a < 32 && !solid[y * width + x])) {
          px.fill(0, (y * width + x) * 4, (y * width + x) * 4 + 4);
        } else if (a >= 32) {
          minX = Math.min(minX, x);
          minY = Math.min(minY, y);
          maxX = Math.max(maxX, x);
          maxY = Math.max(maxY, y);
        }
      }
    ctx.putImageData(data, 0, 0);
    const w = maxX - minX + 1;
    const h = maxY - minY + 1;
    const side = Math.round(Math.max(w, h) * 1.02);
    const square = canvas(side, side);
    square
      .getContext('2d')
      .drawImage(
        full,
        minX,
        minY,
        w,
        h,
        Math.floor((side - w) / 2),
        Math.floor((side - h) / 2),
        w,
        h,
      );
    let radius = 0;
    const sq = square.getContext('2d').getImageData(0, 0, side, side).data;
    for (let y = 0; y < side; y++)
      for (let x = 0; x < side; x++)
        if (sq[(y * side + x) * 4 + 3] >= 32)
          radius = Math.max(radius, Math.hypot(x - side / 2, y - side / 2));

    window.wolf = (size, step, type) => {
      // halve until close to the target, then one last step (avoids aliasing in small sizes)
      let cur = square;
      while (cur.width / 2 >= size) {
        const half = canvas(cur.width >> 1, cur.width >> 1);
        const c = half.getContext('2d');
        c.imageSmoothingQuality = 'high';
        c.drawImage(cur, 0, 0, half.width, half.height);
        cur = half;
      }
      const out = canvas(size, size);
      const o = out.getContext('2d', { willReadFrequently: true });
      o.imageSmoothingQuality = 'high';
      o.drawImage(cur, 0, 0, size, size);
      if (step > 1) {
        const d = o.getImageData(0, 0, size, size);
        for (let i = 0; i < d.data.length; i++)
          d.data[i] = Math.min(255, Math.round(d.data[i] / step) * step);
        o.putImageData(d, 0, 0);
      }
      return out.toDataURL(type, 0.9);
    };
    return (0.4 * side) / radius;
  }, source);

  const data = (size, step, type) =>
    page.evaluate(([s, t, m]) => window.wolf(s, t, m), [size, step, type]);

  return {
    safe,
    png: (size, step = 1) => data(size, step, 'image/png'),
    webp: (size) => data(size, 1, 'image/webp'),
  };
};
