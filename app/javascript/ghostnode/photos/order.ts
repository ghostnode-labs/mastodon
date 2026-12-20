// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode: pure helpers of the album editor (stage R4): move, add and remove posts in the order of an album.

/** Moves the entry at `index` by `delta` places; stays unchanged at the borders. Returns a new array. */
export function moveItem<T>(
  items: readonly T[],
  index: number,
  delta: -1 | 1,
): T[] {
  const target = index + delta;
  if (
    index < 0 ||
    index >= items.length ||
    target < 0 ||
    target >= items.length
  ) {
    return [...items];
  }
  const next = [...items];
  const [item] = next.splice(index, 1);
  next.splice(target, 0, item as T);
  return next;
}

/** Appends an id once (an album holds a post only once) and stops at `max` entries. */
export function addItem(
  ids: readonly string[],
  id: string,
  max: number,
): string[] {
  if (ids.includes(id) || ids.length >= max) {
    return [...ids];
  }
  return [...ids, id];
}

export function removeItem(ids: readonly string[], id: string): string[] {
  return ids.filter((entry) => entry !== id);
}

export const MAX_ALBUM_ITEMS = 200;
