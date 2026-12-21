// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode (stage R5d): the address of a media file of a marked post is short-lived (signed, ENV GHOSTSOZIALS_PRIVATE_MEDIA_TTL,
// default 5 minutes), but the client keeps the status JSON longer. When such a file fails to load (the address ran out) the status is
// fetched ONCE more (GET /api/v1/statuses/:id), the fresh address is put in place and the store is updated. Never a loop: each element
// retries at most once, and a status is refetched at most once per 10 seconds however many of its files fail together.
import { importFetchedStatus } from 'mastodon/actions/importer';
import { apiRequestGet } from 'mastodon/api';
import { store } from 'mastodon/store';

const MEDIA_PATH = /\/gn\/m\/(\d+)\/([ft])\/([a-z_]{1,16})\//;
const RETRIED = 'gnMediaRetried';
const MIN_REFETCH_MS = 10_000;
const MIN_RETRY_MS = 60_000;

export interface FreshAttachment {
  id: string;
  url?: string | null;
  preview_url?: string | null;
  text_url?: string | null;
}

export interface FreshStatus {
  id: string;
  media_attachments?: FreshAttachment[];
  reblog?: FreshStatus | null;
}

/** "<id>/<kind>/<style>" of a private media address, or null for every other address */
export function mediaKey(url: string | null | undefined): string | null {
  if (!url) return null;
  const match = MEDIA_PATH.exec(url);
  return match ? `${match[1]}/${match[2]}/${match[3]}` : null;
}

/** the fresh address for the same file (same attachment, kind and style) among the attachments of a refetched status */
export function pickFreshUrl(
  oldUrl: string,
  status: FreshStatus | null | undefined,
): string | null {
  const key = mediaKey(oldUrl);
  if (!key || !status) return null;
  const attachments = [
    ...(status.media_attachments ?? []),
    ...(status.reblog?.media_attachments ?? []),
  ];
  for (const attachment of attachments) {
    for (const candidate of [
      attachment.url,
      attachment.preview_url,
      attachment.text_url,
    ]) {
      if (candidate && mediaKey(candidate) === key && candidate !== oldUrl) {
        return candidate;
      }
    }
  }
  return null;
}

/** id of the status the element belongs to (the status in the list), or null (e.g. in a modal: no refresh there) */
export function statusIdOf(element: Element): string | null {
  const id = element.closest('[data-id]')?.getAttribute('data-id');
  return id && /^\d{1,30}$/.test(id) ? id : null;
}

export interface RefreshDeps {
  fetchStatus: (id: string) => Promise<FreshStatus | null>;
  storeStatus: (status: FreshStatus) => void;
  now: () => number;
}

const inflight = new Map<string, { at: number; promise: Promise<FreshStatus | null> }>();

/** handles the load error of one element; resolves true when a fresh address was put in place */
export async function refreshOnError(
  element: HTMLElement,
  deps: RefreshDeps,
): Promise<boolean> {
  if (!['IMG', 'VIDEO', 'AUDIO', 'SOURCE'].includes(element.tagName)) return false;
  const current = element.getAttribute('src') ?? '';
  if (!mediaKey(current)) return false;
  // at most one attempt per minute and element (the shortest address life is 60 s): no loop, whatever happens next; when a refreshed
  // address runs out later because the page stayed open, the element may try again
  const attemptedAt = Number(element.dataset[RETRIED] ?? '0');
  const stamp = deps.now();
  if (attemptedAt > 0 && stamp - attemptedAt < MIN_RETRY_MS) return false;
  element.dataset[RETRIED] = String(stamp);

  const statusId = statusIdOf(element);
  if (!statusId) return false;

  const now = deps.now();
  for (const [key, old] of inflight) {
    if (now - old.at >= MIN_REFETCH_MS) inflight.delete(key);
  }
  let entry = inflight.get(statusId);
  if (!entry || now - entry.at >= MIN_REFETCH_MS) {
    entry = { at: now, promise: deps.fetchStatus(statusId).catch(() => null) };
    inflight.set(statusId, entry);
  }
  const status = await entry.promise;
  const fresh = pickFreshUrl(current, status);
  if (!fresh || !status) return false;

  deps.storeStatus(status);
  element.setAttribute('src', fresh);
  const media = element.tagName === 'SOURCE' ? element.parentElement : null;
  if (media instanceof HTMLMediaElement) media.load();
  return true;
}

const defaultDeps: RefreshDeps = {
  fetchStatus: async (id) => {
    const status = await apiRequestGet<FreshStatus>(`v1/statuses/${id}`);
    return status;
  },
  storeStatus: (status) => {
    store.dispatch(importFetchedStatus(status));
  },
  now: () => Date.now(),
};

/** installs the listener (capture phase: load errors do not bubble); returns the function that removes it */
export function startMediaRefresh(deps: RefreshDeps = defaultDeps): () => void {
  const handler = (event: Event) => {
    const target = event.target;
    if (target instanceof HTMLElement) void refreshOnError(target, deps);
  };
  document.addEventListener('error', handler, true);
  return () => {
    document.removeEventListener('error', handler, true);
  };
}
