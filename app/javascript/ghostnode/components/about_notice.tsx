// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode: texts on the About page (stage R3, docs/branding.md): the truthful statement about the software this
// fork is based on (no "powered by", no product name), the AGPL source link and the Twemoji attribution (CC BY 4.0).
import { FormattedMessage } from "react-intl";

import { source_url as sourceUrl } from "@/mastodon/initial_state";

import { MASTODON_SOURCE_URL } from "../links";

export const AboutNotice: React.FC = () => (
  <p data-ghostnode-about-notice="">
    <FormattedMessage
      id="ghostnode.about.based_on"
      defaultMessage="GhostSocials is based on the source code of the {mastodon} software (AGPL-3.0) and is not affiliated with or endorsed by Mastodon GmbH."
      values={{
        mastodon: (
          <a href={MASTODON_SOURCE_URL} target="_blank" rel="noopener">
            Mastodon
          </a>
        ),
      }}
    />{" "}
    {sourceUrl && (
      <a href={sourceUrl} target="_blank" rel="noopener">
        <FormattedMessage
          id="ghostnode.about.source"
          defaultMessage="Source code of this version"
        />
      </a>
    )}
  </p>
);

export const AboutCredits: React.FC = () => (
  <p data-ghostnode-credits="">
    <FormattedMessage
      id="ghostnode.about.emoji_credit"
      defaultMessage="Emoji: {twemoji}, CC BY 4.0, Twitter, Inc and other contributors"
      values={{
        twemoji: (
          <a
            href="https://github.com/jdecked/twemoji"
            target="_blank"
            rel="noopener"
          >
            Twemoji
          </a>
        ),
      }}
    />
  </p>
);
