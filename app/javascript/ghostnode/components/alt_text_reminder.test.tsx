// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
import { IntlProvider } from 'react-intl';

import { render, screen } from '@testing-library/react';

import { AltTextReminder, countMissingDescriptions } from './alt_text_reminder';

const view = (missing: number) =>
  render(
    <IntlProvider locale='en' messages={{}}>
      <AltTextReminder missing={missing} />
    </IntlProvider>,
  );

describe('GhostNode alt text reminder', () => {
  it('counts only images without a description', () => {
    expect(
      countMissingDescriptions([
        { type: 'image', description: 'Ein Hund' },
        { type: 'image', description: '' },
        { type: 'image', description: '   ' },
        { type: 'image', description: null },
        { type: 'video', description: '' },
      ]),
    ).toBe(3);
  });

  it('stays hidden when every image is described', () => {
    view(0);
    expect(screen.queryByRole('note')).toBeNull();
  });

  it('shows a note (no blocking element) when descriptions are missing', () => {
    view(2);
    const note = screen.getByRole('note');
    expect(note.textContent).toContain('2 images have no description');
    expect(screen.queryByRole('button')).toBeNull();
  });
});
