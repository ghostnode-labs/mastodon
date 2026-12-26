# GhostNode patches against upstream Mastodon

Base: Mastodon **v5.0.4**, commit `ba8e15a133d7c6f9561ef3ae6345fe3e3f840400` (tag v5.0.4).
Mastodon is licensed **AGPL-3.0-or-later**, copyright "Eugen Rochko & other Mastodon contributors" (see `README.md`, `LICENSE`, `AUTHORS.md`).
This file is the modification notice required by AGPL-3.0 section 5 a): **every file of the fork that differs from
the base is listed here with a date and the reason.** It is checked by `bin/ghostnode-provenance`
(the manifest of unchanged upstream files is `docs/upstream-manifest.txt`; the REUSE mapping is `REUSE.toml`).

Marking in the code: changed lines in upstream files carry a `GhostNode fork` comment (or a `GHOSTNODE` block for larger parts)
where this is cheap; the list below is binding, the comments are a help. Ported code from other projects needs the header
`Copyright` / `SPDX-License-Identifier` / `Ported-from: <project> <path> @ <version>` / `Changes (YYYY-MM-DD): ...` (check: `bin/ghostnode-provenance`).
Dates are commit dates on branch `ghostnode`; the commit ids make every change traceable with `git show`.

## Modified upstream files

| File | Date | Commit(s) | What / why |
| --- | --- | --- | --- |
| `README.md` | 2026-12-19, 2026-12-20 | `3a7570e946`, R0 review | Fork overview at the top (AGPL source offer, how updates work, licence of the combined work, no affiliation with Mastodon GmbH); original README unchanged below |
| `config/mastodon.yml` | 2026-12-07 | `0f12adcd17` | Default source repository `ghostnode-labs/mastodon` and version metadata `ghostnode` (AGPL section 13 source link of the running version); R9 (2026-12-21): `source.tag` falls back to `SOURCE_COMMIT` (set by the container build), so the source link shows the running commit |
| `app/javascript/styles/application.scss` | 2026-12-07 | `ec6c03a384` | Imports the GhostNode theme and role marks (`@use 'ghostnode/...'`) |
| `app/controllers/concerns/web_app_controller_concern.rb` | 2026-12-07 | `01159b3d9d` | Sign-in redirect decision uses `GhostnodeSso.one_click?` (one-click sign-in with GhostID) |
| `app/helpers/application_helper.rb` | 2026-12-07 | `01159b3d9d` | Sign-in link goes straight to the single SSO provider when `GhostnodeSso.one_click?` |
| `app/lib/content_security_policy.rb` | 2026-12-07 | `01159b3d9d` | Loads `ghostnode_sso` early (initializer order) and uses `GhostnodeSso.one_click?` for the SSO form-action rule |
| `app/models/concerns/user/omniauthable.rb` | 2026-12-07 | `01159b3d9d` | New SSO accounts get the GhostNode user name (`preferred_username`) instead of the numeric id; identities stay bound to `sub` |
| `app/serializers/initial_state_serializer.rb` | 2026-12-07 | `01159b3d9d` | Sign-in path for the web app uses `GhostnodeSso.one_click?` |
| `app/validators/status_length_validator.rb` | 2026-12-07 | `68a51e6308` | Post length limit from an admin setting (500-10000) |
| `app/models/form/admin_settings.rb` | 2026-12-07 | `68a51e6308`, `db629f97db` | Admin settings: character limit, backfill switch and limit |
| `app/serializers/rest/instance_serializer.rb` | 2026-12-07 | `68a51e6308` | Announces the configured post length to apps |
| `app/serializers/rest/v1/instance_serializer.rb` | 2026-12-07 | `68a51e6308` | Same for the v1 instance API |
| `app/views/admin/settings/appearance/show.html.haml` | 2026-12-07 | `68a51e6308` | Admin form field for the post length |
| `app/views/admin/settings/discovery/show.html.haml` | 2026-12-07 | `db629f97db` | Admin form fields for the backfill |
| `app/services/follow_service.rb` | 2026-12-07 | `76c6da9a64` | One line: enqueue backfill of a remote account on follow |
| `app/controllers/api/v1/accounts/statuses_controller.rb` | 2026-12-07 | `76c6da9a64` | One line: enqueue backfill when a remote profile is opened |
| `app/models/user_role.rb` | 2026-12-08 | `12985163b8` | Optional badge emoji per role (`ghostnode_badge_shortcode`, validated, normalised) |
| `app/controllers/admin/roles_controller.rb` | 2026-12-08 | `12985163b8` | Permits the badge shortcode parameter |
| `app/views/admin/roles/_form.html.haml` | 2026-12-08 | `12985163b8` | Admin form field for the role badge |
| `app/serializers/rest/role_serializer.rb` | 2026-12-08 | `12985163b8` | API field `badge_url` |
| `app/javascript/mastodon/api_types/accounts.ts` | 2026-12-08 | `12985163b8` | Type for `badge_url` |
| `app/javascript/mastodon/models/account.ts` | 2026-12-08 | `12985163b8` | Model mapping for `badge_url` |
| `app/javascript/mastodon/components/account_header/badges.tsx` | 2026-12-07, 2026-12-08 | `16b2a648a1`, `12985163b8` | Profile badges in the role colour / with badge image |
| `app/javascript/mastodon/components/display_name/no-domain.tsx` | 2026-12-07 | `15d5d49bef` | Role mark next to display names |
| `config/locales/activerecord.de.yml` | 2026-12-08 | `12985163b8` | German error text for the badge shortcode |
| `config/locales/activerecord.en.yml` | 2026-12-08 | `12985163b8` | English error text for the badge shortcode |
| `config/locales/de.yml` | 2026-12-08 | `12985163b8` | German strings of the fork features (the upstream merges `4198da8222` v5.0.1 and `2103d03e25` v5.0.4 only carried upstream changes) |
| `config/locales/en.yml` | 2026-12-08 | `12985163b8` | English strings of the fork features |
| `config/locales/simple_form.de.yml` | 2026-12-07, 2026-12-08 | `68a51e6308`, `db629f97db`, `12985163b8` | German form labels/hints of the fork settings |
| `config/locales/simple_form.en.yml` | 2026-12-07, 2026-12-08 | `68a51e6308`, `db629f97db`, `12985163b8` | English form labels/hints of the fork settings |
| `db/schema.rb` | 2026-12-08 | `12985163b8` | Column `user_roles.ghostnode_badge_shortcode` (additive migration below) |
| `spec/presenters/instance_presenter_spec.rb` | 2026-12-07 | `2cd26ed0ca` | Spec follows the changed default source URL |

## Added files (GhostNode own code, AGPL-3.0-only unless stated)

| File | Date | Commit(s) | What / why |
| --- | --- | --- | --- |
| `GHOSTNODE.md` | 2026-12-07 | `036e33fa24`, `0f12adcd17` | Fork description, change table, update history |
| `app/lib/ghostnode_sso.rb` | 2026-12-07 | `01159b3d9d` | One-click sign-in switch (`GHOSTNODE_ONE_CLICK_SSO`) |
| `app/lib/ghostnode/backfill.rb` | 2026-12-07 | `b4d5b1f0c2` | Opt-in backfill of remote posts: rules and rate limits |
| `app/services/ghostnode/backfill_account_service.rb` | 2026-12-07 | `b4d5b1f0c2` | Backfill service (outbox, public `Create` only) |
| `app/workers/ghostnode/backfill_account_worker.rb` | 2026-12-07 | `b4d5b1f0c2` | Sidekiq worker for the backfill |
| `app/javascript/mastodon/components/role_marks/index.tsx` | 2026-12-07, 2026-12-08 | `15d5d49bef`, `16b2a648a1`, `12985163b8` | Role mark component |
| `app/javascript/mastodon/components/role_marks/role_marks.test.tsx` | 2026-12-07, 2026-12-08 | `15d5d49bef`, `12985163b8` | Test for the role marks |
| `app/javascript/styles/ghostnode/_role_marks.scss` | 2026-12-07, 2026-12-08 | `15d5d49bef`, `16b2a648a1`, `12985163b8` | Role mark styles |
| `app/javascript/styles/ghostnode/_theme.scss` | 2026-12-07 | `ec6c03a384`, `6ee60a07ff`, `66382a7612` | GhostNode theme (own tokens, no Mastodon branding) |
| `db/migrate/20261208120000_add_ghostnode_badge_shortcode_to_user_roles.rb` | 2026-12-08 | `12985163b8` | Additive migration (nullable string column) |
| `spec/ghostnode/backfill_account_service_spec.rb` | 2026-12-07 | `b4d5b1f0c2` | Backfill service spec |
| `spec/ghostnode/backfill_account_worker_spec.rb` | 2026-12-07 | `b4d5b1f0c2` | Backfill worker spec |
| `spec/ghostnode/backfill_settings_view_spec.rb` | 2026-12-07 | `db629f97db` | Admin form spec |
| `spec/ghostnode/backfill_spec.rb` | 2026-12-07 | `76c6da9a64` | Backfill trigger spec |
| `spec/ghostnode/ghostnode_sso_spec.rb` | 2026-12-07 | `01159b3d9d` | SSO spec |
| `spec/ghostnode/role_badge_spec.rb` | 2026-12-08 | `12985163b8` | Role badge spec |
| `spec/ghostnode/status_length_validator_ghostnode_spec.rb` | 2026-12-07 | `68a51e6308` | Post length spec |

## Stage R0 "Fork base" (2026-12-20)

Provenance and review only, no behaviour change of the running server.

