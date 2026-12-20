// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
import { ASIDE_DEFAULT_MIN_WIDTH, asideVisible } from './aside';

describe('GhostNode right sidebar', () => {
  it('follows an explicit user setting', () => {
    expect(asideVisible('on', 800, false)).toBe(true);
    expect(asideVisible('off', 3000, false)).toBe(false);
  });

  it('is on by default only when the content area is at least 1400px wide', () => {
    const nav = 288;
    expect(asideVisible(undefined, ASIDE_DEFAULT_MIN_WIDTH + nav, false)).toBe(
      true,
    );
    expect(
      asideVisible(undefined, ASIDE_DEFAULT_MIN_WIDTH + nav - 1, false),
    ).toBe(false);
    // collapsed left bar leaves more room
    expect(asideVisible(undefined, ASIDE_DEFAULT_MIN_WIDTH + 64, true)).toBe(
      true,
    );
  });

  it('ignores unknown values', () => {
    expect(asideVisible('maybe', 3000, false)).toBe(true);
    expect(asideVisible(null, 1000, false)).toBe(false);
  });
});
