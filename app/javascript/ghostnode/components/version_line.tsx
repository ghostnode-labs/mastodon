// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode: footer version line (stage R3). The product is "GhostSozial"; "Mastodon" appears only as a
// truthful reference to the software this fork is based on (docs/branding.md: not as part of the product name,
// no logo, no "powered by"). Format: "GhostSozial v{ours} – basiert auf Mastodon v{upstream}"; each half stays on
// one line, so the footer only breaks at the dash.
import type { ReactNode } from "react";

import { FormattedMessage } from "react-intl";

import { ghostnodeVersion, version } from "@/mastodon/initial_state";

/** "5.0.4+ghostnode" -> "5.0.4" */
export function upstreamVersion(full: string | undefined): string {
  return (full ?? "").split("+")[0] ?? "";
}

const unbroken = (chunks: ReactNode[]) => (
  <span style={{ whiteSpace: "nowrap" }}>{chunks}</span>
);

export const VersionLine: React.FC<{ className?: string }> = ({
  className,
}) => (
  <span className={className} data-ghostnode-version="">
    <FormattedMessage
      id="ghostnode.footer.version"
      defaultMessage="<first>GhostSocials v{ours}</first> – <second>based on Mastodon v{upstream}</second>"
      values={{
        ours: ghostnodeVersion ?? "",
        upstream: upstreamVersion(version),
        first: unbroken,
        second: unbroken,
      }}
    />
  </span>
);
