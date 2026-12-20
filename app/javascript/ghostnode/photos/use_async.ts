// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode: small loader hook of the photo pages (stage R4): runs a request, keeps result / error / loading state.
import { useEffect, useRef, useState } from 'react';

export type AsyncState<T> =
  | { status: 'loading' }
  | { status: 'error'; error: unknown }
  | { status: 'ready'; data: T };

export function httpStatusOf(error: unknown): number | undefined {
  const response = (error as { response?: { status?: number } } | null)
    ?.response;
  return response?.status;
}

/**
 * Runs `load` again whenever `key` changes (`null` = nothing to load yet). While the answer belongs to an older key the
 * state is "loading", so a page never shows the data of the previous album or profile.
 */
export function useAsync<T>(
  load: () => Promise<T>,
  key: string | null,
): AsyncState<T> {
  const [done, setDone] = useState<{
    key: string;
    state: AsyncState<T>;
  } | null>(null);
  const loadRef = useRef(load);

  useEffect(() => {
    loadRef.current = load;
  });

  useEffect(() => {
    if (key === null) return;
    const controller = new AbortController();
    void (async () => {
      try {
        const data = await loadRef.current();
        if (!controller.signal.aborted)
          setDone({ key, state: { status: 'ready', data } });
      } catch (error) {
        if (!controller.signal.aborted)
          setDone({ key, state: { status: 'error', error } });
      }
    })();
    return () => {
      controller.abort();
    };
  }, [key]);

  return done?.key === key ? done.state : { status: 'loading' };
}
