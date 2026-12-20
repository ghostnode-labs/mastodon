// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode: reminder in the composer when images have no description (stage R4, docs/PLAN.md section 6). Only a hint:
// it never blocks sending. Idea (alt text reminder before posting): Pixelfed v0.15.2 (AGPL-3.0-only), own implementation.
import { FormattedMessage } from 'react-intl';

export function countMissingDescriptions(
  attachments: readonly { type?: string; description?: string | null }[],
): number {
  return attachments.filter(
    (attachment) =>
      (attachment.type === 'image' || attachment.type === undefined) &&
      !(attachment.description ?? '').trim(),
  ).length;
}

export const AltTextReminder: React.FC<{ missing: number }> = ({ missing }) =>
  missing > 0 ? (
    <p className='gn-compose-note gn-compose-note--alt' role='note'>
      <FormattedMessage
        id='ghostnode.compose.alt_text_reminder'
        defaultMessage='{count, plural, one {# image has} other {# images have}} no description yet. A short description helps blind and visually impaired people. You can still post without it.'
        values={{ count: missing }}
      />
    </p>
  ) : null;
