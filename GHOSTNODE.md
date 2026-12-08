# GhostNode Mastodon

This is the GhostNode Labs fork of [Mastodon](https://github.com/mastodon/mastodon), running on
`social.ghostnode-labs.dev`. Licence: **AGPL-3.0** (unchanged, see `LICENSE`). The source of the running
version is always this repository, branch `ghostnode`.

## Base

- Upstream tag **v5.0.0** (`0406ba2`). Every GhostNode change is a separate, small commit on top, so a new
  upstream release can be applied by replaying these commits.

## Changes

| Area        | Files                                                                                                                          | What                                                                                               |
| ----------- | ------------------------------------------------------------------------------------------------------------------------------ | -------------------------------------------------------------------------------------------------- |
| Source link | `config/mastodon.yml`                                                                                                          | Default repository `ghostnode-labs/mastodon`, version metadata `+ghostnode` (AGPL source offer)    |
| Role marks  | `app/javascript/mastodon/components/role_marks/`, `components/display_name/no-domain.tsx`, `styles/ghostnode/_role_marks.scss` | Coloured seal with check next to display names for highlighted roles (posts, notifications, cards) |
| Design      | `styles/ghostnode/_theme.scss`, `styles/application.scss`                                                                      | GhostNode look (same tokens as ghostnode-labs.dev), dark + light, contrast ≥ 4.5:1, text ≥ 12px    |
| Sign-in | `app/lib/ghostnode_sso.rb`, `user/omniauthable.rb`, CSP/initial state/helpers | `GHOSTNODE_ONE_CLICK_SSO=true` + `ONE_CLICK_SSO_LOGIN=true`: "Sign in" goes straight to GhostNode, the password form stays at `/auth/sign_in` (owner emergency access). New SSO accounts get the GhostNode user name (`preferred_username`) instead of the numeric id; fallback to the id if empty/blocked; identities stay bound to `sub` |
| Post length | `status_length_validator.rb`, `form/admin_settings.rb`, admin → Appearance | Admin setting "Character limit for posts" (500–10000, empty = 500), announced to apps via the instance API |
| Backfill | `app/lib/ghostnode/backfill.rb`, `app/services/ghostnode/backfill_account_service.rb`, `app/workers/ghostnode/backfill_account_worker.rb`, hooks in `follow_service.rb` and `api/v1/accounts/statuses_controller.rb`, `form/admin_settings.rb`, admin → Discovery | Opt-in (`ghostnode_backfill_enabled`, `ghostnode_backfill_limit` 10–100, default 40): loads the latest public posts of a remote account from its outbox (max. 3 pages) when a local user follows it or opens its profile (first page, fewer known posts than the limit). Once per account per 24 h, max. 20 per hour per server (Redis). Only public `Create` activities; posts from the last 6 h are skipped so nothing is fanned out or notified; no boosts |
| Role badge image | `db/migrate/*ghostnode_badge_shortcode*`, `user_role.rb`, `admin/roles_controller.rb`, `admin/roles/_form.html.haml`, `rest/role_serializer.rb`, `role_marks/index.tsx`, `account_header/badges.tsx` | Admin → Roles: optional badge = shortcode of a local enabled custom emoji (`user_roles.ghostnode_badge_shortcode`, validated); empty = coloured seal. API field `badge_url` (static emoji URL) shown next to names and in profile badges |

Tests: `spec/ghostnode/` (incl. backfill: service, worker, triggers, admin form, view), `app/javascript/mastodon/components/role_marks/role_marks.test.tsx`; role badge: `spec/ghostnode/role_badge_spec.rb`.

## Build & run

The image is built on the GhostNode server itself (no external registry):
`ghostnode mastodon quelle ghostnode` (switch) · `ghostnode mastodon quelle original` (back to upstream).
