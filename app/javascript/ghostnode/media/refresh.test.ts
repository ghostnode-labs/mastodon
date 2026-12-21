// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
import { mediaKey, pickFreshUrl, refreshOnError, statusIdOf } from './refresh';
import type { FreshStatus, RefreshDeps } from './refresh';

const OLD = 'https://social.example/gn/m/7/f/original/1000/43/AAAA';
const NEW = 'https://social.example/gn/m/7/f/original/2000/43/BBBB';
const NEW_SMALL = 'https://social.example/gn/m/7/f/small/2000/43/CCCC';

function status(): FreshStatus {
  return {
    id: '55',
    media_attachments: [
      { id: '7', url: NEW, preview_url: NEW_SMALL },
      { id: '8', url: 'https://social.example/gn/m/8/f/original/2000/43/DDDD' },
    ],
  };
}

function setup(html: string) {
  document.body.innerHTML = html;
  return document.querySelector('img') as HTMLImageElement;
}

describe('GhostNode private media refresh', () => {
  it('knows private media addresses only', () => {
    expect(mediaKey(OLD)).toBe('7/f/original');
    expect(mediaKey('https://social.example/system/media/x.png')).toBeNull();
    expect(mediaKey(null)).toBeNull();
  });

  it('picks the fresh address of the same file and style', () => {
    expect(pickFreshUrl(OLD, status())).toBe(NEW);
    expect(pickFreshUrl(OLD.replace('/original/', '/small/'), status())).toBe(
      NEW_SMALL,
    );
    expect(pickFreshUrl(OLD, { id: '1', media_attachments: [] })).toBeNull();
    expect(pickFreshUrl(OLD, { id: '1', reblog: status() })).toBe(NEW);
    expect(pickFreshUrl(NEW, status())).toBeNull(); // nothing newer than itself
  });

  it('finds the status of the element', () => {
    const img = setup(`<article data-id="55"><img src="${OLD}"></article>`);
    expect(statusIdOf(img)).toBe('55');
    const alone = setup(`<div class="modal"><img src="${OLD}"></div>`);
    expect(statusIdOf(alone)).toBeNull();
    const bad = setup(`<article data-id="x1"><img src="${OLD}"></article>`);
    expect(statusIdOf(bad)).toBeNull();
  });

  it('swaps the address once after a load error and refetches the status once', async () => {
    const img = setup(`<article data-id="56"><img src="${OLD}"></article>`);
    const fetchStatus = vi.fn(() => Promise.resolve(status()));
    const storeStatus = vi.fn();
    const deps: RefreshDeps = { fetchStatus, storeStatus, now: () => 1_000_000 };

    await expect(refreshOnError(img, deps)).resolves.toBe(true);
    expect(img.getAttribute('src')).toBe(NEW);
    expect(fetchStatus).toHaveBeenCalledTimes(1);
    expect(storeStatus).toHaveBeenCalledTimes(1);

    // the new address fails as well: no second attempt, no loop
    await expect(refreshOnError(img, deps)).resolves.toBe(false);
    expect(fetchStatus).toHaveBeenCalledTimes(1);
    expect(img.getAttribute('src')).toBe(NEW);
  });

  it('allows one more attempt when a refreshed address runs out later, but never the same address twice', async () => {
    const img = setup(`<article data-id="60"><img src="${OLD}"></article>`);
    const NEWER = 'https://social.example/gn/m/7/f/original/3000/43/EEEE';
    let clock = 20_000_000;
    let current: FreshStatus = status();
    const fetchStatus = vi.fn(() => Promise.resolve(current));
    const deps: RefreshDeps = { fetchStatus, storeStatus: vi.fn(), now: () => clock };
    await expect(refreshOnError(img, deps)).resolves.toBe(true);
    await expect(refreshOnError(img, deps)).resolves.toBe(false); // same moment, nothing newer
    clock += 70_000;
    current = { id: '60', media_attachments: [{ id: '7', url: NEWER }] };
    await expect(refreshOnError(img, deps)).resolves.toBe(true);
    expect(img.getAttribute('src')).toBe(NEWER);
    expect(fetchStatus).toHaveBeenCalledTimes(2);
  });

  it('refetches a status only once for several failing files', async () => {
    document.body.innerHTML = `<article data-id="57"><img id="a" src="${OLD}"><img id="b" src="${OLD.replace('/original/', '/small/')}"></article>`;
    const fetchStatus = vi.fn(() => Promise.resolve(status()));
    const deps: RefreshDeps = { fetchStatus, storeStatus: vi.fn(), now: () => 5_000_000 };
    const a = document.getElementById('a') as HTMLImageElement;
    const b = document.getElementById('b') as HTMLImageElement;
    await Promise.all([refreshOnError(a, deps), refreshOnError(b, deps)]);
    expect(fetchStatus).toHaveBeenCalledTimes(1);
    expect(a.getAttribute('src')).toBe(NEW);
    expect(b.getAttribute('src')).toBe(NEW_SMALL);
  });

  it('does nothing for other addresses, without a status, or when the fetch fails', async () => {
    const deps = (): RefreshDeps => ({
      fetchStatus: vi.fn(() => Promise.reject(new Error('offline'))),
      storeStatus: vi.fn(),
      now: () => 9_000_000,
    });
    const other = setup('<article data-id="58"><img src="https://x.example/a.png"></article>');
    const d1 = deps();
    await expect(refreshOnError(other, d1)).resolves.toBe(false);
    expect(d1.fetchStatus).not.toHaveBeenCalled();

    const modal = setup(`<div><img src="${OLD}"></div>`);
    const d2 = deps();
    await expect(refreshOnError(modal, d2)).resolves.toBe(false);
    expect(d2.fetchStatus).not.toHaveBeenCalled();

    const failing = setup(`<article data-id="59"><img src="${OLD}"></article>`);
    const d3 = deps();
    await expect(refreshOnError(failing, d3)).resolves.toBe(false);
    expect(failing.getAttribute('src')).toBe(OLD);
  });
});