| File | Date | What / why |
| --- | --- | --- |
| `REUSE.toml` | 2026-12-20 | REUSE mapping: unchanged upstream files = Mastodon licence and copyright; own files = GhostNode; bundled third-party assets with their own licences |
| `LICENSES/AGPL-3.0-or-later.txt` | 2026-12-20 | Licence text for REUSE (Mastodon and fork-changed upstream files) |
| `LICENSES/AGPL-3.0-only.txt` | 2026-12-20 | Licence text for REUSE (GhostNode own new files) |
| `LICENSES/Apache-2.0.txt` | 2026-12-20 | Licence text for REUSE (bundled Roboto fonts, Material icons, Tesseract language data) |
| `LICENSES/CC-BY-4.0.txt` | 2026-12-20 | Licence text for REUSE (Twemoji emoji graphics in `public/emoji`) |
| `LICENSES/CC-BY-SA-4.0.txt` | 2026-12-20 | Licence text for REUSE (upstream `CODE_OF_CONDUCT.md`, Contributor Covenant 3.0) |
| `LICENSES/CC-BY-SA-3.0.txt` | 2026-12-20 | Licence text for REUSE (upstream test fixture photo `spec/fabricators/assets/utah_teapot.png`) |
| `LICENSES/MIT.txt` | 2026-12-20 | Licence text for REUSE (mailer icons) |
| `LICENSES/OFL-1.1.txt` | 2026-12-20 | Licence text for REUSE (bundled fonts) |
| `docs/upstream-manifest.txt` | 2026-12-20 | Blob ids of all upstream files at v5.0.4 (generated by `bin/ghostnode-provenance --manifest`) |
| `docs/upstream-patches.md` | 2026-12-20 | This file |
| `docs/third-party.json` | 2026-12-20 | Source/licence entries in the website field format (shown on the website page "GhostSocials") |
| `docs/us-integrations.md` | 2026-12-20 | Review of US/third-party integrations and their defaults |
| `docs/branding.md` | 2026-12-20 | Mastodon trade mark policy summary and the list of Mastodon logos, mascots and texts to replace (input for stage R3) |
| `bin/ghostnode-provenance` | 2026-12-20 | Provenance check (this file's counterpart) |
| `spec/ghostnode/us_integrations_defaults_spec.rb` | 2026-12-20 | Spec: US/third-party integrations are off by default |
| `.github/workflows/ghostnode-provenance.yml` | 2026-12-20 | Lightweight CI job: provenance check + `reuse lint` (publishes nothing) |
| `GHOSTNODE.md` | 2026-12-20 | Modified in R0: pointer to the project home, provenance section (see also above) |

## Stage R2 "Hardening + 10 images" (2026-12-20)

Details and review result: `docs/hardening-r2.md`. Changed upstream files carry `GHOSTNODE` / `GhostNode fork (R2)` comments.

| File | Date | What / why |
| --- | --- | --- |
| `app/lib/private_address_check.rb` | 2026-12-20 | GHOSTNODE block: more blocked ranges (IPv4-translated `::ffff:0:0:0/96`, site-local, SRv6, benchmarking, dummy prefix) - SSRF guard, plan 5a.3 |
| `app/models/status.rb` | 2026-12-20 | `MEDIA_ATTACHMENTS_LIMIT` 4 -> 10 (images per post) |
| `app/javascript/mastodon/actions/compose.js` | 2026-12-20 | Fallback for `max_media_attachments` 4 -> 10 |
| `app/javascript/mastodon/features/compose/components/footer.tsx` | 2026-12-20 | Fallback for `max_media_attachments` 4 -> 10 |
| `app/javascript/mastodon/components/media_gallery.jsx` | 2026-12-20 | Gallery layout for 5-10 images (two columns, rows as needed) until R3 |
| `config/locales/en.yml` | 2026-12-20 | Error text "more than 10 files" |
| `config/locales/de.yml` | 2026-12-20 | Error text "more than 10 files" |
| `config/locales/fr.yml` | 2026-12-20 | Error text "more than 10 files" |
| `config/locales/ja.yml` | 2026-12-20 | Error text "more than 10 files" |
| `config/locales/en-GB.yml` | 2026-12-20 | Error text "more than 10 files" |
| `config/initializers/rack_attack.rb` | 2026-12-20 | Media upload throttle 30 -> 100 per 30 min (10 images per post) |
| `lib/mastodon/middleware/public_file_server.rb` | 2026-12-20 | `sandbox` added to the CSP of `/system` files (plan 5a.5) |
| `spec/requests/public_files_spec.rb` | 2026-12-20 | Spec follows the CSP change |
| `app/models/concerns/user/omniauthable.rb` | 2026-12-20 | `ensure_unique_username` case-insensitive (GhostID names differing only in case), suffix keeps the 30-character limit |
| `app/services/ghostnode/backfill_account_service.rb` | 2026-12-20 | (own file) Backfill fetches signed with the instance actor, not a local follower's key |
| `docs/hardening-r2.md` | 2026-12-20 | (new) R2 review result |
| `spec/ghostnode/ssrf_guard_spec.rb`, `signature_policy_spec.rb`, `media_hardening_spec.rb` | 2026-12-20 | (new) SSRF, signature/inbox and media/10-images specs |
| `spec/ghostnode/backfill_account_service_spec.rb`, `ghostnode_sso_spec.rb` | 2026-12-20 | Added specs for the two fixes above |
## Stage R1b "Gates and website API in Rails" (2026-12-20)

Switch: `GHOSTNODE_GATE=true` (root-script role). Without it the fork behaves like upstream. Own code lives in `app/lib/ghostnode/**`,
`app/controllers/ghostnode/**`, `app/workers/ghostnode/**`, `config/initializers/ghostnode_gate.rb`.

Modified upstream files (marked `GHOSTNODE` in the code):

| File | Date | What / why |
| --- | --- | --- |
| `app/controllers/application_controller.rb` | 2026-12-20 | One line: `include Ghostnode::Gate` (before_action `ghostnode_gate!`: access/write/moderate/admin gate of the website for every signed-in request) |
| `config/initializers/3_omniauth.rb` | 2026-12-20 | `require_relative` of `Ghostnode::OidcConfig` and one line that hardens the OpenID Connect options (PKCE S256, nonce, state, RS256, exact redirect, only GhostID) when `GHOSTNODE_GATE=true` |

Only GhostID: local sign-up (web + API) is closed and local password sessions are refused while the gate is on (sessions are marked
`oidc`/`local` by a Warden hook in `config/initializers/ghostnode_gate.rb`). Emergency access for the owner: `GHOSTNODE_EMERGENCY_USER_IDS`
(local user ids, root-only env) + local 2FA → password form `/auth/sign_in?lokal=1`; the website decides whenever it answers, otherwise the
account passes (never 18+) and every pass is audited (`gate.emergency`, level security). `OMNIAUTH_ONLY` is therefore not required.

Added files (own code, AGPL-3.0-only):

| File | Date | What / why |
| --- | --- | --- |
| `app/lib/ghostnode/site_api.rb` | 2026-12-20 | Signed API client and receiver (HMAC-SHA256, HKDF contexts, nonce, key rotation, fail closed) |
| `app/lib/ghostnode/gate.rb` | 2026-12-20 | Gate concern and checks (`Ghostnode::Gate.check`, `.adult?`, `.state`), 5-minute write limit |
| `app/lib/ghostnode/site_events.rb` | 2026-12-20 | Handlers for `user.changed`, `state.changed`, `club.sync`, `ping` (session revocation) and `account.alias` (R6b: alsoKnownAs of the linked account for the website ActivityPub Move) |
| `app/lib/ghostnode/audit.rb` | 2026-12-20 | Builds `audit.write` entries from moderation log entries |
| `app/lib/ghostnode/audit_hook.rb` | 2026-12-20 | Concern included into `Admin::ActionLog` (no change to the upstream file) |
| `app/lib/ghostnode/oidc_config.rb` | 2026-12-20 | Strict GhostID sign-in settings |
| `app/controllers/ghostnode/site_api_controller.rb` | 2026-12-20 | `POST /siteapi` receiver |
| `app/workers/ghostnode/audit_worker.rb` | 2026-12-20 | Sidekiq job that delivers audit entries (retried, never dropped) |
| `config/initializers/ghostnode_gate.rb` | 2026-12-20 | Routes `/siteapi` and the GhostID callback (prepended, so `config/routes.rb` stays untouched), audit hook |
| `spec/fixtures/ghostnode/sozapi_vectors.json` | 2026-12-20 | Test vectors shared with the website (test keys only) |
| `spec/support/ghostnode_site_helpers.rb` | 2026-12-20 | Fake website for specs (WebMock) |
| `spec/ghostnode/site_api_spec.rb` | 2026-12-20 | Vectors, client, receiver |
| `spec/ghostnode/gate_spec.rb` | 2026-12-20 | Gate, fail closed, 5-minute limit, panic |
| `spec/ghostnode/gate_requests_spec.rb` | 2026-12-20 | Gate in web/API requests |
| `spec/ghostnode/site_events_spec.rb` | 2026-12-20 | `/siteapi`: session revocation, state, replay |
| `spec/ghostnode/audit_spec.rb` | 2026-12-20 | Audit entries and worker |
| `spec/ghostnode/oidc_config_spec.rb` | 2026-12-20 | PKCE/state/nonce/alg against the real strategy |
| `spec/ghostnode/oidc_login_e2e_spec.rb` | 2026-12-20 | GhostID sign-in through the real Rails stack (callback path, session mark, gate); runs only when booted with the strict OIDC env |

## Stage R7 "Clubs and events" (2026-12-21)

Clubs and events stay in the GhostNode website; GhostSocials publishes the public clubs that switched on "im Fediverse" through one local service
account each (`actor_type: Service`, user name `club_<slug>`, no user, no login) that posts the club's public events. Decision A of
`ghostsozials/docs/clubs-r7.md` (no Group actors). The website sends `club.sync` (only `{club, op}`), the state is fetched through the signed
`club.list` / `club.events` answers. Switch off: `GHOSTNODE_CLUBS=false`. Env as in R1b (website API); nothing new.

Modified upstream files:

| File | Date | What / why |
| --- | --- | --- |
| `config/sidekiq.yml` | 2026-12-21 | One scheduler entry `ghostnode_club_reconcile` (every 30 minutes): safety net for missed `club.sync` messages |
| `db/schema.rb` | 2026-12-21 | Tables `ghost_club_accounts`, `ghost_club_events` (additive migration below) |
| `app/models/concerns/user/omniauthable.rb` | 2026-12-21 | (GhostNode block from 2026-12-07) GhostID names `club` / `club_*` fall back to the subject id: reserved for the club service accounts (no squatting or imitation) |
## Stage R5a "Moderation" (2026-12-20)

Rights come from the website (`GHOSTNODE_GATE=true`). Own code in `app/lib/ghostnode/**`, `app/models/ghostnode/**`, `app/controllers/ghostnode/**`,
`app/workers/ghostnode/**`, `app/views/ghostnode/**`; the wiring (model guards, route, DomainBlock hook) is in `config/initializers/ghostnode_gate.rb`, so
only the few upstream lines below changed.

Modified upstream files (marked `GHOSTNODE` in the code):

| File | Date | What / why |
| --- | --- | --- |
| `config/routes.rb` | 2026-12-20 | `/sidekiq` and `/pghero` are mounted only when `Ghostnode::Gate.devops_allowed?` (local role AND the website says admin right now; fail closed, emergency accounts with 2FA excepted, every use audited) and, as an extra route constraint, `Ghostnode::Gate.devops_session?` (GhostID session only - these mounts are outside every controller, so the gate's sign-in rule is repeated here) |
| `config/navigation.rb` | 2026-12-20 | One item "Server-Stufen" in the moderation menu, rendered only for viewers behind the gate (`ghostnode_adult_viewer?`) with `manage_federation` |
| `app/models/report.rb` | 2026-12-20 | One enum entry `gn_cat_x: 9_000` (hook only; `Ghostnode::ReportCategory` lets only gate-passing local reporters use it, wording comes in R5b) |
| `app/services/activitypub/process_account_service.rb` | 2026-12-20 | One line: `Ghostnode::DomainRule.rule_for` so a server of the separate list is suspended like a domain block (no row in `domain_blocks`) |
| `db/schema.rb` | 2026-12-20 | Generated: tables `ghostnode_site_suspensions`, `ghostnode_adult_domains` |

Added files (own code, AGPL-3.0-only):

| File | Date | What / why |
| --- | --- | --- |
| `db/migrate/20261221120000_create_ghost_club_tables.rb` | 2026-12-21 | Additive: which website club = which service account, which event = which post |
| `app/models/ghostnode/club_account.rb` | 2026-12-21 | Model of `ghost_club_accounts` |
| `app/models/ghostnode/club_event.rb` | 2026-12-21 | Model of `ghost_club_events` |
| `app/lib/ghostnode/clubs.rb` | 2026-12-21 | Fetch (club.list/club.events), strict field checks, account create/update/suspend, event posts (create/edit/delete), reconcile with brake |
| `app/lib/ghostnode/club_mark.rb` | 2026-12-21 | Prepended to `Account`: a club service account (local, no user, row in `ghost_club_accounts`) counts as confirmed/approved, so profile, actor and API are not 404 (upstream treats every userless local account as unconfirmed) |
| `app/workers/ghostnode/club_sync_worker.rb` | 2026-12-21 | Sidekiq job started by `club.sync` |
| `app/workers/ghostnode/club_reconcile_worker.rb` | 2026-12-21 | Scheduler job: compare all published clubs with the website |
| `config/initializers/ghostnode_clubs.rb` | 2026-12-21 | Prepends `Ghostnode::ClubMark` to `Account` (account.rb stays untouched) |
| `app/lib/ghostnode/site_events.rb` | 2026-12-21 | (own file from R1b) `club.sync` now starts the sync job |
| `spec/ghostnode/clubs_spec.rb` | 2026-12-21 | Account, posts, edits, removal, reconcile, SSRF, text neutralisation, actor/WebFinger/API/admin visibility, follow |
| `spec/ghostnode/site_events_spec.rb` | 2026-12-21 | (R1b spec) `club.sync` starts the job, kill switch |
| `spec/fixtures/ghostnode/sozapi_vectors.json` | 2026-12-21 | (R1b file) new vectors for `club.list`, `club.events`, `club.sync` (same file as on the website) |
| `db/migrate/20261220120000_create_ghostnode_moderation_tables.rb` | 2026-12-20 | Additive tables (suspensions made for the website, separate server list) |
| `db/migrate/20261220120000_create_ghostnode_moderation_tables.rb` | 2026-12-20 | Additive tables (suspensions made for the website with mode `ban`/`delete` and their `suspended_at`, separate server list) |
| `app/lib/ghostnode/roles.rb` | 2026-12-20 | Mapping website rights to five managed UserRoles, sync at sign-in / `user.changed` / once a minute per moderator |
| `app/lib/ghostnode/role_guard.rb` | 2026-12-20 | No manual roles for GhostID accounts, managed roles not editable, hint instead of the role forms |
| `app/lib/ghostnode/account_jobs.rb` | 2026-12-20 | Cancels scheduled posts and imports (rows and Sidekiq jobs) of a banned or deleted account |
| `app/lib/ghostnode/domain_rule.rb` | 2026-12-20 | `DomainBlock.suspend?/blocked?/reject_media?` also true for servers of the separate list |
| `app/lib/ghostnode/adult_domains.rb` | 2026-12-20 | Add / remove a server of the separate list (audited, neutral) |
| `app/lib/ghostnode/report_category.rb` | 2026-12-20 | Hook of the report category `gn_cat_x` |
| `app/models/ghostnode/adult_domain.rb` | 2026-12-20 | Model of the separate server list (cached match incl. subdomains) |
| `app/models/ghostnode/site_suspension.rb` | 2026-12-20 | Marks suspensions made because of the website's ban or deletion (only a `ban` with the same `suspended_at` is lifted again) |
| `app/lib/ghostnode/purge_guard.rb` | 2026-12-20 | Prepended to `Scheduler::SuspendedUserCleanupScheduler`: Mastodon's 30-day purge skips accounts suspended for a website ban (the loop is adapted from upstream v5.0.4, header with origin) |
| `app/workers/ghostnode/account_state_worker.rb` | 2026-12-20 | After `user.changed`: role sync, ban (suspend, never purged), unban, deletion (suspend; Mastodon's clean-up deletes after 30 days and federates Delete then); emergency accounts are never suspended from here |
| `app/workers/ghostnode/adult_domain_worker.rb` | 2026-12-20 | Suspends / un-suspends the accounts of a listed server |
| `app/controllers/ghostnode/server_stages_controller.rb` | 2026-12-20 | `/admin/server_stages`: list only behind the gate (404 otherwise), adding by host for every federation moderator |
| `app/views/ghostnode/server_stages/index.html.haml` | 2026-12-20 | The list page (never rendered without the gate) |
| `config/locales/ghostnode.de.yml` | 2026-12-20 | German texts of R5a |
| `config/locales/ghostnode.en.yml` | 2026-12-20 | English texts of R5a |
| `spec/ghostnode/roles_spec.rb` | 2026-12-20 | Role mapping, sync, guards |
| `spec/ghostnode/moderation_requests_spec.rb` | 2026-12-20 | Rights per admin area (API and web), `unknown` keeps sessions, `/sidekiq` and `/pghero` gate |
| `spec/ghostnode/server_stages_spec.rb` | 2026-12-20 | Separate server list: invisible without the gate (HTML), effect like a suspension |
| `spec/ghostnode/account_state_worker_spec.rb` | 2026-12-20 | Ban / unban / deletion, job cancelling |
| `spec/ghostnode/report_category_spec.rb` | 2026-12-20 | Report category hook |

Changed own files of R1b (same stage family): `app/lib/ghostnode/gate.rb` (precise areas via `perm.check`, `devops_allowed?`, explicit session-ending reasons,
`user_state(cache:)`), `app/lib/ghostnode/site_events.rb` (queues `AccountStateWorker`), `config/initializers/ghostnode_gate.rb` (guards, routes, sign-in sync),
`spec/support/ghostnode_site_helpers.rb`, `spec/ghostnode/gate_requests_spec.rb`.
## Stage R3 "Layout full width" (2026-12-20)

Full width between the sidebars, 4-column masonry, own GhostNode placeholder art instead of Mastodon logos/mascot/icons, footer version line.

| File | Date | What / why |
| --- | --- | --- |
| `app/javascript/mastodon/main.tsx` | 2026-12-20 | R3: Starts the full-width masonry layout (`startGhostnodeLayout`) |
| `app/javascript/styles/application.scss` | 2026-12-20 | R3: Imports `ghostnode/layout` |
| `app/javascript/mastodon/features/ui/components/columns_area/styles.module.scss` | 2026-12-20 | R3: Content uses the full width between the sidebars (grid `sidebar | 1fr | optional right sidebar`, no 600px column) |
| `app/javascript/mastodon/features/compose/trigger.module.scss` | 2026-12-20 | R3: Composer dialog and its backdrop sit between the sidebars (`--gn-sidebar-w`) |
| `app/javascript/mastodon/features/navigation_panel/header.tsx` | 2026-12-20 | R3: Own GhostSozial symbol instead of "powered by Mastodon" |
| `app/javascript/mastodon/features/navigation_panel/footer_links.tsx` | 2026-12-20 | R3: Footer version line "GhostSozial v... - basiert auf Mastodon v..."; joinmastodon.org links (apps, help, feedback) removed |
| `app/javascript/mastodon/features/ui/components/link_footer.tsx` | 2026-12-20 | R3: Same version line and no joinmastodon.org links in the classic footer |
| `app/javascript/mastodon/components/logo.tsx` | 2026-12-20 | R3: Accessible name of the logos "GhostSozial" |
| `app/javascript/mastodon/initial_state.ts` | 2026-12-20 | R3: `ghostnodeVersion` from the initial state meta |
| `app/serializers/initial_state_serializer.rb` | 2026-12-20 | R3: Meta field `ghostnode_version` |
| `app/javascript/mastodon/locales/de.json` | 2026-12-20 | R3: Key `ghostnode.footer.version` |
| `app/javascript/mastodon/locales/en.json` | 2026-12-20 | R3: Key `ghostnode.footer.version` |
| `app/javascript/mastodon/locales/fr.json` | 2026-12-20 | R3: Key `ghostnode.footer.version` |
| `app/javascript/mastodon/locales/ja.json` | 2026-12-20 | R3: Key `ghostnode.footer.version` |
| `config/settings.yml` | 2026-12-20 | R3: Default `site_title` GhostSozial; annual report ("Wrapstodon") off by default |
| `config/initializers/webauthn.rb` | 2026-12-20 | R3: Relying-party display name "GhostSozial" |
| `public/500.html` | 2026-12-20 | R3: Title and picture text "GhostSozial" |
| `app/javascript/icons/android-chrome-144x144.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/android-chrome-192x192.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/android-chrome-256x256.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/android-chrome-36x36.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/android-chrome-384x384.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/android-chrome-48x48.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/android-chrome-512x512.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/android-chrome-72x72.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/android-chrome-96x96.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/apple-touch-icon-1024x1024.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/apple-touch-icon-114x114.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/apple-touch-icon-120x120.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/apple-touch-icon-144x144.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/apple-touch-icon-152x152.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/apple-touch-icon-167x167.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/apple-touch-icon-180x180.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/apple-touch-icon-57x57.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/apple-touch-icon-60x60.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/apple-touch-icon-72x72.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/apple-touch-icon-76x76.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/favicon-16x16.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/favicon-32x32.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/icons/favicon-48x48.png` | 2026-12-20 | R3: icon replaced by the GhostNode symbol (own art, generated) |
| `app/javascript/images/logo.svg` | 2026-12-22 | R3: Replaced by the logo; 2026-12-22: wolf head (embedded PNG) |
| `app/javascript/images/logo-symbol-icon.svg` | 2026-12-22 | R3: Replaced by the logo; 2026-12-22: wolf head (embedded PNG) |
| `app/javascript/images/logo-symbol-wordmark.svg` | 2026-12-22 | R3: Replaced by symbol + name; 2026-12-22: wolf head + "GhostSocials" |
| `app/javascript/images/app-icon.svg` | 2026-12-22 | R3: Replaced by the logo; 2026-12-22: wolf head on dark, maskable safe zone |
| `app/javascript/images/elephant_ui.svg` | 2026-12-20 | R3: Mascot replaced (same size); 2026-12-22: wolf head |
| `app/javascript/images/elephant_ui_conversation.svg` | 2026-12-20 | R3: same |
| `app/javascript/images/elephant_ui_disappointed.svg` | 2026-12-20 | R3: same |
| `app/javascript/images/elephant_ui_greeting.svg` | 2026-12-20 | R3: same |
| `app/javascript/images/elephant_ui_plane.svg` | 2026-12-20 | R3: same |
| `app/javascript/images/elephant_ui_working.svg` | 2026-12-20 | R3: same |
| `app/javascript/images/preview.png` | 2026-12-20 | R3: Open Graph preview image replaced (own) |
| `public/badge.png` | 2026-12-20 | R3: Notification badge replaced |
| `public/loading.png` | 2026-12-20 | R3: Replaced |
| `public/loading.gif` | 2026-12-20 | R3: Replaced (static) |
| `public/oops.png` | 2026-12-20 | R3: Error picture replaced |
| `public/oops.gif` | 2026-12-20 | R3: Error picture replaced (static) |
| `public/web-push-icon_expand.png` | 2026-12-20 | R3: Push action icon replaced |
| `public/web-push-icon_favourite.png` | 2026-12-20 | R3: Push action icon replaced |
| `public/web-push-icon_reblog.png` | 2026-12-20 | R3: Push action icon replaced |
| `public/avatars/original/missing.png` | 2026-12-20 | R3: Default avatar replaced by the ghost symbol |
| `public/sounds/boop.mp3` | 2026-12-20 | R3: Notification sound replaced by an own synthesized two-tone beep (ffmpeg `sine`) |
| `public/sounds/boop.ogg` | 2026-12-20 | R3: same |
| `app/lib/ghostnode/version.rb` | 2026-12-20 | R3: Product version of GhostSozial (independent of the Mastodon base version) |
| `app/javascript/ghostnode/layout/masonry.ts` | 2026-12-20 | R3: Masonry for feeds (fixed row unit + measured span), media tab excluded |
| `app/javascript/ghostnode/layout/masonry.test.ts` | 2026-12-20 | R3: Test for the masonry |
| `app/javascript/ghostnode/layout/index.ts` | 2026-12-20 | R3: Entry point of the layout code |
| `app/javascript/ghostnode/components/version_line.tsx` | 2026-12-20 | R3: Footer version line component |
| `app/javascript/ghostnode/components/version_line.test.tsx` | 2026-12-20 | R3: Test for the version line |
| `app/javascript/ghostnode/brand/build_assets.mjs` | 2026-12-20 | R3: Generator of the logo art (SVG/PNG); 2026-12-22: from the wolf head source (`wolf.mjs`) |
| `app/javascript/styles/ghostnode/_layout.scss` | 2026-12-20 | R3: Full-width layout: 4-column grid (2 narrow, 1 phone), cards s/m/l/xl, media tiles, dialogs between the sidebars |
| `spec/ghostnode/version_spec.rb` | 2026-12-20 | R3: Spec for the product version and the initial state field |
| `spec/requests/api/v1/instance_spec.rb` | 2026-12-20 | R3: Spec follows the new default `site_title` GhostSozial |
| `GHOSTNODE.md` | 2026-12-20 | R3: change table row "Layout (R3)" |
| `app/helpers/branding_helper.rb` | 2026-12-20 | R3: Logo alt/title "GhostSozial" instead of "Mastodon" |
| `app/javascript/mastodon/features/about/index.jsx` | 2026-12-20 | R3: "powered by Mastodon" removed; truthful notice (based on the source code, no affiliation) and Twemoji attribution (CC BY 4.0) |
| `app/javascript/mastodon/features/closed_registrations_modal/index.jsx` | 2026-12-20 | R3: Link to the GhostNode help page instead of joinmastodon.org/servers |
| `app/javascript/mastodon/features/compose/components/attachments.tsx` | 2026-12-20 | R3: Note when more than 4 images are attached (other servers show at most 4) |
| `app/javascript/mastodon/features/direct_timeline/index.tsx` | 2026-12-20 | R3: "Learn more" link to the GhostNode help page instead of docs.joinmastodon.org |
| `app/javascript/mastodon/features/ui/components/columns_area/index.tsx` | 2026-12-20 | R3: Optional right sidebar (trends, latest notifications) with show/hide setting |
| `app/javascript/mastodon/features/ui/index.jsx` | 2026-12-20 | R3: Hidden donation shortcut (joinmastodon.org/sponsors) removed |
| `app/javascript/styles/entrypoints/mailer.scss` | 2026-12-20 | R3: Mail colours (purple accent, dark header, soft tint) replaced by the GhostNode palette |
| `app/serializers/manifest_serializer.rb` | 2026-12-20 | R3: PWA manifest without related Mastodon store apps (`prefer_related_applications` false) |
| `app/views/application/mailer/_checklist.html.haml` | 2026-12-20 | R3: Apps step shows a neutral apps link instead of the store buttons |
| `app/views/layouts/admin.html.haml` | 2026-12-20 | R3: Admin/settings sidebar shows symbol + name (wordmark) instead of the bare icon |
| `app/views/layouts/mailer.html.haml` | 2026-12-20 | R3: Mail title and logo alt text "GhostSozial", button hover colour |
| `app/views/settings/verifications/show.html.haml` | 2026-12-20 | R3: Verification link text is the site title instead of "Mastodon" |
| `app/views/shared/_web_app.html.haml` | 2026-12-20 | R3: noscript logo alt "GhostSozial" and apps link to the GhostNode apps page |
| `app/views/user_mailer/welcome.text.erb` | 2026-12-20 | R3: Apps step names the neutral apps link instead of the store links |
| `config/locales/fr.yml` | 2026-12-20 | R3: same as de.yml |
| `config/locales/ja.yml` | 2026-12-20 | R3: same as de.yml |
| `app/javascript/images/mailer-new/common/header-bg-end.png` | 2026-12-20 | R3: Mail header wave in the GhostNode palette (own art, `build_mailer_assets.mjs`) |
| `app/javascript/images/mailer-new/common/header-bg-start.png` | 2026-12-20 | R3: Mail header background in the GhostNode palette (own art) |
| `app/javascript/images/mailer-new/common/logo-footer.png` | 2026-12-20 | R3: Mail footer logo (own symbol) |
| `app/javascript/images/mailer-new/common/logo-header.png` | 2026-12-20 | R3: Mail header logo (own symbol + name) |
| `app/javascript/images/mailer-new/welcome/feature_audience.png` | 2026-12-20 | R3: Welcome mail illustration (own art instead of app screenshot with the Mastodon logo) |
| `app/javascript/images/mailer-new/welcome/feature_control.png` | 2026-12-20 | R3: same |
| `app/javascript/images/mailer-new/welcome/feature_creativity.png` | 2026-12-20 | R3: same |
| `app/javascript/images/mailer-new/welcome/feature_moderation.png` | 2026-12-20 | R3: same |
| `app/javascript/images/mailer-new/welcome/purple-extra-soft-spacer.png` | 2026-12-20 | R3: Soft tint in the GhostNode palette (file name kept) |
| `app/javascript/images/mailer-new/welcome/purple-extra-soft-wave.png` | 2026-12-20 | R3: same |
| `app/javascript/images/mailer/logo.png` | 2026-12-20 | R3: Legacy mail logo (own symbol) |
| `app/javascript/images/mailer/wordmark.png` | 2026-12-20 | R3: Legacy mail wordmark (own) |
| `lib/assets/wordmark.dark.png` | 2026-12-20 | R3: Wordmark "GhostSozial" (own art) for the branding rake task |
| `lib/assets/wordmark.light.png` | 2026-12-20 | R3: same |
| `app/javascript/images/mailer-new/store-icons/btn-app-store.png` | 2026-12-20 | R3: Deleted (store button of the Mastodon apps) |
| `app/javascript/images/mailer-new/store-icons/btn-google-play.png` | 2026-12-20 | R3: Deleted (store button of the Mastodon apps) |
| `app/javascript/ghostnode/brand/build_mailer_assets.mjs` | 2026-12-20 | R3: Generator of the mail and wordmark art; 2026-12-22: wolf head, "GhostSocials" |
| `app/javascript/ghostnode/components/about_notice.tsx` | 2026-12-20 | R3: About page texts (based-on notice, source link, Twemoji attribution) |
| `app/javascript/ghostnode/components/aside.tsx` | 2026-12-20 | R3: Optional right sidebar (trends, latest notifications) and its show/hide setting |
| `app/javascript/ghostnode/components/aside.test.ts` | 2026-12-20 | R3: Test for the sidebar default and the user setting |
| `app/javascript/ghostnode/components/many_images_note.tsx` | 2026-12-20 | R3: Note for more than 4 images in the composer |
| `app/javascript/ghostnode/components/many_images_note.test.tsx` | 2026-12-20 | R3: Test for the note |
| `app/javascript/ghostnode/links.ts` | 2026-12-20 | R3: Central links replacing the joinmastodon.org links (front end) |
| `app/lib/ghostnode/links.rb` | 2026-12-20 | R3: Same links for Ruby (helpers, mails), overridable by environment |
| `app/javascript/styles/ghostnode/_adminpages.scss` | 2026-12-20 | R3: Settings/admin pages full width, forms as cards in columns |
| `app/javascript/styles/ghostnode/_aside.scss` | 2026-12-20 | R3: Styles of the right sidebar and the composer note |
| `spec/ghostnode/branding_spec.rb` | 2026-12-20 | R3: Spec for links, manifest and welcome mail without joinmastodon.org / store links |
| `spec/helpers/application_helper_spec.rb` | 2026-12-20 | R3: Spec follows the new sign-up URL for closed registrations |
| `app/javascript/mastodon/components/account_header/index.tsx` | 2026-12-20 | R3: Avatar link gets an accessible name (axe `link-name`) |
| `app/javascript/mastodon/features/navigation_panel/footer_links.tsx` | 2026-12-20 | R3: `data-ghostnode-footer` marker for larger link hit targets |
| `app/javascript/mastodon/components/scrollable_list/index.jsx` | 2026-12-20 | R3: "load more" and "new items" controls inside the feed sit in an `<article>` (axe `aria-required-children`) |

### R3 test fixes (2026-12-20)

Upstream specs that check Mastodon texts or the annual report were adapted to the intended behaviour (product name "GhostSozial", "Wrapstodon" off by default). No assertion was loosened: the same checks run against the new values.

| File | Date | What / why |
| --- | --- | --- |
| `spec/system/about_spec.rb` | 2026-12-20 | R3: the `noscript` text of the web app names "GhostSozial" instead of "Mastodon" |
| `spec/system/follower_accounts_spec.rb` | 2026-12-20 | R3: the `noscript` text of the web app names "GhostSozial" instead of "Mastodon" |
| `spec/system/following_accounts_spec.rb` | 2026-12-20 | R3: the `noscript` text of the web app names "GhostSozial" instead of "Mastodon" |
| `spec/system/home_spec.rb` | 2026-12-20 | R3: the `noscript` text of the web app names "GhostSozial" instead of "Mastodon" |
| `spec/system/privacy_spec.rb` | 2026-12-20 | R3: the `noscript` text of the web app names "GhostSozial" instead of "Mastodon" |
| `spec/system/statuses_spec.rb` | 2026-12-20 | R3: the `noscript` text of the web app names "GhostSozial" instead of "Mastodon" |
| `spec/system/tags_spec.rb` | 2026-12-20 | R3: the `noscript` text of the web app names "GhostSozial" instead of "Mastodon" |
| `spec/system/terms_of_service_spec.rb` | 2026-12-20 | R3: the `noscript` text of the web app names "GhostSozial" instead of "Mastodon" |
| `spec/requests/remote_accounts_spec.rb` | 2026-12-20 | R3: same `noscript` text |
| `spec/requests/api/v2/instance_spec.rb` | 2026-12-20 | R3: expected title "GhostSozial"; context "wrapstodon enabled" sets `Setting.wrapstodon = true` (fork default is off) |
| `spec/requests/manifest_spec.rb` | 2026-12-20 | R3: expected manifest name "GhostSozial" |
| `spec/requests/well_known/node_info_spec.rb` | 2026-12-20 | R3: expected node name "GhostSozial" |
| `spec/requests/api/v1/annual_reports_spec.rb` | 2026-12-20 | R3: contexts "feature enabled" set `Setting.wrapstodon = true` (fork default is off) |
| `app/javascript/mastodon/features/ui/components/columns_area/index.tsx` | 2026-12-20 | R3: hidden right sidebar leaves a slim own grid track (`data-gn-aside="rail"`) with the "Show sidebar" button instead of a floating button over the content |
| `app/javascript/mastodon/features/ui/components/columns_area/styles.module.scss` | 2026-12-20 | R3: grid track of the rail |
| `app/javascript/ghostnode/components/aside.tsx` | 2026-12-20 | R3: show button inside the rail |
| `app/javascript/styles/ghostnode/_aside.scss` | 2026-12-20 | R3: rail and button styles (44 px hit area, visible focus) |
## Stage R4 "Photo features" (2026-12-20)

Profile grid (media tab, from R3), albums (own tables `ghost_albums`, `ghost_album_items`, web UI, ActivityPub collections), Discover grid,
images per post from configuration (`GHOSTNODE_MAX_MEDIA_ATTACHMENTS`, at most 10), alt text reminder. Idea source: Pixelfed v0.15.2 (AGPL-3.0-only,
read only, no code copied; see `docs/third-party.json`). Metadata (EXIF/GPS) stripping is upstream behaviour (`Paperclip::VipsLazyThumbnail`), proved by
`spec/ghostnode/media_hardening_spec.rb` (model) and `spec/ghostnode/photo_upload_spec.rb` (upload path `/api/v2/media`) for JPEG and by
`spec/ghostnode/photo_metadata_spec.rb` for PNG, WebP and GIF. Review fix: upstream stores a **still GIF byte for byte** (comment, XMP and other
application extensions survived); `Ghostnode::GifMetadata` now rewrites still GIFs of local uploads (fail closed: unparsable GIFs are refused).

| File | Date | What / why |
| --- | --- | --- |
| `app/models/status.rb` | 2026-12-20 | R4: `MEDIA_ATTACHMENTS_LIMIT` comes from `Ghostnode::Photos.max_media_attachments` (env, 1..10, default 10) |
| `config/routes.rb` | 2026-12-20 | R4: ActivityPub routes `.../albums` (index, show) in the account resources; web route `/@:username/albums` |
| `config/routes/api.rb` | 2026-12-20 | R4: REST routes `ghost_albums`, `accounts/:id/ghost_albums`, `ghost_photos` |
| `config/routes/web_app.rb` | 2026-12-20 | R4: `/photos` and `/albums/*` are served by the React app |
| `app/helpers/context_helper.rb` | 2026-12-20 | R4: JSON-LD context term `ghostAlbums` |
| `app/serializers/activitypub/actor_serializer.rb` | 2026-12-20 | R4: Actor announces `ghostAlbums` (only when the profile has a public album) |
| `app/javascript/mastodon/components/account_header/tabs.tsx` | 2026-12-20 | R4: "Albums" tab on local profiles |
| `app/javascript/mastodon/features/navigation_panel/index.tsx` | 2026-12-20 | R4: Navigation entry "Discover images" |
| `app/javascript/mastodon/features/ui/util/async-components.ts` | 2026-12-20 | R4: Lazy loaders of the photo pages |
| `app/javascript/mastodon/features/ui/index.jsx` | 2026-12-20 | R4: Routes `/photos`, `/@:acct/albums`, `/albums/new`, `/albums/:id`, `/albums/:id/edit` |
| `app/javascript/mastodon/features/compose/components/attachments.tsx` | 2026-12-20 | R4: Alt text reminder under the attachments |
| `app/javascript/mastodon/locales/de.json` | 2026-12-20 | R4: Keys `ghostnode.photos.*`, `ghostnode.compose.alt_text_reminder` |
| `app/javascript/mastodon/locales/en.json` | 2026-12-20 | R4: same |
| `app/javascript/mastodon/locales/fr.json` | 2026-12-20 | R4: same |
| `app/javascript/mastodon/locales/ja.json` | 2026-12-20 | R4: same |
| `app/javascript/styles/application.scss` | 2026-12-20 | R4: Imports `ghostnode/photos` |
| `db/schema.rb` | 2026-12-20 | R4: Tables `ghost_albums`, `ghost_album_items` (additive), schema version |
| `lib/paperclip/gif_transcoder.rb` | 2026-12-20 | R4 review: still GIFs of local uploads go through `Ghostnode::GifMetadata` (comment/application/plain-text extensions and data after the trailer removed) instead of being stored unchanged |
| `db/migrate/20261221130000_create_ghost_album_tables.rb` | 2026-12-20 | R4: Additive migration of the album tables |
| `app/lib/ghostnode/photos.rb` | 2026-12-20 | R4: Image limit from configuration, rules for public grids and federation |
| `app/lib/ghostnode/photo_feed.rb` | 2026-12-20 | R4: Query of the Discover grid |
| `app/lib/ghostnode/album_uris.rb` | 2026-12-20 | R4: Addresses of albums (ActivityPub, web) |
| `app/models/ghost_album.rb` | 2026-12-20 | R4: Album (visibility, order, who may see which post) |
| `app/models/ghost_album_item.rb` | 2026-12-20 | R4: Post in an album |
| `app/controllers/api/v1/ghost_albums_controller.rb` | 2026-12-20 | R4: Albums REST API (read, create, change, sort, delete) |
| `app/controllers/api/v1/ghost_photos_controller.rb` | 2026-12-20 | R4: Discover grid API |
| `app/controllers/activitypub/ghost_albums_controller.rb` | 2026-12-20 | R4: Albums as ActivityPub collections |
| `app/serializers/rest/ghost_album_serializer.rb` | 2026-12-20 | R4: Album for the web UI |
| `app/serializers/activitypub/ghost_album_serializer.rb` | 2026-12-20 | R4: Album as `OrderedCollection` / `OrderedCollectionPage` |
| `app/serializers/activitypub/ghost_album_list_serializer.rb` | 2026-12-20 | R4: List of the public albums as `Collection` |
| `app/javascript/ghostnode/photos/api.ts` | 2026-12-20 | R4: Calls of the photo pages |
| `app/javascript/ghostnode/photos/order.ts` | 2026-12-20 | R4: Order helpers of the album editor |
| `app/javascript/ghostnode/photos/order.test.ts` | 2026-12-20 | R4: Test of the order helpers |
| `app/javascript/ghostnode/photos/use_async.ts` | 2026-12-20 | R4: Loader hook |
| `app/javascript/ghostnode/photos/photo_tile.tsx` | 2026-12-20 | R4: Square photo tile and grid |
| `app/javascript/ghostnode/photos/discover_photos.tsx` | 2026-12-20 | R4: Discover page |
| `app/javascript/ghostnode/photos/account_albums.tsx` | 2026-12-20 | R4: Albums tab of a profile |
| `app/javascript/ghostnode/photos/album_view.tsx` | 2026-12-20 | R4: Album page |
| `app/javascript/ghostnode/photos/album_editor.tsx` | 2026-12-20 | R4: Create / change / sort albums |
| `app/javascript/ghostnode/photos/visibility.tsx` | 2026-12-20 | R4: Visibility labels |
| `app/javascript/ghostnode/components/alt_text_reminder.tsx` | 2026-12-20 | R4: Alt text reminder (never blocks posting) |
| `app/javascript/ghostnode/components/alt_text_reminder.test.tsx` | 2026-12-20 | R4: Test of the reminder |
| `app/javascript/styles/ghostnode/_photos.scss` | 2026-12-20 | R4: Styles of the photo pages |
| `spec/ghostnode/photos_spec.rb` | 2026-12-20 | R4: Spec image limit and federation rule |
| `spec/ghostnode/photo_albums_spec.rb` | 2026-12-20 | R4: Spec albums (model, REST, ActivityPub, actor) |
| `spec/ghostnode/photo_discover_spec.rb` | 2026-12-20 | R4: Spec Discover grid |
| `spec/ghostnode/photo_upload_spec.rb` | 2026-12-20 | R4: Spec EXIF/GPS stripping and 10 images on the upload path |
| `app/lib/ghostnode/gif_metadata.rb` | 2026-12-20 | R4 review: metadata removal for still GIF uploads (own code after the GIF89a specification) |
| `spec/ghostnode/photo_metadata_spec.rb` | 2026-12-20 | R4 review: Spec metadata removal for PNG, WebP, still and animated GIF; HEIC/AVIF stay refused |
| `spec/ghostnode/photo_limit_spec.rb` | 2026-12-20 | R4 review: Spec image limit for remote posts and edits with 20 images and for local edits |

## Stage R6a "GhostPictures fusion" (2026-12-20)

Import of GhostPictures (Pixelfed v0.15.2, `b19607f1315b`) as archive posts, albums, follows and direct messages; alsoKnownAs for the Move of the Pixelfed actors.
Pixelfed was read for orientation only (database migrations, media path, Move pipeline), no code taken (`docs/third-party.json`, kind `nurgelesen`).
Upstream Mastodon files are not changed except the generated schema.

Modified upstream files:

| File | Date | What / why |
| --- | --- | --- |
| `db/schema.rb` | 2026-12-20 | R6a: Tables `ghost_import_map`, `ghost_import_runs` (additive), schema version |
## Stage R5b "18+ mounting points" (2026-12-21)

Per-post mark `statuses.adult_mark` (neutral name), the one reading check point (`Ghostnode::AdultView`, default scope on `Status` via
`Status.prepend(Ghostnode::AdultMark)` in `config/initializers/ghostnode_adult.rb`), the one outgoing check point
(`Ghostnode::AdultFederation`, called first in `ActivityPub::DeliveryWorker#perform`), notifications, trends, streaming guards, report
category display, neutral compose switch / question. `status.rb` itself is untouched (the private upstream callbacks are overridden by the prepended module).

Modified upstream files (marked `GHOSTNODE (R5b)` in the code):

| File | Date | What / why |
| --- | --- | --- |
| `db/schema.rb` | 2026-12-21 | Generated: `statuses.adult_mark` (boolean, default false, not null) and the partial index `index_statuses_on_adult_mark_marked` |
| `app/workers/activitypub/delivery_worker.rb` | 2026-12-21 | One line: `return if Ghostnode::AdultFederation.blocked?(json, @options)` - the only outgoing check point |
| `app/services/post_status_service.rb` | 2026-12-21 | Option `adult_mark` (403 without the gate), no trends / e-mail digest for marked posts |
| `app/services/update_status_service.rb` | 2026-12-21 | Option `adult_mark` (changing it needs the gate) |
| `app/controllers/api/v1/statuses_controller.rb` | 2026-12-21 | Permit and pass `adult_mark` (create, update) |
| `app/policies/status_policy.rb` | 2026-12-21 | `show?` false for a marked post when the viewer is closed (defence in depth) |
| `app/models/notification.rb` | 2026-12-21 | `without_suspended` also merges `Ghostnode::AdultNotifications.visible` (listings and lookups of notifications) |
| `app/services/notify_service.rb` | 2026-12-21 | No notification about a marked post unless the recipient passes the gate right now; the streaming payload is rendered as the recipient sees it (`AdultView.as_viewer`, Opus review) |
| `app/workers/push_update_worker.rb` | 2026-12-21 | No streaming events (updates, public / hashtag streams, deletes) for marked posts |
| `app/services/fan_out_on_write_service.rb` | 2026-12-21 | No streaming events (updates, public / hashtag streams, deletes) for marked posts |
| `app/services/remove_status_service.rb` | 2026-12-21 | No streaming events (updates, public / hashtag streams, deletes) for marked posts |
| `app/services/batched_remove_status_service.rb` | 2026-12-21 | No streaming events (updates, public / hashtag streams, deletes) for marked posts |
| `app/services/process_hashtags_service.rb` | 2026-12-21 | Featured tags do not count marked posts |
| `app/services/remove_status_service.rb` | 2026-12-21 | Featured tags do not count marked posts |
| `app/workers/email_distribution_worker.rb` | 2026-12-21 | E-mail digest query leaves out marked posts |
| `app/models/concerns/status/search_concern.rb` | 2026-12-21 | `Status.indexable` leaves out marked posts |
| `app/chewy/public_statuses_index.rb` | 2026-12-21 | `delete_if` marked: a post that gets marked leaves the public index |
| `app/serializers/rest/status_serializer.rb` | 2026-12-21 | Attribute `adult_mark`, only present when true |
| `app/serializers/rest/credential_account_serializer.rb` | 2026-12-21 | Key `ghostnode_adult` (source / meta), only present for people behind the gate |
| `app/serializers/initial_state_serializer.rb` | 2026-12-21 | Key `ghostnode_adult` in the meta with the wording of switch / question / report reason (`Ghostnode::AdultTexts`), only present for people behind the gate |
| `app/javascript/mastodon/actions/compose.js` | 2026-12-21 | Compose switch and question (only with the meta key; wording from the server meta, nothing in the bundle), sent as `adult_mark` |
| `app/javascript/mastodon/reducers/compose.js` | 2026-12-21 | Compose switch and question (only with the meta key; wording from the server meta, nothing in the bundle), sent as `adult_mark` |
| `app/javascript/mastodon/features/compose/components/footer.tsx` | 2026-12-21 | Compose switch and question (only with the meta key; wording from the server meta, nothing in the bundle), sent as `adult_mark` |
| `app/javascript/mastodon/features/compose/components/hints.tsx` | 2026-12-21 | Compose switch and question (only with the meta key; wording from the server meta, nothing in the bundle), sent as `adult_mark` |
| `app/javascript/mastodon/features/compose/styles.module.scss` | 2026-12-21 | Compose switch and question (only with the meta key; wording from the server meta, nothing in the bundle), sent as `adult_mark` |
| `app/javascript/mastodon/api_types/statuses.ts` | 2026-12-21 | Compose switch and question (only with the meta key; wording from the server meta, nothing in the bundle), sent as `adult_mark` |
| `app/javascript/mastodon/features/report/category.jsx` | 2026-12-21 | Own report reason only with the meta key / only when the server sends that category; wording from the server (meta or admin prop), nothing in the bundle |
| `app/javascript/mastodon/components/admin/ReportReasonSelector.jsx` | 2026-12-21 | Own report reason only with the meta key / only when the server sends that category; wording from the server (meta or admin prop), nothing in the bundle |
| `app/views/admin/reports/show.html.haml` | 2026-12-21 | Opus review: prop `ghostnode_label` (wording of the own report reason) only when the reader sees that category |
| `app/services/webhook_service.rb` | 2026-12-21 | Opus review: the webhook body is rendered closed (`AdultView.closed`) - no marked post in `report.*` payloads |
| `app/javascript/mastodon/features/notifications/components/report.jsx` | 2026-12-21 | Own report reason only with the meta key / only when the server sends that category; wording from the server (meta or admin prop), nothing in the bundle |

Added files (own code, AGPL-3.0-only):

| File | Date | What / why |
| --- | --- | --- |
| `db/migrate/20261221140000_create_ghost_import_tables.rb` | 2026-12-20 | R6a: Additive: source row -> row here (`ghost_import_map`), protocol of real runs (`ghost_import_runs`, numbers and codes only) |
| `app/models/ghostnode/import_map.rb` | 2026-12-20 | R6a: Model of `ghost_import_map` (also tells which posts are archive posts) |
| `app/models/ghostnode/import_run.rb` | 2026-12-20 | R6a: Model of `ghost_import_runs` |
| `app/lib/ghostnode/pixelfed_import.rb` | 2026-12-20 | R6a: Namespace, errors, names that are never imported (18+ instance) |
| `app/lib/ghostnode/pixelfed_import/config.rb` | 2026-12-20 | R6a: Configuration from the environment, fail closed (identifiers, 18+ instance names) |
| `app/lib/ghostnode/pixelfed_import/source.rb` | 2026-12-20 | R6a: What the importer reads (interface, expected Pixelfed layout) |
| `app/lib/ghostnode/pixelfed_import/mariadb_source.rb` | 2026-12-20 | R6a: Read-only access to the Pixelfed MariaDB through the client program; refuses an account that could write |
| `app/lib/ghostnode/pixelfed_import/importer.rb` | 2026-12-20 | R6a: Import (profiles by GhostID, archive posts without any service, albums, follows, direct messages), dry run, idempotent, resumable |
| `app/lib/ghostnode/pixelfed_import/alias.rb` | 2026-12-20 | R6a: Strict check of the Pixelfed actor address for alsoKnownAs, only for the mapped account |
| `app/lib/ghostnode/pixelfed_import/runner.rb` | 2026-12-20 | R6a: What the rake tasks do (import, aliases, redirect list, status) |
| `lib/tasks/ghostnode_import.rake` | 2026-12-20 | R6a: `ghostnode:import:pixelfed`, `pixelfed_aliases`, `pixelfed_redirects`, `pixelfed_status` |
| `app/lib/ghostnode/site_events.rb` | 2026-12-20 | (own file) `account.alias` also accepts the GhostPictures actor address, only for the account the import mapped to it |
| `docs/pixelfed-import.md` | 2026-12-20 | R6a: How the import, the Move and the read-only GhostPictures work together |
| `spec/support/pixelfed_fixture.rb` | 2026-12-20 | R6a: Fake GhostPictures (rows, fake source, MariaDB test schema loader) |
| `spec/ghostnode/pixelfed_import_spec.rb` | 2026-12-20 | R6a: Spec import (dry run, idempotence, resume, no delivery, metadata, names, direct messages, albums, follows, protocol) |
| `spec/ghostnode/pixelfed_alias_spec.rb` | 2026-12-20 | R6a: Spec alias (allowed and forbidden hosts and paths, mapped account only) |
| `spec/ghostnode/pixelfed_maria_spec.rb` | 2026-12-20 | R6a: Spec real read path against a MariaDB test schema (read-only account) |
| `db/migrate/20261221150000_add_adult_mark_to_statuses.rb` | 2026-12-21 | Additive column + partial index |
| `app/lib/ghostnode/adult_view.rb` | 2026-12-21 | The one reading check point: request state (Rack middleware starts closed, `Ghostnode::Gate` opens it for a viewer behind the gate), `hidden?`, `filter(relation, viewer)`, `internal { }` |
| `app/lib/ghostnode/adult_mark.rb` | 2026-12-21 | Prepended to `Status`: default scope, `ghostnode_visible_to(viewer)`, inheritance (boost / reply / quote), gate check on writing, counters / webhooks / FASP / search guards, retraction and publication when the mark changes |
| `app/lib/ghostnode/adult_federation.rb` | 2026-12-21 | The one outgoing check point |
| `app/lib/ghostnode/adult_notifications.rb` | 2026-12-21 | Notification scope and drop rule |
| `app/lib/ghostnode/adult_trends.rb` | 2026-12-21 | Trends ignore marked posts (prepended to `Trends::Tags/Links/Statuses`) |
| `app/lib/ghostnode/internal_peers.rb` | 2026-12-21 | Neutral, empty mounting point `internal_peers` (default: no peers) |
| `config/initializers/ghostnode_adult.rb` | 2026-12-21 | Middleware + prepends |
| `app/lib/ghostnode/adult_texts.rb` | 2026-12-21 | Opus review: wording of switch, question and report reason from the server, only behind the gate (never in the public JS locale files) |
| `app/policies/nil_class_policy.rb` | 2026-12-21 | Opus review: a hidden associated record (`authorize nil`) is denied = 404 instead of an error page |
| `spec/ghostnode/adult_review_spec.rb` | 2026-12-21 | Opus review: embeds, polls/media, webhooks, oversized bodies, albums, wording, streaming of report notifications |
| `config/locales/ghostnode.fr.yml` | 2026-12-21 | Neutral label for the mail / strike list (`user_mailer.warning.categories.gn_cat_x`); wording `ghostnode.adult_ui.*` (server side) |
| `config/locales/ghostnode.ja.yml` | 2026-12-21 | Neutral label for the mail / strike list (`user_mailer.warning.categories.gn_cat_x`); wording `ghostnode.adult_ui.*` (server side) |
| `config/locales/ghostnode.de.yml` | 2026-12-21 | Neutral label for the mail / strike list (`user_mailer.warning.categories.gn_cat_x`); wording `ghostnode.adult_ui.*` (server side) |
| `config/locales/ghostnode.en.yml` | 2026-12-21 | Neutral label for the mail / strike list (`user_mailer.warning.categories.gn_cat_x`); wording `ghostnode.adult_ui.*` (server side) |
| `spec/ghostnode/adult_leak_spec.rb` | 2026-12-21 | Leak tests (no gate, logged out, website down, panic, open gate), writing, inheritance, outgoing federation |
| `spec/ghostnode/adult_mark_spec.rb` | 2026-12-21 | Leak tests (no gate, logged out, website down, panic, open gate), writing, inheritance, outgoing federation |

Changed own files: `app/lib/ghostnode/gate.rb` (`ghostnode_adult_view!` first before_action, `adult_closed_request?`; Opus review: embeds always closed), `app/lib/ghostnode/report_category.rb`
(`category` reader shows "other" without the gate; the validation uses the raw value). Opus review: `adult_view.rb` (`closed { }`, `as_viewer(account) { }`),
`adult_federation.rb` (a body with more than 2000 addresses or nested deeper than 8 levels is dropped - fail closed), `adult_mark.rb` (marking a published
post also tells FASP providers `delete`), R4 albums bound to the mark (`app/models/ghost_album.rb`: marked posts through `AdultView.filter`, never in the
ActivityPub collection or as cover, albums with only marked posts invisible without the gate and for other servers, hidden items kept when the owner saves
without the gate; `app/controllers/activitypub/ghost_albums_controller.rb`; `app/lib/ghostnode/photos.rb`: `adult_column?` always true).

## Stage R5c "18+ follow-up" (2026-12-21)

Neutral names outside (API, bundle): `adult_mark` -> `gn_flag_k`, meta `ghostnode_adult` -> `gn_meta` (keys `a` switch, `b` question, `c`/`d` report reason),
category `ghostnode_unmarked_sensitive` -> `gn_cat_x`, JS `COMPOSE_GN_FLAG_CHANGE`, `ComposeGnSwitch`, `gnSwitchOn`, `gnHint`. The column `statuses.adult_mark` keeps its internal name.

Modified upstream files (marked `GHOSTNODE (R5c)`):

| File | What / why |
| --- | --- |
| `config/initializers/paperclip.rb` | Filesystem `path` is a lambda: attachments flagged `ghostnode_private` live under `GHOSTSOZIALS_PRIVATE_MEDIA_ROOT` (outside `public/`) |
| `config/routes.rb` | `GET /gn/m/:id/:which/:style/:exp/:viewer/:sig` (signed, short-lived media address) |
| `db/schema.rb` | Generated: `media_attachments.ghostnode_private` + partial index |
| `app/serializers/rest/media_attachment_serializer.rb` | Flagged attachments: signed address for a viewer behind the gate, otherwise nil |
| `app/controllers/media_controller.rb` | Flagged attachments: 404 |
| `app/controllers/tags_controller.rb`, `api/v1/tags_controller.rb`, `api/v1/timelines/tag_controller.rb` | Marked-only tag behaves like an unknown tag |
| `app/controllers/api/v1/trends/tags_controller.rb`, `api/v1/featured_tags/suggestions_controller.rb`, `api/v1/featured_tags_controller.rb`, `api/v1/accounts/featured_tags_controller.rb`, `activitypub/collections_controller.rb`, `app/serializers/rest/profile_serializer.rb`, `app/services/tag_search_service.rb` | Marked-only tags left out (`Ghostnode::AdultTags`) |
| `app/services/fetch_link_card_service.rb` | No link preview fetched for a marked post |
| `app/serializers/rest/report_serializer.rb`, `app/views/admin/reports/index.html.haml`, `show.html.haml` | Marked posts not listed / counted without the gate; neutral note |
| `app/controllers/api/v1/statuses_controller.rb`, `app/serializers/rest/status_serializer.rb`, `initial_state_serializer.rb`, `credential_account_serializer.rb`, JS files of R5b, `app/models/report.rb`, `config/locales/ghostnode.*.yml` | Neutral names (see above); locale: `ghostnode.neutral_notice.*` |
| `app/lib/ghostnode/site_api.rb` (own) | New outgoing act `report.adult` |

Added own files: `db/migrate/20261221160000_add_private_flag_to_media_attachments.rb`, `app/lib/ghostnode/{private_media,adult_tags,adult_reports,neutral_notice}.rb`,
`app/controllers/ghostnode/private_media_controller.rb`, `app/workers/ghostnode/adult_report_worker.rb`, `spec/ghostnode/{private_media,adult_followup}_spec.rb`.

Per-file rows (R5c, one line per changed upstream file):

| File | Date | What / why |
| --- | --- | --- |
| `app/controllers/activitypub/collections_controller.rb` | 2026-12-21 | R5c: marked-only tags left out (`Ghostnode::AdultTags`) |
| `app/controllers/api/v1/accounts/featured_tags_controller.rb` | 2026-12-21 | R5c: marked-only tags left out (`Ghostnode::AdultTags`) |
| `app/controllers/api/v1/featured_tags/suggestions_controller.rb` | 2026-12-21 | R5c: marked-only tags left out (`Ghostnode::AdultTags`) |
| `app/controllers/api/v1/featured_tags_controller.rb` | 2026-12-21 | R5c: marked-only tags left out (`Ghostnode::AdultTags`) |
| `app/serializers/rest/profile_serializer.rb` | 2026-12-21 | R5c: marked-only tags left out (`Ghostnode::AdultTags`) |
| `app/services/tag_search_service.rb` | 2026-12-21 | R5c: marked-only tags left out (`Ghostnode::AdultTags`) |
| `app/controllers/api/v1/trends/tags_controller.rb` | 2026-12-21 | R5c: marked-only tags left out (`Ghostnode::AdultTags`) |
| `app/controllers/api/v1/tags_controller.rb` | 2026-12-21 | R5c: a tag only marked posts use answers like an unknown tag |
| `app/controllers/api/v1/timelines/tag_controller.rb` | 2026-12-21 | R5c: a tag only marked posts use answers like an unknown tag |
| `app/controllers/tags_controller.rb` | 2026-12-21 | R5c: a tag only marked posts use answers like an unknown tag |
| `app/controllers/media_controller.rb` | 2026-12-21 | R5c: flagged (private) attachments answer 404 |
| `app/serializers/rest/media_attachment_serializer.rb` | 2026-12-21 | R5c: signed short-lived address for flagged attachments, nil without the gate |
| `app/serializers/rest/report_serializer.rb` | 2026-12-21 | R5c: marked posts not listed without the gate |
| `app/services/fetch_link_card_service.rb` | 2026-12-21 | R5c: no link preview for a marked post |
| `app/views/admin/reports/index.html.haml` | 2026-12-21 | R5c: count of visible reported posts |
| `config/initializers/paperclip.rb` | 2026-12-21 | R5c: path lambda, private root for flagged attachments |
| `app/controllers/media_proxy_controller.rb` | 2026-12-21 | R5c review: flagged (private) attachments answer 404 (held media of a suspended author would otherwise be sent to a moderator without the gate) |
| `app/models/status_edit.rb` | 2026-12-21 | R5c review: `PreservedMediaAttachment` delegates `ghostnode_private?` (edit history renders through the media serializer) |
| `app/mailers/user_mailer.rb` | 2026-12-21 | R5c review: the warning mail of a moderation action leaves marked posts out (nothing of a marked post in a mail) |
| `app/views/admin/accounts/moderation_actions/new.html.haml` | 2026-12-21 | R5c review: count of the reported posts the viewer may see |
| `app/views/admin/accounts/moderation_actions/preview.html.haml` | 2026-12-21 | R5c review: marked posts not listed without the gate |

## Stage R5d (follow-ups of the R5c review)

Changed upstream files (one line per file):

| File | Date | What / why |
| --- | --- | --- |
| `app/javascript/mastodon/main.tsx` | 2026-12-21 | R5d: starts `startMediaRefresh` (ghostnode/media/refresh.ts): when a private media address ran out, the status is refetched once and the fresh address is put in place |

Added own files: `app/javascript/ghostnode/media/refresh.{ts,test.ts}`. Own files changed (not upstream): `app/lib/ghostnode/private_media.rb` (ENV `GHOSTSOZIALS_PRIVATE_MEDIA_TTL` 60..3600 default 300, 15 s gate answer cache for the delivery, row lock when moving files), `app/controllers/ghostnode/private_media_controller.rb`, `spec/ghostnode/private_media_spec.rb`.
Review fixes R5d: new own file `config/initializers/ghostnode_private_media_log.rb` (the signed media address is never logged: `Rails::Rack::SilenceRequest` for `/gn/m/` + lograge ignore in production); own `app/lib/ghostnode/gate.rb` gets the public helper `Gate.cache_epoch(sub)` (marked GHOSTNODE, no change of gate semantics); `PrivateMedia.resolve` also denies suspended / disabled viewers and its gate cache key carries the gate epochs. No upstream file changed.

## Stage R5e "reading settings and posts of other servers" (2026-12-22)

Own files: `app/lib/ghostnode/{reading_settings,adult_signals,adult_copies,adult_sweep}.rb`, `app/workers/ghostnode/adult_sweep_worker.rb`,
`spec/ghostnode/{reading_settings,adult_incoming}_spec.rb`. Changed own files: `adult_mark.rb` (`apply!`, quotes follow, media of other servers),
`private_media.rb` (cached files of other servers move to the private root; without one the cache is dropped), `adult_domain_worker.rb`,
`config/initializers/ghostnode_adult.rb`, `config/locales/ghostnode.*.yml`. No migration.

| File | Date | What / why |
| --- | --- | --- |
| `app/lib/activitypub/activity/create.rb` | 2026-12-22 | R5e: posts over the hard limit are not stored; signals of other servers set the mark (`Ghostnode::AdultSignals`) |
| `app/services/activitypub/process_status_update_service.rb` | 2026-12-22 | R5e: an edit can add the mark (never removes it); an edit over the hard limit removes the stored copy |
| `app/views/settings/preferences/appearance/show.html.haml` | 2026-12-22 | R5e: "expand content warnings" and "show all media" locked without the gate, neutral hint |
| `app/serializers/initial_state_serializer.rb` | 2026-12-22 | R5e: nobody signed out gets "show all" |
| `app/controllers/media_proxy_controller.rb` | 2026-12-22 | R5e: also refuses files of marked posts that are not flagged yet |
| `config/sidekiq.yml` | 2026-12-22 | R5e: scheduler entry `ghostnode_adult_sweep` (catch-up on stored posts) |

Follow-up R5e (2026-12-22), hard limit and late marks. New own files: `app/lib/ghostnode/{minor_limit,minor_hold}.rb`,
`app/workers/ghostnode/{minor_hold,adult_replies,adult_stream}_worker.rb`, `app/controllers/ghostnode/held_posts_controller.rb`,
`app/views/ghostnode/held_posts/_actions.html.haml`, `spec/ghostnode/minor_limit_spec.rb`. Changed own files: `adult_signals.rb`,
`adult_mark.rb`, `adult_sweep.rb`, `adult_copies.rb`, `private_media.rb`, `gate.rb` (held posts need moderation rights),
`config/initializers/ghostnode_gate.rb` (two routes), `config/locales/ghostnode.*.yml`.

| File | Date | What / why |
| --- | --- | --- |
| `app/views/admin/reports/show.html.haml` | 2026-12-22 | R5e: decision buttons for held posts (only for report rights with the gate) |

Review R5e (2026-12-22): no further upstream file changed. New own file: `app/mailers/ghostnode/post_notice_mailer.rb` (neutral mails to
the author). `minor_limit.rb`: news, law, rules and prevention are no hit, names and other words excluded; `minor_hold.rb`: release gives
the post back as it was, decided posts are not held again, reports of removed copies keep the address of the original, and
`Ghostnode::MinorHold::KeepHeld` is prepended to `Scheduler::UserCleanupScheduler` (same loop, without posts that wait for a decision -
compare it when upstream changes `clean_discarded_statuses!`). `adult_mark.rb`, `adult_replies_worker.rb`: a late mark does not touch
replies of other local people and never deletes their quotes on other servers.

Report notice (2026-12-22): the website also gets open/resolved and "filed by the server" (`adult_reports.rb`,
`app/workers/ghostnode/adult_report_worker.rb`). New own file: `app/workers/ghostnode/adult_report_catchup_worker.rb` (sends what the
website has not confirmed yet).

| File | Date | What / why |
| --- | --- | --- |
| `config/sidekiq.yml` | 2026-12-22 | scheduler entry `ghostnode_adult_report_catchup` (report notices the website has not confirmed) |

## Wolf head logo (owner decision, 2026-12-22)

The wolf head is always the logo of GhostSocials. The art is written by `app/javascript/ghostnode/brand/build_assets.mjs` and
`build_mailer_assets.mjs` (icons, SVG logos, mail pictures, preview, badge, error/loading pictures, empty states); only the default
avatar of users stays the neutral ghost. Logos uploaded by the server operator (site uploads) still take precedence.

Changed upstream files:

| File | Date | Change |
| --- | --- | --- |
| `app/views/layouts/application.html.haml` | 2026-12-22 | Safari `mask-icon` link removed (needs a one-colour SVG; Safari uses the favicon instead) |

Added files (artwork supplied by the project owner; the script is own code, AGPL-3.0-only):

| File | Date | Change |
| --- | --- | --- |
| `app/javascript/ghostnode/brand/wolf-original.png` | 2026-12-22 | Source picture of the logo (unchanged original) |
| `app/javascript/ghostnode/brand/wolf.mjs` | 2026-12-22 | Removes faint alpha specks, crops and scales the source |

## Stage X4 "Website list and reports" (2026-12-25)

Signed calls of the website API: the website asks for the marked posts of local accounts it names, for one person it names, and
puts a reported post into the report queue here. No upstream file changed.

| File | Date | Change |
| --- | --- | --- |
| `app/lib/ghostnode/peer_list.rb` | 2026-12-25 | (new, own) answers `peer.list`: gate of the viewer checked here again, only local, marked, public posts (no boost, reply, quote), pictures only as signed addresses of the private storage, everything the post says in full for the website's word filter, answer under 64 KB |
| `app/lib/ghostnode/peer_report.rb` | 2026-12-25 | (new, own) `peer.report` (report of the server, optionally hidden through the existing hold, answers hashes of the files, no content) and `peer.drop` (removes a post held that way) |
| `app/lib/ghostnode/private_media.rb` | 2026-12-25 | (own file) every fetch checks the author, blocks and visibility again (staff with a report on the post keep access); lifetime of an address at most 300 s |
| `app/lib/ghostnode/site_api.rb` | 2026-12-25 | (own file) `peer.list`, `peer.report`, `peer.drop` accepted on `/siteapi` |
| `app/lib/ghostnode/peer_report.rb`, `app/lib/ghostnode/minor_hold.rb`, `config/locales/ghostnode.{de,en,fr,ja}.yml` | 2026-12-25 | (own files) `peer.release`; three levels of a report from the website; `MinorHold.restore!` split out of `release!`; posts are looked up by number + local only |
| `app/controllers/admin/reports_controller.rb` | 2026-12-25 | a report about the own account and an own appeal are not found by that person (`Ghostnode::OwnCase`) |
| `app/controllers/admin/report_notes_controller.rb` | 2026-12-25 | a report about the own account and an own appeal are not found by that person (`Ghostnode::OwnCase`) |
| `app/controllers/admin/statuses_controller.rb` | 2026-12-25 | a report about the own account and an own appeal are not found by that person (`Ghostnode::OwnCase`) |
| `app/controllers/admin/reports/actions_controller.rb` | 2026-12-25 | a report about the own account and an own appeal are not found by that person (`Ghostnode::OwnCase`) |
| `app/controllers/admin/accounts/moderation_actions_controller.rb` | 2026-12-25 | a report about the own account and an own appeal are not found by that person (`Ghostnode::OwnCase`) |
| `app/controllers/admin/disputes/appeals_controller.rb` | 2026-12-25 | a report about the own account and an own appeal are not found by that person (`Ghostnode::OwnCase`) |
| `app/controllers/api/v1/admin/reports_controller.rb` | 2026-12-25 | a report about the own account and an own appeal are not found by that person (`Ghostnode::OwnCase`) |
| `app/controllers/api/v1/admin/account_actions_controller.rb` | 2026-12-25 | a report about the own account and an own appeal are not found by that person (`Ghostnode::OwnCase`) |
| `app/policies/report_policy.rb` | 2026-12-25 | a report about the own account and an own appeal are not found by that person (`Ghostnode::OwnCase`) |
| `app/policies/appeal_policy.rb` | 2026-12-25 | a report about the own account and an own appeal are not found by that person (`Ghostnode::OwnCase`) |
| `app/policies/admin/status_policy.rb` | 2026-12-25 | a report about the own account and an own appeal are not found by that person (`Ghostnode::OwnCase`) |
| `app/services/report_service.rb` | 2026-12-25 | the reported person is not notified about a report on themselves |
| `app/lib/ghostnode/own_case.rb` | 2026-12-25 | (new, own) who is exempt, own matters left out, recipients of report notices |
| `app/lib/ghostnode/site_events.rb` | 2026-12-25 | (own file) hands these calls to their modules |
| `config/initializers/ghostnode_gate.rb` | 2026-12-25 | (own file) the parameters `subs` and `viewer` are filtered from the request log |
| `spec/ghostnode/peer_list_spec.rb` | 2026-12-25 | (new, own) |
| `spec/ghostnode/peer_list_delivery_spec.rb` | 2026-12-25 | (new, own) the picture addresses of `peer.list` work on the delivery of the private storage |
| `spec/ghostnode/peer_report_spec.rb` | 2026-12-25 | (new, own) |
| `spec/ghostnode/private_media_spec.rb` | 2026-12-25 | (own spec) state at the time of the fetch, shorter lifetime |
| `spec/ghostnode/minor_limit_spec.rb` | 2026-12-25 | (own spec) the neutral mail is checked in what is read, not in random headers |
| `app/controllers/admin/account_moderation_notes_controller.rb` | 2026-12-25 | no notes about oneself (`Ghostnode::OwnCase`) |
| `app/controllers/admin/accounts_controller.rb` | 2026-12-25 | moderation notes about oneself are not shown |
| `app/controllers/admin/collections_controller.rb` | 2026-12-25 | batch actions on the own account are not found |
| `app/models/admin/moderation_action.rb` | 2026-12-25 | posts under an open report of the website are only removed on its decision (`Ghostnode::MinorHold.locked?`) |
| `app/policies/account_policy.rb` | 2026-12-25 | nobody lifts a suspension, silencing or sensitive mark of the own account |
| `app/services/delete_account_service.rb` | 2026-12-25 | posts the website reported survive account deletion and the purge after a suspension; who reported is forgotten with the account |
| `app/models/admin/status_batch_action.rb` | 2026-12-25 | a post the website reported cannot be taken out of its report |
| `db/schema.rb` | 2026-12-26 | Generated: table `ghostnode_site_locks` (additive) |
| `db/migrate/20261226000000_create_ghostnode_site_locks.rb` | 2026-12-26 | Additive migration: posts the website has marked |
