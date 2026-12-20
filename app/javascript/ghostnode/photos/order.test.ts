// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
import { addItem, moveItem, removeItem } from './order';

describe('GhostNode album order', () => {
  it('moves entries up and down and stays at the borders', () => {
    expect(moveItem(['a', 'b', 'c'], 1, -1)).toEqual(['b', 'a', 'c']);
    expect(moveItem(['a', 'b', 'c'], 1, 1)).toEqual(['a', 'c', 'b']);
    expect(moveItem(['a', 'b', 'c'], 0, -1)).toEqual(['a', 'b', 'c']);
    expect(moveItem(['a', 'b', 'c'], 2, 1)).toEqual(['a', 'b', 'c']);
  });

  it('does not change the input array', () => {
    const input = ['a', 'b'];
    moveItem(input, 0, 1);
    expect(input).toEqual(['a', 'b']);
  });

  it('adds a post only once and not beyond the maximum', () => {
    expect(addItem(['a'], 'b', 3)).toEqual(['a', 'b']);
    expect(addItem(['a', 'b'], 'a', 3)).toEqual(['a', 'b']);
    expect(addItem(['a', 'b'], 'c', 2)).toEqual(['a', 'b']);
  });

  it('removes a post', () => {
    expect(removeItem(['a', 'b', 'c'], 'b')).toEqual(['a', 'c']);
  });
});
