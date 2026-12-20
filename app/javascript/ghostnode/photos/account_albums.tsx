// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode: "Alben" tab of a profile (stage R4): the albums the viewer may see, as cards in the 4-column grid.
// Idea: Pixelfed collections (v0.15.2, AGPL-3.0-only), own implementation.
import { FormattedMessage, defineMessages, useIntl } from 'react-intl';

import { Link } from 'react-router-dom';

import { PlusIcon } from '@phosphor-icons/react';
import { Helmet } from '@unhead/react/helmet';

import { AccountHeader } from '@/mastodon/components/account_header';
import { Button } from '@/mastodon/components/button';
import { Column } from '@/mastodon/components/column';
import { ColumnHeader } from '@/mastodon/components/column_header';
import { DisplayNameSimple } from '@/mastodon/components/display_name/simple';
import { LoadingIndicator } from '@/mastodon/components/loading_indicator';
import { Scrollable } from '@/mastodon/components/scrollable_list/components';
import { useAccount } from '@/mastodon/hooks/useAccount';
import {
  useAccountId,
  useCurrentAccountId,
} from '@/mastodon/hooks/useAccountId';

import type { ApiAlbumJSON } from './api';
import { apiGetAlbumsOfAccount } from './api';
import { useAsync } from './use_async';
import { VisibilityLabel } from './visibility';

const messages = defineMessages({
  title: { id: 'ghostnode.photos.albums.title', defaultMessage: 'Albums' },
});

export const AlbumCard: React.FC<{
  album: ApiAlbumJSON;
  showVisibility: boolean;
}> = ({ album, showVisibility }) => (
  <article className='gn-album-card' data-gn-size='s'>
    <Link to={`/albums/${album.id}`} className='gn-album-card__link'>
      <span className='gn-album-card__cover'>
        {album.cover_url ? (
          <img
            src={album.cover_url}
            alt={album.cover_description ?? ''}
            loading='lazy'
          />
        ) : (
          <span className='gn-album-card__nocover' aria-hidden='true' />
        )}
      </span>
      <span className='gn-album-card__title'>{album.title}</span>
      <span className='gn-album-card__meta'>
        <FormattedMessage
          id='ghostnode.photos.albums.count'
          defaultMessage='{count, plural, one {# post} other {# posts}}'
          values={{ count: album.item_count }}
        />
        {showVisibility && (
          <>
            {' · '}
            <VisibilityLabel visibility={album.visibility} />
          </>
        )}
      </span>
    </Link>
  </article>
);

export const AccountAlbums: React.FC<{ multiColumn?: boolean }> = ({
  multiColumn,
}) => {
  const intl = useIntl();
  const accountId = useAccountId();
  const me = useCurrentAccountId();
  const account = useAccount(accountId);
  const state = useAsync(
    () => apiGetAlbumsOfAccount(accountId ?? ''),
    accountId ?? null,
  );
  const own = !!accountId && accountId === me;
  const title = intl.formatMessage(messages.title);

  return (
    <Column bindToDocument={!multiColumn} label={title}>
      <ColumnHeader
        title={<DisplayNameSimple account={account} />}
        withBackButton
      />
      <Scrollable>
        {accountId && <AccountHeader accountId={accountId} />}
        <section className='gn-photos' aria-label={title}>
          {own && (
            <div className='gn-photos__actions'>
              <Button
                as='link'
                to='/albums/new'
                variant='solid'
                color='accent'
                leadingIcon={PlusIcon}
              >
                <FormattedMessage
                  id='ghostnode.photos.albums.new'
                  defaultMessage='New album'
                />
              </Button>
            </div>
          )}
          {state.status === 'loading' && <LoadingIndicator />}
          {state.status === 'error' && (
            <p className='gn-photos__empty' role='alert'>
              <FormattedMessage
                id='ghostnode.photos.error'
                defaultMessage='Could not load. Please try again.'
              />
            </p>
          )}
          {state.status === 'ready' && state.data.length === 0 && (
            <p className='gn-photos__empty'>
              <FormattedMessage
                id='ghostnode.photos.albums.empty'
                defaultMessage='No albums yet.'
              />
            </p>
          )}
          {state.status === 'ready' && state.data.length > 0 && (
            <div className='gn-pgrid' role='list'>
              {state.data.map((album) => (
                <div
                  role='listitem'
                  key={album.id}
                  className='gn-pgrid__cell'
                  data-gn-size='s'
                >
                  <AlbumCard album={album} showVisibility={own} />
                </div>
              ))}
            </div>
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
export default AccountAlbums;
