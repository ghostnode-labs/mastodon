// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode: one album (stage R4): title, text and the posts as a photo grid, in the saved order. Only posts the viewer may see
// are delivered by the server. Idea: Pixelfed collections (v0.15.2, AGPL-3.0-only), own implementation.
import { useEffect } from 'react';

import { FormattedMessage } from 'react-intl';

import { useParams } from 'react-router';

import { PencilSimpleIcon } from '@phosphor-icons/react';
import { Helmet } from '@unhead/react/helmet';

import { importFetchedStatuses } from '@/mastodon/actions/importer';
import { Button } from '@/mastodon/components/button';
import { Column } from '@/mastodon/components/column';
import { ColumnHeader } from '@/mastodon/components/column_header';
import { LoadingIndicator } from '@/mastodon/components/loading_indicator';
import { Scrollable } from '@/mastodon/components/scrollable_list/components';
import { useCurrentAccountId } from '@/mastodon/hooks/useAccountId';
import { useAppDispatch } from '@/mastodon/store';

import { apiGetAlbum, apiGetAlbumStatuses } from './api';
import { PhotoGrid } from './photo_tile';
import { httpStatusOf, useAsync } from './use_async';
import { VisibilityLabel } from './visibility';

export const AlbumView: React.FC<{ multiColumn?: boolean }> = ({
  multiColumn,
}) => {
  const { id } = useParams<{ id?: string }>();
  const dispatch = useAppDispatch();
  const me = useCurrentAccountId();
  const state = useAsync(async () => {
    const albumId = id ?? '';
    const [album, statuses] = await Promise.all([
      apiGetAlbum(albumId),
      apiGetAlbumStatuses(albumId),
    ]);
    return { album, statuses };
  }, id ?? null);

  useEffect(() => {
    if (state.status === 'ready') {
      dispatch(importFetchedStatuses(state.data.statuses));
    }
  }, [dispatch, state]);

  const title = state.status === 'ready' ? state.data.album.title : '';
  const own = state.status === 'ready' && state.data.album.account_id === me;

  return (
    <Column bindToDocument={!multiColumn} label={title || undefined}>
      <ColumnHeader title={title} withBackButton />
      <Scrollable>
        <section className='gn-photos'>
          {state.status === 'loading' && <LoadingIndicator />}
          {state.status === 'error' && (
            <p className='gn-photos__empty' role='alert'>
              {httpStatusOf(state.error) === 404 ? (
                <FormattedMessage
                  id='ghostnode.photos.album.missing'
                  defaultMessage='This album does not exist or is not visible to you.'
                />
              ) : (
                <FormattedMessage
                  id='ghostnode.photos.error'
                  defaultMessage='Could not load. Please try again.'
                />
              )}
            </p>
          )}
          {state.status === 'ready' && (
            <>
              <header className='gn-photos__head'>
                {state.data.album.description && (
                  <p className='gn-photos__text'>
                    {state.data.album.description}
                  </p>
                )}
                <p className='gn-photos__meta'>
                  <FormattedMessage
                    id='ghostnode.photos.albums.count'
                    defaultMessage='{count, plural, one {# post} other {# posts}}'
                    values={{ count: state.data.statuses.length }}
                  />
                  {own && (
                    <>
                      {' · '}
                      <VisibilityLabel
                        visibility={state.data.album.visibility}
                      />
                    </>
                  )}
                </p>
                {own && (
                  <Button
                    as='link'
                    to={`/albums/${state.data.album.id}/edit`}
                    leadingIcon={PencilSimpleIcon}
                  >
                    <FormattedMessage
                      id='ghostnode.photos.album.edit'
                      defaultMessage='Edit album'
                    />
                  </Button>
                )}
              </header>
              {state.data.statuses.length === 0 ? (
                <p className='gn-photos__empty'>
                  <FormattedMessage
                    id='ghostnode.photos.album.empty'
                    defaultMessage='No posts in this album yet.'
                  />
                </p>
              ) : (
                <PhotoGrid
                  statusIds={state.data.statuses.map((status) => status.id)}
                />
              )}
            </>
          )}
        </section>
      </Scrollable>
      <Helmet>
        <title>{title}</title>
        <meta name='robots' content='noindex' />
      </Helmet>
    </Column>
  );
};

// eslint-disable-next-line import/no-default-export
export default AlbumView;
