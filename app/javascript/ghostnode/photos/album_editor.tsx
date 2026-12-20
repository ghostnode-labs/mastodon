// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode: create / change / sort an album (stage R4). Keyboard first: every post of the album has "up", "down" and "remove"
// buttons (no drag and drop needed). Own posts with images are offered below the list. Server rules (only own posts, no direct posts,
// at most 200 posts): app/models/ghost_album.rb. Idea: Pixelfed collections (v0.15.2, AGPL-3.0-only), own implementation.
import { useCallback, useEffect, useMemo, useState } from 'react';

import { FormattedMessage, defineMessages, useIntl } from 'react-intl';

import { useHistory, useParams } from 'react-router';

import {
  ArrowDownIcon,
  ArrowUpIcon,
  TrashIcon,
  XIcon,
} from '@phosphor-icons/react';
import { Helmet } from '@unhead/react/helmet';

import type { ApiStatusJSON } from '@/mastodon/api_types/statuses';
import { Button, IconButton } from '@/mastodon/components/button';
import { Column } from '@/mastodon/components/column';
import { ColumnHeader } from '@/mastodon/components/column_header';
import { LoadingIndicator } from '@/mastodon/components/loading_indicator';
import { Scrollable } from '@/mastodon/components/scrollable_list/components';
import { useCurrentAccountId } from '@/mastodon/hooks/useAccountId';
import { useAppSelector } from '@/mastodon/store';

import type { AlbumVisibility } from './api';
import {
  apiCreateAlbum,
  apiDeleteAlbum,
  apiGetAlbum,
  apiGetAlbumStatuses,
  apiGetOwnPhotoStatuses,
  apiUpdateAlbum,
} from './api';
import { MAX_ALBUM_ITEMS, addItem, moveItem, removeItem } from './order';

const messages = defineMessages({
  newTitle: {
    id: 'ghostnode.photos.editor.title_new',
    defaultMessage: 'New album',
  },
  editTitle: {
    id: 'ghostnode.photos.editor.title_edit',
    defaultMessage: 'Edit album',
  },
  moveUp: { id: 'ghostnode.photos.editor.up', defaultMessage: 'Move up' },
  moveDown: { id: 'ghostnode.photos.editor.down', defaultMessage: 'Move down' },
  remove: {
    id: 'ghostnode.photos.editor.remove',
    defaultMessage: 'Remove from album',
  },
  add: { id: 'ghostnode.photos.editor.add', defaultMessage: 'Add to album' },
  noDescription: {
    id: 'ghostnode.photos.editor.no_description',
    defaultMessage: 'Image without description',
  },
  confirmDelete: {
    id: 'ghostnode.photos.editor.delete_confirm',
    defaultMessage: 'Delete this album? The posts stay as they are.',
  },
});

const TITLE_MAX = 120;
const DESCRIPTION_MAX = 1000;
const PICK_PAGE_SIZE = 40;
const VISIBILITIES: AlbumVisibility[] = ['public', 'unlisted', 'private'];

interface Thumb {
  id: string;
  url: string;
  alt: string;
}

function toThumb(status: ApiStatusJSON): Thumb | null {
  const image = status.media_attachments.find(
    (media) => media.type === 'image',
  );
  if (!image) return null;
  return {
    id: status.id,
    url: image.preview_url,
    alt: image.description ?? '',
  };
}

// ---- one post inside the album (with up / down / remove)
const AlbumRow: React.FC<{
  statusId: string;
  index: number;
  last: boolean;
  thumb?: Thumb;
  onMove: (index: number, delta: -1 | 1) => void;
  onRemove: (statusId: string) => void;
}> = ({ statusId, index, last, thumb, onMove, onRemove }) => {
  const intl = useIntl();
  const alt = thumb?.alt ?? '';
  const up = useCallback(() => {
    onMove(index, -1);
  }, [index, onMove]);
  const down = useCallback(() => {
    onMove(index, 1);
  }, [index, onMove]);
  const remove = useCallback(() => {
    onRemove(statusId);
  }, [onRemove, statusId]);

  return (
    <li className='gn-aedit__row'>
      {thumb && (
        <img
          className='gn-aedit__thumb'
          src={thumb.url}
          alt={thumb.alt}
          loading='lazy'
        />
      )}
      <span className='gn-aedit__caption'>
        {alt.length > 0 ? alt : intl.formatMessage(messages.noDescription)}
      </span>
      <span className='gn-aedit__buttons'>
        <IconButton icon={ArrowUpIcon} disabled={index === 0} onClick={up}>
          {intl.formatMessage(messages.moveUp)}
        </IconButton>
        <IconButton icon={ArrowDownIcon} disabled={last} onClick={down}>
          {intl.formatMessage(messages.moveDown)}
        </IconButton>
        <IconButton icon={XIcon} onClick={remove}>
          {intl.formatMessage(messages.remove)}
        </IconButton>
      </span>
    </li>
  );
};

