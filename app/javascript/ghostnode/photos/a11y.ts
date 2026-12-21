// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode (stage R9): small accessibility helpers of the photo pages.

/**
 * R9 (a11y): an aria-label replaces the content of the link. While the image is visible and has a description, the
 * description must stay the accessible name (via the img alt), so no label is set then.
 */
export function linkAriaLabel(
  shown: boolean,
  description: string | undefined,
  label: string,
): string | undefined {
  return shown && (description ?? '').trim() ? undefined : label;
}
