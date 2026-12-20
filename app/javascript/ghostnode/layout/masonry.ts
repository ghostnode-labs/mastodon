// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode: masonry for feeds (stage R3). Own implementation of the well-known CSS-grid technique
// "fixed small row unit + `grid-row-end: span N` measured per card" (general technique, no code taken
// from any project). Works together with styles/ghostnode/_layout.scss:
//   - every feed (`.item-list[role=feed]`) gets `data-gn-masonry` (CSS then uses a 4px row unit),
//   - every card gets `data-gn-size` (s|m|l|xl) unless it already has one: posts and notifications `m`
//     (2 of 4 columns), everything that is not an article (load-more, hints, gaps) `xl` (full width),
//   - the row span is measured from the card height and re-measured when the card or the column changes.
// Without JavaScript the CSS falls back to a dense grid with auto rows (no overlaps, only row alignment).

export const ROW_UNIT = 4;
// The media tab of a profile (`.account-gallery__container`) keeps square tiles and is not a masonry feed.
const FEED_SELECTOR =
  '.item-list[role="feed"]:not(.account-gallery__container)';

export type CardSize = 's' | 'm' | 'l' | 'xl';

/** Number of 4px rows a card of the given height needs (including the gap below it). */
export function rowSpan(height: number, gap: number, unit = ROW_UNIT): number {
  if (!Number.isFinite(height) || height <= 0) return 1;
  return Math.max(1, Math.ceil((height + Math.max(0, gap)) / unit));
}

/** Default size of a feed child: articles are `m`, everything else is full width. */
export function defaultSize(element: Element): CardSize {
  if (element.tagName !== 'ARTICLE') return 'xl';
  // gaps in the timeline and the "load more" / "new items" controls span the full width
  return element.querySelector('.load-gap, .load-more') ? 'xl' : 'm';
}

function readGap(list: HTMLElement): number {
  const raw = getComputedStyle(list).getPropertyValue('--gn-gap').trim();
  const value = parseFloat(raw);
  return Number.isFinite(value) ? value : 16;
}

/** Measure one card and set its row span; returns the span. */
export function layoutCard(card: HTMLElement, gap: number): number {
  card.dataset.gnSize ??= defaultSize(card);
  const span = rowSpan(card.getBoundingClientRect().height, gap);
  const value = `span ${span}`;
  if (card.style.gridRowEnd !== value) card.style.gridRowEnd = value;
  return span;
}

export function layoutFeed(list: HTMLElement): void {
  const gap = readGap(list);
  Array.from(list.children).forEach((child) => {
    if (child instanceof HTMLElement) layoutCard(child, gap);
  });
}

/** Watches one feed: children added/removed and every child's size. Returns a cleanup function. */
export function observeFeed(list: HTMLElement): () => void {
  list.dataset.gnMasonry = 'on';

  let frame = 0;
  const schedule = () => {
    if (frame) return;
    frame = requestAnimationFrame(() => {
      frame = 0;
      layoutFeed(list);
    });
  };

  const resizer =
    typeof ResizeObserver === 'undefined'
      ? null
      : new ResizeObserver(() => {
          schedule();
        });

  const watchChildren = () => {
    if (!resizer) return;
    Array.from(list.children).forEach((child) => {
      resizer.observe(child);
    });
  };

  const mutations = new MutationObserver(() => {
    watchChildren();
    schedule();
  });
  mutations.observe(list, { childList: true });

  watchChildren();
  schedule();

  return () => {
    if (frame) cancelAnimationFrame(frame);
    mutations.disconnect();
    resizer?.disconnect();
    delete list.dataset.gnMasonry;
    Array.from(list.children).forEach((child) => {
      if (child instanceof HTMLElement)
        child.style.removeProperty('grid-row-end');
    });
  };
}

/** Starts masonry for all current and future feeds below `root`. Returns a cleanup function. */
export function startMasonry(root: HTMLElement = document.body): () => void {
  const active = new Map<HTMLElement, () => void>();

  const scan = () => {
    root.querySelectorAll<HTMLElement>(FEED_SELECTOR).forEach((list) => {
      if (!active.has(list)) active.set(list, observeFeed(list));
    });
    active.forEach((stop, list) => {
      if (!list.isConnected) {
        stop();
        active.delete(list);
      }
    });
  };

  const mutations = new MutationObserver(scan);
  mutations.observe(root, { childList: true, subtree: true });
  scan();

  return () => {
    mutations.disconnect();
    active.forEach((stop) => {
      stop();
    });
    active.clear();
  };
}
