// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode: labels of the album visibility (stage R4).
import { FormattedMessage } from 'react-intl';

import type { AlbumVisibility } from './api';

export const VisibilityLabel: React.FC<{ visibility: AlbumVisibility }> = ({
  visibility,
}) => {
  switch (visibility) {
    case 'public':
      return (
        <FormattedMessage
          id='ghostnode.photos.visibility.public'
          defaultMessage='Public'
        />
      );
    case 'unlisted':
      return (
        <FormattedMessage
          id='ghostnode.photos.visibility.unlisted'
          defaultMessage='Unlisted (only with the link)'
        />
      );
    default:
      return (
        <FormattedMessage
          id='ghostnode.photos.visibility.private'
          defaultMessage='Followers only'
        />
      );
  }
};