// ---- one own image post in the pick list (toggle)
const PickTile: React.FC<{
  thumb: Thumb;
  selected: boolean;
  onToggle: (statusId: string, selected: boolean) => void;
}> = ({ thumb, selected, onToggle }) => {
  const intl = useIntl();
  const toggle = useCallback(() => {
    onToggle(thumb.id, selected);
  }, [onToggle, selected, thumb.id]);

  return (
    <div role='listitem' className='gn-pgrid__cell' data-gn-size='s'>
      <button
        type='button'
        className='gn-ptile gn-ptile--pick'
        aria-pressed={selected}
        title={intl.formatMessage(selected ? messages.remove : messages.add)}
        onClick={toggle}
      >
        <img src={thumb.url} alt={thumb.alt} loading='lazy' />
        {selected && (
          <span className='gn-ptile__mark' aria-hidden='true'>
            ✓
          </span>
        )}
      </button>
    </div>
  );
};

const VisibilityOption: React.FC<{
  value: AlbumVisibility;
  checked: boolean;
  onSelect: (value: AlbumVisibility) => void;
}> = ({ value, checked, onSelect }) => {
  const select = useCallback(() => {
    onSelect(value);
  }, [onSelect, value]);

  return (
    <label className='gn-aedit__radio'>
      <input
        type='radio'
        name='visibility'
        value={value}
        checked={checked}
        onChange={select}
      />
      <span>
        {value === 'public' && (
          <FormattedMessage
            id='ghostnode.photos.visibility.public'
            defaultMessage='Public'
          />
        )}
        {value === 'unlisted' && (
          <FormattedMessage
            id='ghostnode.photos.visibility.unlisted'
            defaultMessage='Unlisted (only with the link)'
          />
        )}
        {value === 'private' && (
          <FormattedMessage
            id='ghostnode.photos.visibility.private'
            defaultMessage='Followers only'
          />
        )}
      </span>
    </label>
  );
};

