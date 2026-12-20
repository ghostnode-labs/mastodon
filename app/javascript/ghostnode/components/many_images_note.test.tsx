// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
import { IntlProvider } from 'react-intl';

import { render, screen } from '@testing-library/react';

import { MANY_IMAGES_THRESHOLD, ManyImagesNote } from './many_images_note';

const view = (count: number) =>
  render(
    <IntlProvider locale='de' messages={{}}>
      <ManyImagesNote count={count} />
    </IntlProvider>,
  );

describe('GhostNode note for more than 4 images', () => {
  it('stays hidden up to the threshold', () => {
    view(MANY_IMAGES_THRESHOLD);
    expect(screen.queryByRole('note')).toBeNull();
  });

  it('shows the note above the threshold', () => {
    view(MANY_IMAGES_THRESHOLD + 1);
    expect(screen.getByRole('note')).toBeTruthy();
  });
});
