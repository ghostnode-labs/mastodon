// GhostNode: native role marks next to display names (posts, notifications, account cards).
// Own implementation for the GhostNode fork (AGPL-3.0, like Mastodon). Data source: the
// highlighted roles Mastodon already sends for local accounts (REST::AccountSerializer#roles).
import type { CSSProperties, FC } from 'react';

import type { Account, AccountShapeFull } from '@/mastodon/models/account';

interface RoleLike {
  id: string;
  name: string;
  color: string;
  badge_url?: string | null;
}

const MAX_MARKS = 2;
const COLOR_RE = /^#[0-9a-f]{6}$/i;

function rolesOf(account: Account | AccountShapeFull | null | undefined) {
  if (!account) return [] as RoleLike[];
  const raw = account.roles as unknown;
  let list: unknown[] = [];
  if (Array.isArray(raw)) list = raw;
  else if (raw && typeof (raw as { toArray?: unknown }).toArray === 'function')
    list = (raw as { toArray: () => unknown[] }).toArray();
  return list
    .filter(
      (r): r is RoleLike =>
        typeof r === 'object' &&
        r !== null &&
        typeof (r as RoleLike).name === 'string' &&
        (r as RoleLike).name !== '',
    )
    .slice(0, MAX_MARKS);
}

/** GhostNode seal with check – used for role marks and role badges. Colour via --gn-role-color. */
export const RoleSeal: FC = () => (
  <svg viewBox='0 0 24 24' aria-hidden='true' focusable='false'>
    <path
      className='gn-role-mark__seal'
      d='M12 1.5l2.6 2 3.2-.4 1.2 3 3 1.2-.4 3.2 2 2.6-2 2.6.4 3.2-3 1.2-1.2 3-3.2-.4-2.6 2-2.6-2-3.2.4-1.2-3-3-1.2.4-3.2-2-2.6 2-2.6-.4-3.2 3-1.2 1.2-3 3.2.4z'
    />
    <path
      className='gn-role-mark__check'
      d='M7.5 12.4l3 3 6-6.3'
      fill='none'
      strokeWidth='2.4'
      strokeLinecap='round'
      strokeLinejoin='round'
    />
  </svg>
);

/** Custom badge image URL; only http(s) is accepted, anything else falls back to the seal. */
export function roleBadgeUrl(
  url: string | null | undefined,
): string | undefined {
  return typeof url === 'string' && /^https?:\/\//i.test(url) ? url : undefined;
}

/** Custom badge image (decorative) or, without one, the GhostNode seal. */
export const RoleBadgeImage: FC<{ url?: string | null }> = ({ url }) => {
  const src = roleBadgeUrl(url);
  return src ? (
    <img className='gn-role-mark__img' src={src} alt='' draggable={false} />
  ) : (
    <RoleSeal />
  );
};

/** Inline style that sets the role colour (only valid #rrggbb values, never free CSS). */
export function roleColorStyle(
  color: string | undefined,
): CSSProperties | undefined {
  return color && COLOR_RE.test(color)
    ? ({ '--gn-role-color': color } as CSSProperties)
    : undefined;
}

export const RoleMarks: FC<{
  account: Account | AccountShapeFull | null | undefined;
}> = ({ account }) => {
  const roles = rolesOf(account);
  if (roles.length === 0) return null;

  return (
    <span className='gn-role-marks'>
      {roles.map((role) => (
        <span
          key={role.id}
          className='gn-role-mark'
          role='img'
          aria-label={role.name}
          title={role.name}
          style={roleColorStyle(role.color)}
        >
          <RoleBadgeImage url={role.badge_url} />
        </span>
      ))}
    </span>
  );
};
