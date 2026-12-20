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
| `config/mastodon.yml` | 2026-12-07 | `0f12adcd17` | Default source repository `ghostnode-labs/mastodon` and version metadata `ghostnode` (AGPL section 13 source link of the running version) |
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
| `app/javascript/images/logo.svg` | 2026-12-20 | R3: Replaced by the GhostNode symbol |
| `app/javascript/images/logo-symbol-icon.svg` | 2026-12-20 | R3: Replaced by the GhostNode symbol |
| `app/javascript/images/logo-symbol-wordmark.svg` | 2026-12-20 | R3: Replaced by symbol + "GhostSozial" |
| `app/javascript/images/app-icon.svg` | 2026-12-20 | R3: Replaced by the GhostNode symbol |
| `app/javascript/images/elephant_ui.svg` | 2026-12-20 | R3: Mascot replaced by a neutral ghost illustration (same size) |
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
| `app/javascript/ghostnode/brand/build_assets.mjs` | 2026-12-20 | R3: Generator of the placeholder art (SVG/PNG, own drawing) |
| `app/javascript/styles/ghostnode/_layout.scss` | 2026-12-20 | R3: Full-width layout: 4-column grid (2 narrow, 1 phone), cards s/m/l/xl, media tiles, dialogs between the sidebars |
| `spec/ghostnode/version_spec.rb` | 2026-12-20 | R3: Spec for the product version and the initial state field |
| `spec/requests/api/v1/instance_spec.rb` | 2026-12-20 | R3: Spec follows the new default `site_title` GhostSozial |
| `GHOSTNODE.md` | 2026-12-20 | R3: change table row "Layout (R3)" |
