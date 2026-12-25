# GhostSocials - GhostNode fork of the Mastodon software

This is the GhostNode Labs fork of [Mastodon](https://github.com/mastodon/mastodon) (derived from the source code of the
Mastodon software), running on `social.ghostnode-labs.dev`. It is not affiliated with or endorsed by Mastodon GmbH;
"Mastodon" and the Mastodon logos are trade marks of Mastodon GmbH and are not used for the GhostNode product or interface.
Licence: **AGPL-3.0-only** for the combined work (details below, see `LICENSE`). The source of the running
version is always this repository, branch `ghostnode`.

## Base

- Upstream tag **v5.0.4** (`ba8e15a133`, merged 2026-12-19; started from v5.0.0 `0406ba2`). Every GhostNode change is a
  separate, small commit on top, so a new upstream release can be merged.

## Project home, provenance, licences

- Plan, rules and stages (R0 ... R9) of GhostSocials: <https://github.com/ghostnode-labs/ghostsozials> (`CLAUDE.md`, `docs/PLAN.md`).
- Licence: Mastodon is **AGPL-3.0-or-later** (copyright "Eugen Rochko & other Mastodon contributors"); upstream files keep
  that licence. GhostNode's own new files are **AGPL-3.0-only**, so the **combined work is distributed under AGPL-3.0-only**
  (the "or later" option of the upstream files allows exactly this; anyone may still take the unchanged upstream files under
  their or-later terms). Bundled third-party assets keep their own licences (fonts OFL-1.1/Apache-2.0, Twemoji CC-BY-4.0, ...).
  Machine-readable: `REUSE.toml`, `LICENSES/`.
- `docs/upstream-manifest.txt` - blob ids of all upstream files at the base (unchanged files need no header).
- `docs/upstream-patches.md` - **every** file the fork changed or added, with date and reason (AGPL section 5 a).
- `docs/third-party.json` - sources and licences in the website's field format (shown on the website page "GhostSocials").
- `docs/us-integrations.md` - US / third-party integrations and their defaults (all off unless the operator enables them; the
  upstream software update check goes through a US CDN and is switched off by the root-script role, stage R8).
- `docs/branding.md` - Mastodon trade mark policy summary and the Mastodon logos/mascots/texts to replace (stage R3).
- Check: `ruby bin/ghostnode-provenance` (and `reuse lint`); CI job `.github/workflows/ghostnode-provenance.yml`. Ported code from other
  projects needs the header `Copyright` / `SPDX-License-Identifier` / `Ported-from:` / `Changes (YYYY-MM-DD):`.
- Every change of an upstream file must be added to `docs/upstream-patches.md` in the same commit.

## Changes

