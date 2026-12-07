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

Tests: `spec/ghostnode/`, `app/javascript/mastodon/components/role_marks/role_marks.test.tsx`.

## Build & run

The image is built on the GhostNode server itself (no external registry):
`ghostnode mastodon quelle ghostnode` (switch) · `ghostnode mastodon quelle original` (back to upstream).