export const AlbumEditor: React.FC<{ multiColumn?: boolean }> = ({
  multiColumn,
}) => {
  const intl = useIntl();
  const history = useHistory();
  const { id } = useParams<{ id?: string }>();
  const me = useCurrentAccountId();
  const myAcct = useAppSelector((state) =>
    me ? state.accounts.get(me)?.acct : undefined,
  );

  const [title, setTitle] = useState('');
  const [description, setDescription] = useState('');
  const [visibility, setVisibility] = useState<AlbumVisibility>('public');
  const [ids, setIds] = useState<string[]>([]);
  const [known, setKnown] = useState<Record<string, Thumb>>({});
  const [candidates, setCandidates] = useState<string[]>([]);
  const [moreAfter, setMoreAfter] = useState<string | undefined>();
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<'load' | 'save' | null>(null);

  const remember = useCallback((statuses: ApiStatusJSON[]) => {
    setKnown((current) => {
      const next = { ...current };
      for (const status of statuses) {
        const thumb = toThumb(status);
        if (thumb) next[status.id] = thumb;
      }
      return next;
    });
  }, []);

  const addCandidates = useCallback(
    (statuses: ApiStatusJSON[]) => {
      remember(statuses);
      setCandidates((current) => [
        ...current,
        ...statuses
          .filter((status) => status.visibility !== 'direct' && toThumb(status))
          .map((status) => status.id)
          .filter((statusId) => !current.includes(statusId)),
      ]);
      setMoreAfter(
        statuses.length >= PICK_PAGE_SIZE ? statuses.at(-1)?.id : undefined,
      );
    },
    [remember],
  );

  useEffect(() => {
    if (!me) return;
    const controller = new AbortController();
    void (async () => {
      try {
        if (id) {
          const [album, statuses] = await Promise.all([
            apiGetAlbum(id),
            apiGetAlbumStatuses(id),
          ]);
          if (controller.signal.aborted) return;
          setTitle(album.title);
          setDescription(album.description);
          setVisibility(album.visibility);
          setIds(statuses.map((status) => status.id));
          remember(statuses);
        }
        const own = await apiGetOwnPhotoStatuses(me);
        if (!controller.signal.aborted) addCandidates(own);
      } catch {
        if (!controller.signal.aborted) setError('load');
      } finally {
        if (!controller.signal.aborted) setLoading(false);
      }
    })();
    return () => {
      controller.abort();
    };
  }, [id, me, remember, addCandidates]);

  const handleMore = useCallback(() => {
    if (!me || !moreAfter) return;
    apiGetOwnPhotoStatuses(me, moreAfter)
      .then(addCandidates)
      .catch(() => {
        setError('load');
      });
  }, [addCandidates, me, moreAfter]);

  const handleMove = useCallback((index: number, delta: -1 | 1) => {
    setIds((current) => moveItem(current, index, delta));
  }, []);

  const handleRemove = useCallback((statusId: string) => {
    setIds((current) => removeItem(current, statusId));
  }, []);

  const handleToggle = useCallback((statusId: string, selected: boolean) => {
    setIds((current) =>
      selected
        ? removeItem(current, statusId)
        : addItem(current, statusId, MAX_ALBUM_ITEMS),
    );
  }, []);

  const handleTitle = useCallback(
    (event: React.ChangeEvent<HTMLInputElement>) => {
      setTitle(event.target.value);
    },
    [],
  );

  const handleDescription = useCallback(
    (event: React.ChangeEvent<HTMLTextAreaElement>) => {
      setDescription(event.target.value);
    },
    [],
  );

  const handleSubmit = useCallback(
    (event: React.SyntheticEvent<HTMLFormElement>) => {
      event.preventDefault();
      setSaving(true);
      setError(null);
      const payload = { title, description, visibility, status_ids: ids };
      (id ? apiUpdateAlbum(id, payload) : apiCreateAlbum(payload))
        .then((album) => {
          history.push(`/albums/${album.id}`);
        })
        .catch(() => {
          setError('save');
          setSaving(false);
        });
    },
    [description, history, id, ids, title, visibility],
  );

  const handleDelete = useCallback(() => {
    if (!id) return;

    if (!window.confirm(intl.formatMessage(messages.confirmDelete))) return;
    apiDeleteAlbum(id)
      .then(() => {
        history.push(myAcct ? `/@${myAcct}/albums` : '/home');
      })
      .catch(() => {
        setError('save');
      });
  }, [history, id, intl, myAcct]);

  const inAlbum = useMemo(() => new Set(ids), [ids]);
  const heading = intl.formatMessage(
    id ? messages.editTitle : messages.newTitle,
  );

  return (
    <Column bindToDocument={!multiColumn} label={heading}>
      <ColumnHeader title={heading} withBackButton />
      <Scrollable>
        {loading ? (
          <LoadingIndicator />
        ) : (
          <form className='gn-photos gn-aedit' onSubmit={handleSubmit}>
            {error && (
              <p className='gn-photos__empty gn-photos__error' role='alert'>
                {error === 'load' ? (
                  <FormattedMessage
                    id='ghostnode.photos.error'
                    defaultMessage='Could not load. Please try again.'
                  />
                ) : (
                  <FormattedMessage
                    id='ghostnode.photos.editor.save_error'
                    defaultMessage='Could not save. Please check the title and try again.'
                  />
                )}
              </p>
            )}

            <div className='gn-pgrid'>
              <fieldset className='gn-aedit__card' data-gn-size='m'>
                <label className='gn-aedit__field'>
                  <span>
                    <FormattedMessage
                      id='ghostnode.photos.editor.name'
                      defaultMessage='Title'
                    />
                  </span>
                  <input
                    type='text'
                    required
                    maxLength={TITLE_MAX}
                    value={title}
                    onChange={handleTitle}
                  />
                </label>
                <label className='gn-aedit__field'>
                  <span>
                    <FormattedMessage
                      id='ghostnode.photos.editor.description'
                      defaultMessage='Description (optional)'
                    />
                  </span>
                  <textarea
                    rows={4}
                    maxLength={DESCRIPTION_MAX}
                    value={description}
                    onChange={handleDescription}
                  />
                </label>
              </fieldset>

              <fieldset className='gn-aedit__card' data-gn-size='m'>
                <legend>
                  <FormattedMessage
                    id='ghostnode.photos.editor.visibility'
                    defaultMessage='Who can see the album'
                  />
                </legend>
                {VISIBILITIES.map((value) => (
                  <VisibilityOption
                    key={value}
                    value={value}
                    checked={visibility === value}
                    onSelect={setVisibility}
                  />
                ))}
                <p className='gn-aedit__hint'>
                  <FormattedMessage
                    id='ghostnode.photos.editor.visibility_hint'
                    defaultMessage='Private posts are never shown in a public album and never sent to other servers. Other people only see the posts they may see anyway.'
                  />
                </p>
              </fieldset>

              <section
                className='gn-aedit__card'
                data-gn-size='xl'
                aria-labelledby='gn-aedit-list'
              >
                <h2 id='gn-aedit-list'>
                  <FormattedMessage
                    id='ghostnode.photos.editor.in_album'
                    defaultMessage='Posts in the album ({count}/{max})'
                    values={{ count: ids.length, max: MAX_ALBUM_ITEMS }}
                  />
                </h2>
                {ids.length === 0 ? (
                  <p className='gn-aedit__hint'>
                    <FormattedMessage
                      id='ghostnode.photos.editor.in_album_empty'
                      defaultMessage='Add images from the list below.'
                    />
                  </p>
                ) : (
                  <ol className='gn-aedit__list'>
                    {ids.map((statusId, index) => (
                      <AlbumRow
                        key={statusId}
                        statusId={statusId}
                        index={index}
                        last={index === ids.length - 1}
                        thumb={known[statusId]}
                        onMove={handleMove}
                        onRemove={handleRemove}
                      />
                    ))}
                  </ol>
                )}
              </section>

              <section
                className='gn-aedit__card'
                data-gn-size='xl'
                aria-labelledby='gn-aedit-pick'
              >
                <h2 id='gn-aedit-pick'>
                  <FormattedMessage
                    id='ghostnode.photos.editor.pick'
                    defaultMessage='Your image posts'
                  />
                </h2>
                <div className='gn-pgrid gn-pgrid--tiles' role='list'>
                  {candidates.map((statusId) => {
                    const thumb = known[statusId];
                    return thumb ? (
                      <PickTile
                        key={statusId}
                        thumb={thumb}
                        selected={inAlbum.has(statusId)}
                        onToggle={handleToggle}
                      />
                    ) : null;
                  })}
                </div>
                {moreAfter && (
                  <div className='gn-photos__more'>
                    <Button onClick={handleMore}>
                      <FormattedMessage
                        id='ghostnode.photos.more'
                        defaultMessage='Load more'
                      />
                    </Button>
                  </div>
                )}
              </section>
            </div>

            <div className='gn-photos__actions'>
              <Button
                type='submit'
                variant='solid'
                color='accent'
                loading={saving}
              >
                <FormattedMessage
                  id='ghostnode.photos.editor.save'
                  defaultMessage='Save album'
                />
              </Button>
              {id && (
                <Button
                  variant='tonal'
                  color='destructive'
                  leadingIcon={TrashIcon}
                  onClick={handleDelete}
                >
                  <FormattedMessage
                    id='ghostnode.photos.editor.delete'
                    defaultMessage='Delete album'
                  />
                </Button>
              )}
            </div>
          </form>
        )}
      </Scrollable>
      <Helmet>
        <title>{heading}</title>
        <meta name='robots' content='noindex' />
      </Helmet>
    </Column>
  );
};

// eslint-disable-next-line import/no-default-export
export default AlbumEditor;
