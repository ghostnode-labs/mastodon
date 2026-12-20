// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode: footer version line (stage R3). The product is "GhostSozial"; "Mastodon" appears only as a
// truthful reference to the software this fork is based on (docs/branding.md: not as part of the product name,
// no logo). Format: "GhostSozial v{ours} – basiert auf Mastodon v{upstream}".
import { FormattedMessage } from 'react-intl';

import { ghostnodeVersion, version } from '@/mastodon/initial_state';

/** "5.0.4+ghostnode" -> "5.0.4" */
export function upstreamVersion(full: string | undefined): string {
  return (full ?? '').split('+')[0] ?? '';
}

export const VersionLine: React.FC<{ className?: string }> = ({
  className,
}) => (
  <span className={className} data-ghostnode-version=''>
    <FormattedMessage
      id='ghostnode.footer.version'
      defaultMessage='GhostSozial v{ours} – based on Mastodon v{upstream}'
      values={{
        ours: ghostnodeVersion ?? '',
        upstream: upstreamVersion(version),
      }}
    />
  </span>
);
