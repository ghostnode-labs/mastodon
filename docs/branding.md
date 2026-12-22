# Mastodon branding to replace (input for stage R3)

Review R0, 2026-12-20. Source: Mastodon trade mark policy (<https://joinmastodon.org/trademark>, last updated 2026-08-12, read 2026-12-20)
and the owner rule "no Mastodon/Pixelfed logos, mascots, names or emoji sets in the interface" (ghostsozials `CLAUDE.md`, plan section 12.7).

## What the trade mark policy says (summary, not legal advice)

- The name "Mastodon" and the Mastodon logos are trade marks of Mastodon GmbH; the AGPL does not grant a trade mark licence.
- A fork that changes more than switches, small visual tweaks, translations and bug fixes (GhostSocials does) **must use its own
  branding, logos and trade marks** so that users see there is no affiliation with or endorsement by Mastodon GmbH.
- The **word** "Mastodon" (never the logos) may be used in truthful statements about the relationship, e.g.
  "derived from the source code of the Mastodon software", and in referential phrases such as "compatible with Mastodon" /
  "works with Mastodon apps". **Not** as part of a product, service or server name.
  "Powered by Mastodon" is not one of the listed examples - use "basiert auf dem Quellcode der Mastodon-Software" instead.
- Domain: no "Mastodon" (or similar, e.g. "mstdn") in the second-level domain; `social.ghostnode-labs.dev` is fine.
- Recommended footer / About text (German UI): "GhostSocials basiert auf dem Quellcode der Mastodon-Software (AGPL-3.0).
  Nicht mit Mastodon GmbH verbunden oder von ihr unterstützt." plus the source link of the running version (AGPL section 13).
- Open point for the lead/owner: the repository name `ghostnode-labs/mastodon` and the root-script command `ghostnode mastodon`
  are internal/technical names (GitHub fork network); the product name shown to users is only **GhostSocials**.

## Assets and places to replace (upstream v5.0.4)

| What | Files / places | Replace with |
| --- | --- | --- |
| Logo (symbol, wordmark) | `app/javascript/images/logo.svg`, `logo-symbol-icon.svg`, `logo-symbol-wordmark.svg`, `app-icon.svg`; inline SVG in `app/javascript/mastodon/components/logo.tsx`; `lib/assets/wordmark.{dark,light}.png` (+ `.css`) | Wolf head logo (owner, 2026-12-22; source `app/javascript/ghostnode/brand/wolf-original.png`) |
| App / browser icons | `app/javascript/icons/*` (android-chrome, apple-touch-icon, favicon), `app/helpers/branding_helper.rb`, `lib/tasks/branding.rake`, PWA manifest | GhostSocials icons (admin "Branding" uploads can override, but the defaults must be ours too) |
| Web push icons | `public/badge.png`, `public/web-push-icon_{expand,favourite,reblog}.png`, `app/javascript/mastodon/service_worker/web_push_notifications.js` | own icons |
| Mascot / elephant illustrations | `app/javascript/images/elephant_ui*.svg` (empty states, modals, `components/empty_state`, `regeneration_indicator`, `multi_column_placeholder`, `modal_placeholder`), `friends-cropped.png`, `anniversary.svg`, `public/oops.gif`, `public/oops.png` (error page), `public/loading.gif`, `public/loading.png` | own illustrations or none |
| Annual report ("Wrapstodon") | `app/javascript/images/archetypes/**`, `app/views/wrapstodon/_og_image.html.haml`, font folder `silkscreen-wrapstodon` (font itself is OFL, the name is Mastodon's) | own artwork and name, or switch the feature off |
| Link preview image | `app/javascript/images/preview.png` (`app/views/shared/_og.html.haml`) | own Open Graph image |
| E-mails | `app/javascript/images/mailer/logo.png`, `mailer/wordmark.png`, `mailer-new/common/logo-header.png`, `logo-footer.png`, `header-bg-*.png`, `mailer-new/welcome/feature_*.png`, `purple-extra-soft-*.png`; texts in `app/views/user_mailer/*` and `config/locales/*` | own mail design; keep Tabler icons (MIT) if wanted |
| App store buttons | `app/javascript/images/mailer-new/store-icons/btn-app-store.png`, `btn-google-play.png`; links in `app/helpers/application_helper.rb`, `features/ui/components/link_footer.tsx`, `features/navigation_panel/footer_links.tsx`, `closed_registrations_modal`, `about` | neutral "Apps" page (Tusky, Ivory, ... as text links, US stores labelled) |
| Links to joinmastodon.org | `link_footer.tsx`, `footer_links.tsx`, `features/about/index.jsx`, `closed_registrations_modal`, `direct_timeline`, `app/views/shared/_web_app.html.haml`, `app/views/settings/verifications/show.html.haml` | GhostNode help pages; one truthful "basiert auf Mastodon" link on About |
| Product name in texts | `config/locales/*.yml`, `app/javascript/mastodon/locales/*.json` ("Mastodon" as the name of the service, e.g. sign-up, about, e-mails), page titles | "GhostSocials" where the service is meant; "Mastodon" only where other servers/apps are meant ("auch mit Mastodon-Apps nutzbar") |
| Colours / styles | `app/javascript/styles/mastodon/branding.scss`, Mastodon purple tokens | GhostNode tokens (already in `styles/ghostnode/_theme.scss`) |
| Sound | `public/sounds/boop.{mp3,ogg}` (Mastodon's notification sound, AGPL as part of upstream) | own sound (optional; not a trade mark, but part of the Mastodon identity) |
| Emoji set | `public/emoji` (Twemoji, CC-BY-4.0 - not Mastodon's own); emoji style setting "Twemoji" | keep with visible CC-BY attribution, or switch to native emoji only (owner decision; plan section 12.7 lists "emoji sets") |

Not branding: default avatars/headers `public/avatars/original/missing.png`, `public/headers/original/missing.png` (check the look in R3),
Material Symbols and the fonts (third-party licences, see `REUSE.toml`).

## Status after stage R3, first slice (2026-12-20)

Done (since 2026-12-22 with the wolf head logo, generators `app/javascript/ghostnode/brand/build_*.mjs`):
logo, symbol, wordmark and app icon SVGs; all browser/app icons (`app/javascript/icons/*`); notification badge and web push icons;
the six elephant illustrations (now a neutral ghost); default avatar `missing.png`; error and loading pictures (`oops.*`, `loading.*`,
`public/500.html`); Open Graph preview image; notification sound `boop.*` (own synthesized tone); sidebar header ("powered by Mastodon"
removed, own symbol); footer links to joinmastodon.org (apps, help, feedback) removed; footer line "GhostSozial v... - basiert auf Mastodon v...";
default `site_title` and WebAuthn name "GhostSozial"; annual report ("Wrapstodon") off by default.

## Status after stage R3, second slice (2026-12-20)

Done: mails (logo, header/footer, welcome illustrations, soft tints, colours of `mailer.scss`, product name in layout and alt texts; the
store buttons are gone, the apps step links to the neutral GhostNode apps page, `Ghostnode::Links`); `app_store_url_*` removed from
`application_helper.rb`; PWA manifest without related Mastodon store apps; remaining joinmastodon.org links (about "powered by",
`closed_registrations_modal`, `direct_timeline`, hidden donation shortcut in `ui/index.jsx`, `shared/_web_app.html.haml`, verification page)
replaced; product name "GhostSozial" in `config/locales/{de,en,fr,ja}.yml` and `mastodon/locales/{de,en,fr,ja}.json` where our service is meant
(kept: "Mastodon-Server/-Apps/-kompatibel" and the admin update/software texts, which name the software); `lib/assets/wordmark.*` own art; admin
sidebar shows the own wordmark, the CSS wordmark trick is removed; Twemoji kept, attribution on the About page ("Emoji: Twemoji, CC BY 4.0,
Twitter, Inc and other contributors"); About page notice "basiert auf dem Quellcode der Mastodon-Software ... nicht mit Mastodon GmbH verbunden".

Footer line decision: **"GhostSozial v{ours} - basiert auf Mastodon v{upstream}"** stays (the policy allows "Mastodon" only as a truthful
statement about the relationship, not as a second product name next to ours; a bare "GhostSozial v0.3.0 / Mastodon v5.0.4" pair would read like
two products). The awkward line break is solved by keeping each half on one line (breaks only at the dash).

Still open: the Tabler tile icons of `mailer-new/heading` and `welcome-icons` have a purple tile colour (icons are MIT, not a trade mark);
`friends-cropped.png`, `anniversary.svg`, `archetypes/**`, `silkscreen-wrapstodon` (annual report, feature off); admin-only texts
(software updates, Elasticsearch hints) and `docs.joinmastodon.org` links in the admin area still name Mastodon (they refer to the software);
translations in other locales than de/en/fr/ja still say "Mastodon" as the service name; the exact URL of the GhostNode apps/help page
(`GHOSTNODE_HELP_URL`/`GHOSTNODE_APPS_URL`, default `https://ghostnode-labs.dev/`).
