// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode: short note in the composer when more than 4 images are attached (stage R3, docs/PLAN.md section 6a):
// posts may carry up to 10 images, but other Mastodon servers show at most 4.
import { FormattedMessage } from "react-intl";

export const MANY_IMAGES_THRESHOLD = 4;

export const ManyImagesNote: React.FC<{ count: number }> = ({ count }) =>
  count > MANY_IMAGES_THRESHOLD ? (
    <p className="gn-compose-note" role="note">
      <FormattedMessage
        id="ghostnode.compose.many_images_note"
        defaultMessage="Other Mastodon servers show at most 4 images."
      />
    </p>
  ) : null;