| Area             | Files                                                                                                                                                                                                                                                             | What                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| ---------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Source link      | `config/mastodon.yml`                                                                                                                                                                                                                                             | Default repository `ghostnode-labs/mastodon`, version metadata `+ghostnode` (AGPL source offer)                                                                                                                                                                                                                                                                                                                                                               |
| Role marks       | `app/javascript/mastodon/components/role_marks/`, `components/display_name/no-domain.tsx`, `styles/ghostnode/_role_marks.scss`                                                                                                                                    | Coloured seal with check next to display names for highlighted roles (posts, notifications, cards)                                                                                                                                                                                                                                                                                                                                                            |
| Design           | `styles/ghostnode/_theme.scss`, `styles/application.scss`                                                                                                                                                                                                         | GhostNode look (same tokens as ghostnode-labs.dev), dark + light, contrast ≥ 4.5:1, text ≥ 12px                                                                                                                                                                                                                                                                                                                                                               |
| Sign-in          | `app/lib/ghostnode_sso.rb`, `user/omniauthable.rb`, CSP/initial state/helpers                                                                                                                                                                                     | `GHOSTNODE_ONE_CLICK_SSO=true` + `ONE_CLICK_SSO_LOGIN=true`: "Sign in" goes straight to GhostNode, the password form stays at `/auth/sign_in` (owner emergency access). New SSO accounts get the GhostNode user name (`preferred_username`) instead of the numeric id; fallback to the id if empty/blocked; identities stay bound to `sub`                                                                                                                    |
| Post length      | `status_length_validator.rb`, `form/admin_settings.rb`, admin → Appearance                                                                                                                                                                                        | Admin setting "Character limit for posts" (500–10000, empty = 500), announced to apps via the instance API                                                                                                                                                                                                                                                                                                                                                    |
| Backfill         | `app/lib/ghostnode/backfill.rb`, `app/services/ghostnode/backfill_account_service.rb`, `app/workers/ghostnode/backfill_account_worker.rb`, hooks in `follow_service.rb` and `api/v1/accounts/statuses_controller.rb`, `form/admin_settings.rb`, admin → Discovery | Opt-in (`ghostnode_backfill_enabled`, `ghostnode_backfill_limit` 10–100, default 40): loads the latest public posts of a remote account from its outbox (max. 3 pages) when a local user follows it or opens its profile (first page, fewer known posts than the limit). Once per account per 24 h, max. 20 per hour per server (Redis). Only public `Create` activities; posts from the last 6 h are skipped so nothing is fanned out or notified; no boosts |
| Role badge image | `db/migrate/*ghostnode_badge_shortcode*`, `user_role.rb`, `admin/roles_controller.rb`, `admin/roles/_form.html.haml`, `rest/role_serializer.rb`, `role_marks/index.tsx`, `account_header/badges.tsx`                                                              | Admin → Roles: optional badge = shortcode of a local enabled custom emoji (`user_roles.ghostnode_badge_shortcode`, validated); empty = coloured seal. API field `badge_url` (static emoji URL) shown next to names and in profile badges                                                                                                                                                                                                                      |
| Layout (R3)      | `app/javascript/ghostnode/**`, `styles/ghostnode/_layout.scss`, `columns_area/styles.module.scss`, `compose/trigger.module.scss`                                                                                                                                  | Content uses the full width between the sidebars; feeds as 4-column masonry (2 narrow, 1 phone), dialogs between the sidebars; own GhostNode placeholder art instead of Mastodon logos/mascot/icons; footer line "GhostSozial v… – basiert auf Mastodon v…" (`Ghostnode::Version`)                                                                                                                                                                            |

Gates and website API (stage R1b, `GHOSTNODE_GATE=true`): `app/lib/ghostnode/{site_api,gate,site_events,audit,oidc_config}.rb`, `POST /siteapi`, audit job, strict GhostID sign-in; details in `docs/upstream-patches.md` (section Stage R1b). Env: `GHOSTSOZIALS_SITE_URL`, `_SITE_KID`, `_SITE_SECRET`, `_SITE_KID_PREV`, `_SITE_SECRET_PREV`; emergency access of the owner: `GHOSTNODE_EMERGENCY_USER_IDS` (local user ids with local 2FA).

Tests: `spec/ghostnode/` (incl. backfill: service, worker, triggers, admin form, view), `app/javascript/mastodon/components/role_marks/role_marks.test.tsx`; role badge: `spec/ghostnode/role_badge_spec.rb`.

## Build & run

The image is built on the GhostNode server itself (no external registry):
`ghostnode mastodon quelle ghostnode` (switch) · `ghostnode mastodon quelle original` (back to upstream).

## Update history

| Date       | Upstream | Note                                                                                                             |
| ---------- | -------- | ---------------------------------------------------------------------------------------------------------------- |
| (start)    | v5.0.0   | Fork created, GhostNode commits on top                                                                           |
| —          | v5.0.1   | Security release merged into `ghostnode`                                                                         |
| 2026-12-19 | v5.0.4   | Security releases v5.0.2–v5.0.4 merged (merge `2103d03e25`); GhostNode patch set checked line-for-line identical |

Nobody decides about themselves: `app/lib/ghostnode/own_case.rb` (reports about oneself, held posts of one's own and own appeals do not exist for that person; exempt: owner and RootAdmins). `report.adult` carries the GhostID of the reported local person.

Calls of the website (stage X4): `app/lib/ghostnode/{peer_list,peer_report}.rb`, the signed calls `peer.list`, `peer.report`, `peer.release` and `peer.drop` on `/siteapi`; they answer only the website, nothing is delivered anywhere. Details in `docs/upstream-patches.md` (section Stage X4).

Clubs and events (stage R7): `app/lib/ghostnode/{clubs,club_mark}.rb`, workers `club_sync_worker`/`club_reconcile_worker`, tables `ghost_club_accounts`/`ghost_club_events`. Every public website club with "im Fediverse" gets a service account `club_<slug>` (no login) that posts its public events; switch off with `GHOSTNODE_CLUBS=false`; details in `docs/upstream-patches.md` (section Stage R7) and ghostsozials `docs/clubs-r7.md`.
