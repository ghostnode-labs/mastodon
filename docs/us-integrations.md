# US and third-party integrations (review of stage R0, 2026-12-20)

Rule (owner, 2026-12-06 / 2026-12-20): no US cloud dependency (CLOUD Act / FISA); US services only optional, **off by default** and
labelled with the reason; non-US providers (EU, Telegram, ...) are fine without a warning. Reviewed against upstream v5.0.4 (`config/`, `app/lib`, `app/services`, `Gemfile`, `.env.production.sample`).
Result: **no code change needed in R0** - every integration is off unless the operator sets an environment variable or an admin switch.
The spec `spec/ghostnode/us_integrations_defaults_spec.rb` pins these defaults.

| Integration | Where | Default | Provider / country | Verdict |
| --- | --- | --- | --- | --- |
| Translation | `config/translation.yml`, `app/lib/translation_service/` | off (no `DEEPL_API_KEY`, no `LIBRE_TRANSLATE_ENDPOINT`) | DeepL SE (Germany, EU) or LibreTranslate (own server) | fine; recommended: own LibreTranslate, DeepL allowed without a warning |
| Web push | `config/vapid.yml`, `config/application.rb` | VAPID keys come from the environment; delivery goes through the browser vendor's push service (Google, Mozilla, Apple = US) | each user switches it on in the browser | opt-in by the user; the UI hint "browser push service = US provider, CLOUD Act" still has to be added (later stage, own UI text) |
| Object storage (S3) | `config/initializers/paperclip.rb`, `.env.production.sample` | off (`S3_ENABLED` unset); the sample file shows `S3_ENABLED=true` as an example only | AWS (US) unless `S3_ENDPOINT` points to an EU / own provider | off; the root-script role must not copy the sample value; S3 stays an opt-in with the reason |
| hCaptcha | `app/controllers/concerns/auth/captcha_concern.rb`, `config/captcha.yml` | off (needs keys **and** the admin switch) | hCaptcha (Intuition Machines, US) | off; opt-in only, CSP opens hcaptcha.com only when enabled |
| Software update check | `config/mastodon.yml` (`software_update_url`), `app/services/software_update_check_service.rb` | **on**: asks `https://api.joinmastodon.org/update-check?version=...` (sends only the version number) | Mastodon gGmbH (Germany) | not a US service, no user data; kept for security notices. Override with `UPDATE_CHECK_URL` (empty = off). Hosting of that endpoint not verified |
| Donation campaigns | `config/mastodon.yml` (`DONATION_CAMPAIGNS_URL`) | off (empty) | - | off |
| E-mail | `.env.production.sample` (`SMTP_*`) | none | operator's own SMTP / GhostMail | fine; no Resend/Mailgun/SendGrid code in the tree |
| Telemetry / error reporting | `Gemfile` | no Sentry/Bugsnag gem; `prometheus_exporter` and OpenTelemetry (group `opentelemetry`, `require: false`) only active when the operator sets them | own endpoint | off |
| Full-text search | `ES_*` in `.env.production.sample` | optional Elasticsearch/OpenSearch on the own server | own server | fine |
| FASP (fediverse auxiliary service providers) | `app/lib/fasp/`, feature flag `Mastodon::Feature.fasp_enabled?` | off (experimental feature) | third-party providers chosen by the admin | off; review before enabling |
| Link previews / OEmbed | `app/services/fetch_link_card_service.rb`, `app/lib/request.rb` | on | fetches the linked page from the remote site through the SSRF-guarded `Request` | no fixed US dependency; keep |
| Fonts / CDN | `app/javascript`, `app/views/layouts` | all assets are served by the app itself | - | no Google Fonts or CDN found |
| App store buttons | `app/helpers/application_helper.rb`, mailer images | static links/images (Google Play, App Store) | links only, no data transfer on page load | cosmetic; replace in the design stage |
| Docker / image build | `Dockerfile`, upstream CI | not used by GhostNode (image is built on the own server from the signed commit) | - | upstream workflows left untouched |

Not verified (no network access to the services, no running instance): where `api.joinmastodon.org` is hosted; whether the Roboto / emoji assets match the
assumed licences (see `docs/third-party.json`). Both are open items for the Opus review.
