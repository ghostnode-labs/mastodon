// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode: "Bilder entdecken" (stage R4): public local image posts as a grid. No ranking, no tracking, no sensitive or
// 18+ posts (the server leaves them out, see Ghostnode::PhotoFeed). Idea: Pixelfed's Discover (v0.15.2, AGPL-3.0-only), own implementation.
import { useCallback, useEffect, useState } from 'react';

import { FormattedMessage, defineMessages, useIntl } from 'react-intl';

import { Helmet } from '@unhead/react/helmet';

import { importFetchedStatuses } from '@/mastodon/actions/importer';
import type { ApiStatusJSON } from '@/mastodon/api_types/statuses';
import { Button } from '@/mastodon/components/button';
import { Column } from '@/mastodon/components/column';
import { ColumnHeader } from '@/mastodon/components/column_header';
import { LoadingIndicator } from '@/mastodon/components/loading_indicator';
import { Scrollable } from '@/mastodon/components/scrollable_list/components';
import { useAppDispatch } from '@/mastodon/store';

import { DISCOVER_PAGE_SIZE, apiGetDiscoverPhotos } from './api';
import { PhotoGrid } from './photo_tile';

const messages = defineMessages({
  title: {
    id: 'ghostnode.photos.discover.title',
    defaultMessage: 'Discover images',
  },
});

interface Page {
  ids: string[];
  hasMore: boolean;
  loading: boolean;
  failed: boolean;
}

const START: Page = { ids: [], hasMore: false, loading: true, failed: false };

export const DiscoverPhotos: React.FC<{ multiColumn?: boolean }> = ({
  multiColumn,
}) => {
  const intl = useIntl();
  const dispatch = useAppDispatch();
  const [page, setPage] = useState<Page>(START);

  const apply = useCallback(
    (statuses: ApiStatusJSON[]) => {
      dispatch(importFetchedStatuses(statuses));
      setPage((current) => ({
        ids: [
          ...current.ids,
          ...statuses
            .map((status) => status.id)
            .filter((id) => !current.ids.includes(id)),
        ],
        hasMore: statuses.length >= DISCOVER_PAGE_SIZE,
        loading: false,
        failed: false,
      }));
    },
    [dispatch],
  );

  const fail = useCallback(() => {
    setPage((current) => ({ ...current, loading: false, failed: true }));
  }, []);

  useEffect(() => {
    apiGetDiscoverPhotos().then(apply).catch(fail);
  }, [apply, fail]);

  const handleMore = useCallback(() => {
    setPage((current) => ({ ...current, loading: true, failed: false }));
    apiGetDiscoverPhotos(page.ids.at(-1)).then(apply).catch(fail);
  }, [apply, fail, page.ids]);

  const title = intl.formatMessage(messages.title);

  return (
    <Column bindToDocument={!multiColumn} label={title}>
      <ColumnHeader title={title} />
      <Scrollable>
        <p className='gn-photos__intro'>
          <FormattedMessage
            id='ghostnode.photos.discover.intro'
            defaultMessage='Public images from this server, newest first. Sensitive or age-restricted posts never appear here.'
          />
        </p>
        <PhotoGrid statusIds={page.ids} />
        {!page.loading && !page.failed && page.ids.length === 0 && (
          <p className='gn-photos__empty'>
            <FormattedMessage
              id='ghostnode.photos.discover.empty'
              defaultMessage='No images here yet. Only public image posts from accounts on this server appear, and only if the account turned on “Feature me in discovery experiences” under Preferences → Public profile – no content warnings, no replies, no boosts.'
            />
          </p>
        )}
        {page.failed && (
          <p className='gn-photos__empty' role='alert'>
            <FormattedMessage
              id='ghostnode.photos.error'
              defaultMessage='Could not load. Please try again.'
            />
          </p>
        )}
        {page.loading && <LoadingIndicator />}
        {!page.loading && (page.hasMore || page.failed) && (
          <div className='gn-photos__more'>
            <Button onClick={handleMore}>
              <FormattedMessage
                id='ghostnode.photos.more'
                defaultMessage='Load more'
              />
            </Button>
          </div>
        )}
      </Scrollable>
      <Helmet>
        <title>{title}</title>
        <meta name='robots' content='noindex' />
      </Helmet>
    </Column>
  );
};

// eslint-disable-next-line import/no-default-export
export default DiscoverPhotos;
