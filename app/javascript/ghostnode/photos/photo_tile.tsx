// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode: one square tile of a photo grid (stage R4): first image of a post; click opens the image view (viewer between the
// sidebars). Sensitive posts and posts with a content warning stay hidden behind a button until the person shows them.
// Idea of the photo grid: Pixelfed v0.15.2 (AGPL-3.0-only), own implementation.
import { useCallback, useState } from 'react';

import { useIntl, defineMessages } from 'react-intl';

import type { List as ImmutableList } from 'immutable';

import { openModal } from '@/mastodon/actions/modal';
import { Blurhash } from '@/mastodon/components/blurhash';
import { displayMedia, useBlurhash } from '@/mastodon/initial_state';
import type { MediaAttachment } from '@/mastodon/models/status';
import { useAppDispatch, useAppSelector } from '@/mastodon/store';

import { linkAriaLabel } from './a11y';

const messages = defineMessages({
  open: {
    id: 'ghostnode.photos.tile.open',
    defaultMessage: 'Open image of {name}',
  },
  openNoName: {
    id: 'ghostnode.photos.tile.open_no_name',
    defaultMessage: 'Open image',
  },
  show: {
    id: 'ghostnode.photos.tile.show',
    defaultMessage: 'Show sensitive image',
  },
  count: {
    id: 'ghostnode.photos.tile.count',
    defaultMessage: '{count} images in this post',
  },
});

export function firstImage(
  media: ImmutableList<MediaAttachment>,
): MediaAttachment | undefined {
  return media.find((item) => item.get('type') === 'image');
}

export const PhotoTile: React.FC<{ statusId: string }> = ({ statusId }) => {
  const intl = useIntl();
  const dispatch = useAppDispatch();
  const status = useAppSelector((state) => state.statuses.get(statusId));
  const account = useAppSelector((state) =>
    status ? state.accounts.get(status.get('account') as string) : undefined,
  );
  const sensitive = !!(status?.get('sensitive') || status?.get('spoiler_text'));
  const [shown, setShown] = useState(
    displayMedia === 'show_all' || (displayMedia !== 'hide_all' && !sensitive),
  );

  const media = status?.get('media_attachments') as
    ImmutableList<MediaAttachment> | undefined;
  const images = media?.filter((item) => item.get('type') === 'image');
  const cover = media ? firstImage(media) : undefined;

  const handleClick = useCallback(
    (event: React.MouseEvent<HTMLAnchorElement>) => {
      if (event.button !== 0 || event.ctrlKey || event.metaKey) return;
      event.preventDefault();
      if (!shown) {
        setShown(true);
        return;
      }
      if (!status) return;
      const own = (
        status.get('media_attachments') as ImmutableList<MediaAttachment>
      ).filter((item) => item.get('type') === 'image');
      dispatch(
        openModal({
          modalType: 'MEDIA',
          modalProps: {
            media: own,
            index: 0,
            statusId,
            lang: status.get('language'),
          },
        }),
      );
    },
    [dispatch, shown, status, statusId],
  );

  if (!status || !cover) return null;

  const description = cover.get('description') as string | undefined;
  const count = images?.size ?? 1;
  const label = account
    ? intl.formatMessage(shown ? messages.open : messages.show, {
        name: account.get('display_name') || account.get('acct'),
      })
    : intl.formatMessage(shown ? messages.openNoName : messages.show);

  return (
    <div className='gn-ptile'>
      {!shown && (
        <Blurhash
          hash={cover.get('blurhash') as string}
          className='gn-ptile__blur'
          dummy={!useBlurhash}
        />
      )}
      <a
        className='gn-ptile__link'
        href={`/@${account?.get('acct') as string}/${statusId}`}
        onClick={handleClick}
        aria-label={linkAriaLabel(shown, description, label)}
      >
        {shown && (
          <img
            src={cover.get('preview_url') as string}
            alt={description ?? ''}
            lang={status.get('language') as string | undefined}
            loading='lazy'
          />
        )}
        {!shown && <span className='gn-ptile__hint'>{label}</span>}
      </a>
      {shown && count > 1 && (
        <span
          className='gn-ptile__count'
          role='img'
          aria-label={intl.formatMessage(messages.count, { count })}
          title={intl.formatMessage(messages.count, { count })}
        >
          {count}
        </span>
      )}
    </div>
  );
};

export const PhotoGrid: React.FC<{ statusIds: string[] }> = ({ statusIds }) => (
  <div className='gn-pgrid gn-pgrid--tiles' role='list'>
    {statusIds.map((id) => (
      <div role='listitem' key={id} className='gn-pgrid__cell' data-gn-size='s'>
        <PhotoTile statusId={id} />
      </div>
    ))}
  </div>
);
