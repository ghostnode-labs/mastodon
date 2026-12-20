// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
import {
  defaultSize,
  layoutCard,
  layoutFeed,
  rowSpan,
  startMasonry,
} from './masonry';

function card(tag: string, height: number, html = ''): HTMLElement {
  const el = document.createElement(tag);
  el.innerHTML = html;
  el.getBoundingClientRect = () => ({ height }) as DOMRect;
  return el;
}

describe('GhostNode masonry', () => {
  afterEach(() => {
    document.body.innerHTML = '';
  });

  it('computes the row span from height and gap', () => {
    expect(rowSpan(100, 16)).toBe(29); // ceil(116 / 4)
    expect(rowSpan(101, 0)).toBe(26);
    expect(rowSpan(0, 16)).toBe(1);
    expect(rowSpan(Number.NaN, 16)).toBe(1);
    expect(rowSpan(-5, 16)).toBe(1);
  });

  it('gives articles size m and everything else full width', () => {
    expect(defaultSize(document.createElement('article'))).toBe('m');
    expect(defaultSize(document.createElement('div'))).toBe('xl');
    const gap = document.createElement('article');
    gap.innerHTML = '<button class="load-more load-gap"></button>';
    expect(defaultSize(gap)).toBe('xl');

    const more = document.createElement('article');
    more.innerHTML = '<button class="load-more"></button>';
    expect(defaultSize(more)).toBe('xl');
  });

  it('sets size and span on a card and keeps an explicit size', () => {
    const a = card('article', 200);
    expect(layoutCard(a, 16)).toBe(54);
    expect(a.dataset.gnSize).toBe('m');
    expect(a.style.gridRowEnd).toBe('span 54');

    const b = card('article', 40);
    b.dataset.gnSize = 'l';
    layoutCard(b, 0);
    expect(b.dataset.gnSize).toBe('l');
    expect(b.style.gridRowEnd).toBe('span 10');
  });

  it('lays out every child of a feed', () => {
    const list = document.createElement('div');
    list.append(card('article', 80), card('div', 40));
    layoutFeed(list);
    expect((list.children[0] as HTMLElement).style.gridRowEnd).toBe('span 24');
    expect((list.children[1] as HTMLElement).dataset.gnSize).toBe('xl');
  });

  it('marks feeds but leaves the media gallery alone', () => {
    document.body.innerHTML =
      '<div class="item-list" role="feed" id="a"></div>' +
      '<div class="item-list account-gallery__container" role="feed" id="b"></div>';
    const stop = startMasonry(document.body);
    expect(document.getElementById('a')?.dataset.gnMasonry).toBe('on');
    expect(document.getElementById('b')?.dataset.gnMasonry).toBeUndefined();
    stop();
    expect(document.getElementById('a')?.dataset.gnMasonry).toBeUndefined();
  });
});
