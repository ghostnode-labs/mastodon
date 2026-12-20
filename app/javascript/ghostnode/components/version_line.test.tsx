// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
import { upstreamVersion } from './version_line';

describe('GhostNode version line', () => {
  it('cuts the build metadata from the Mastodon version', () => {
    expect(upstreamVersion('5.0.4+ghostnode')).toBe('5.0.4');
    expect(upstreamVersion('5.0.4')).toBe('5.0.4');
    expect(upstreamVersion(undefined)).toBe('');
  });
});
