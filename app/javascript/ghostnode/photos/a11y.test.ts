// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
import { describe, expect, it } from 'vitest';

import { linkAriaLabel } from './a11y';

describe('linkAriaLabel', () => {
  it('keeps the image description as the name while the image is shown', () => {
    expect(linkAriaLabel(true, 'A red door', 'Open image')).toBeUndefined();
  });

  it('uses the label without a description or while the image is hidden', () => {
    expect(linkAriaLabel(true, '', 'Open image')).toBe('Open image');
    expect(linkAriaLabel(true, undefined, 'Open image')).toBe('Open image');
    expect(linkAriaLabel(false, 'A red door', 'Show')).toBe('Show');
  });
});
