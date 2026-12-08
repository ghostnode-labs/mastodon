// GhostNode fork: tests for the native role marks.
import { render, screen } from '@testing-library/react';

import { accountFactoryState } from '@/testing/factories';

import { RoleMarks } from './index';

const role = (
  id: string,
  name: string,
  color: string,
  badge_url?: string | null,
) => ({
  badge_url,
  id,
  name,
  color,
  permissions: '0',
  highlighted: true,
  collection_limit: 0,
});

describe('RoleMarks', () => {
  it('renders nothing without roles', () => {
    const { container } = render(<RoleMarks account={accountFactoryState()} />);
    expect(container.firstChild).toBeNull();
  });

  it('renders nothing without an account', () => {
    const { container } = render(<RoleMarks account={null} />);
    expect(container.firstChild).toBeNull();
  });

  it('shows one labelled mark per role with its colour', () => {
    const account = accountFactoryState({
      roles: [role('1', 'Moderator', '#16a34a')],
    });
    render(<RoleMarks account={account} />);
    const mark = screen.getByRole('img', { name: 'Moderator' });
    expect(mark.getAttribute('title')).toBe('Moderator');
    expect(mark.getAttribute('style')).toContain('#16a34a');
  });

  it('ignores invalid colours and caps the number of marks', () => {
    const account = accountFactoryState({
      roles: [
        role('1', 'Admin', 'red;background:url(x)'),
        role('2', 'VIP', '#eab308'),
        role('3', 'Bot', '#64748b'),
      ],
    });
    render(<RoleMarks account={account} />);
    const marks = screen.getAllByRole('img');
    expect(marks).toHaveLength(2);
    expect(marks[0]?.getAttribute('style')).toBeNull();
  });

  it('shows the custom badge image instead of the seal', () => {
    const account = accountFactoryState({
      roles: [role('1', 'Owner', '#16a34a', 'https://example.com/owner.png')],
    });
    const { container } = render(<RoleMarks account={account} />);
    const img = container.querySelector('img');
    expect(img?.getAttribute('src')).toBe('https://example.com/owner.png');
    expect(img?.getAttribute('alt')).toBe('');
    expect(container.querySelector('svg')).toBeNull();
    expect(screen.getByRole('img', { name: 'Owner' })).toBeTruthy();
  });

  it('ignores non-http badge URLs and falls back to the seal', () => {
    const account = accountFactoryState({
      roles: [role('1', 'Owner', '#16a34a', 'javascript:alert(1)')],
    });
    const { container } = render(<RoleMarks account={account} />);
    expect(container.querySelector('img')).toBeNull();
    expect(container.querySelector('svg')).not.toBeNull();
  });

  it('uses the seal when no badge URL is set', () => {
    const account = accountFactoryState({
      roles: [role('1', 'Owner', '#16a34a', null)],
    });
    const { container } = render(<RoleMarks account={account} />);
    expect(container.querySelector('svg')).not.toBeNull();
  });
});
