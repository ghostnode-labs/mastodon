// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode: start of the full-width layout (stage R3). Called once from mastodon/main.tsx.
import { startMasonry } from './masonry';

export function startGhostnodeLayout(): () => void {
  return startMasonry(document.body);
}
