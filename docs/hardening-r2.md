# Stage R2 "Hardening" - review result (2026-12-20)

Scope: review of all GhostNode patches, SSRF guard, incoming HTTP signatures and inbox, media/upload limits, 10 images per post,
`AUTHORIZED_FETCH` recommendation. Base: Mastodon v5.0.4 plus the GhostNode fork (branch `work/r0`). Binding rules: `docs/PLAN.md` section 5a
(project home repo `ghostnode-labs/ghostsozials`). Specs: `spec/ghostnode/ssrf_guard_spec.rb`, `signature_policy_spec.rb`, `media_hardening_spec.rb`
and additions in `backfill_account_service_spec.rb`, `ghostnode_sso_spec.rb`. Tests are fully mocked (WebMock, fake resolver, one local TCP server).

## 1. Review of the existing GhostNode patches

| Patch | Result |
| --- | --- |
| Backfill (`Ghostnode::Backfill*`) | **Finding fixed:** fetches were signed with the key of the first local follower (`on_behalf_of: local_follower`). Now they use the instance actor like every other outgoing GET (plan 5a.3, JsonLdHelper default `Account.representative`); a user key is never exposed to a remote server for a fetch triggered by another user. Otherwise fine: host binding of `first`/`next` pages and of every object (`non_matching_uri_hosts?`), only public `Create` of the account itself, `expected_actor_uri`, inline objects only via `safe_prefetched_embed`, 24 h per account and 20 per hour per server. |
| SSO name (`omniauthable.rb`, `GhostnodeSso`) | **Finding fixed:** `ensure_unique_username` compared case-sensitively while the username validator is case-insensitive, so a GhostID name that differs only in letter case from an existing local name (`Natsuki` vs `natsuki`) made the sign-in fail with `RecordInvalid`. Now case-insensitive, gets a suffix (`Natsuki_1`). Identity stays bound to `sub`; blocked/empty names fall back to the id. `ALLOW_UNSAFE_AUTH_PROVIDER_REATTACH` must stay unset (upstream default). |
| Post length (`StatusLengthValidator`) | OK: range 500-10000 from an admin setting, only for local posts. |
| Role badge (`UserRole`, serializer, JS) | OK: shortcode must be an enabled local custom emoji, image URL from the emoji, no HTML injection (`<img src>` only). |
| `GhostnodeSso.one_click?` / CSP | OK: SSO form-action rule still only with exactly one provider. |
| `Request`/`PrivateAddressCheck` (not patched before) | see 2. |

## 2. SSRF guard (plan 5a.3)

Mechanism (upstream, unchanged in structure): every outgoing request goes through `Request` with `Request::Socket`; the socket resolves the host **itself**
(`Resolv`, max. 2 IPv6 + 2 IPv4), checks every answer with `PrivateAddressCheck.private_address?` and connects to **exactly that checked IP**
(`pack_sockaddr_in(port, address)`), so there is no second resolution and no DNS rebinding window. IP literals are checked without DNS. Every redirect hop is a new
`Request::Socket` and is checked again (`follow: { max_hops: 3 }`). Private answers are never connected to; if all answers are private `PrivateNetworkAddressError` is raised.
All outbound HTTP in `app/` uses `Request` (checked by grep); `Fasp::Request` uses `Request::Socket` as well and is only active with `EXPERIMENTAL_FEATURES=fasp`.

Gaps found and **fixed** (patch in `app/lib/private_address_check.rb`, GHOSTNODE block): not blocked before - `::ffff:0:0:0/96` (IPv4-translated, SIIT: `::ffff:0:127.0.0.1`
passed as a public IPv6 address), `fec0::/10` (site-local), `5f00::/16` (SRv6), `2001:2::/48` (benchmarking), `100:0:0:1::/64` (dummy prefix). IPv4-mapped (`::ffff:a.b.c.d`), IPv4-compatible,
NAT64 (`64:ff9b::/96`, `64:ff9b:1::/48`), 6to4, Teredo, ULA, link-local, CGNAT, documentation ranges, multicast were already covered. Decimal/octal/hex IP spellings
(`2130706433`, `0x7f000001`, `127.1`) are not parsed by `IPAddr`, are treated as names and never produce a loopback connection.

Remaining, deliberately accepted (operator decisions):
- `ALLOWED_PRIVATE_ADDRESSES` (env) and `Rails.env.development?` switch the check off. **Production must never run with `RAILS_ENV=development` and must not set `ALLOWED_PRIVATE_ADDRESSES`** (root script check, stage R8).
- Requests with `allow_local: true` skip the check: webhook delivery (admin-configured URLs, permission "manage webhooks"), LibreTranslate (admin setting), media-privacy server check. Admin-only, 2FA; keep the translation provider off (docs/us-integrations.md).
- An HTTP(S) proxy (`http_proxy`) uses `ProxySocket` without the check (the proxy must enforce it). Not configured.

## 3. Incoming HTTP signatures and inbox (plan 5a.1, 5a.2) - behaviour documented, pinned by `signature_policy_spec.rb`

Supported: cavage-12 (`rsa-sha256`, `hs2019`) and RFC 9421 (header `Signature-Input`, via Linzer).
- Required parts: Date or `(created)`; `(request-target)` or digest; **GET: Host**; **POST: Digest/Content-Digest signed and checked against the raw body (SHA-256)**; RFC 9421: `created`, `@method`, `@target-uri`, `content-digest` on POST.
- Time window: `Date`/`created` at most 1 h in the future; the signature is valid 5 minutes (or the given `expires`, never more than 12 h) plus 1 h clock skew. This is **tighter** than the 1 h/12 h of 5a.1 - kept.
- keyId <-> actor: the key is looked up by `keyId` (cached `Keypair`, else fetched with the guard; `acct:` legacy), the verified actor is the **owner of that key**. `ProcessActivityService#different_actor?` then
  treats an activity whose `actor` differs from the signer as relayed: it is only processed with a valid LD signature / FEP-8b32 proof; otherwise it is dropped. Objects of another host are dereferenced from their origin (`non_matching_uri_hosts?`, `permitted_origin`).
- Key change: on a failed verification the key/actor is re-fetched once (Stoplight circuit breaker per source IP), then the request is refused (401). A missing key is **never** processed unverified (the key is fetched in the request).
- Body: `Content-Length` > 1 MB -> 413; JSON nesting limit of the parser 100 (upstream), JSON-LD node budget 1000; unsupported JSON-LD keywords rejected.
- Non-public objects: `statuses_controller` etc. need a signed request of an authorised actor, otherwise 404 (upstream specs `spec/requests/statuses_spec.rb`; unchanged).

Differences to 5a that are **not patched** (all upstream-compatible, would break federation or are better done at the proxy; listed for the lead / stage R8):
1. `host` is only required for GET, not for POST (peers such as older Pleroma/Misskey versions do not always sign it). Replay protection for POST = Digest + 5 min window. Pinned by a spec ("documents: ..."); if the lead wants 5a.1 literally, patch `verify_signature_strength!` and expect some peers to fail - **unsicher**.
2. No check of the request `Content-Type` on the inbox (body is parsed as JSON anyway). Optional nginx rule.
3. No per-host/per-IP rate limit on the inbox in Rack::Attack (upstream relies on the reverse proxy). Recommendation for the root script: nginx `limit_req` on `/inbox` and `/users/*/inbox`.
4. JSON depth 100 instead of 32 (parser limit; the 1 MB body and the node budget bound the work).

## 4. Media and uploads (plan 5a.5, 5a.6) - pinned by `media_hardening_spec.rb`

- Allowed: JPEG, PNG, GIF, WebP images (HEIC/AVIF are disabled upstream), **no SVG** (type validated with `file`/spoof detector; an SVG sent as `image/png` is refused); videos mp4/webm/mov/ogg, audio list. Video is **not** switched off in code (plan question 6: first version images only) - the UI decision belongs to R3/R4; size limits image 16 MB, video 99 MB.
- Pixel bombs: dimensions read from the header (FastImage) **before** decoding: images > 7680x4320 (33.2 MP, below the 40 MP of 5a.6) and GIFs > 1280x720 are refused; the stored original is scaled to max. 3840x2160. Videos: 3840x2160, 120 fps, 36000 frames.
- Metadata: local uploads are always re-encoded with libvips and all fields except the ICC profile are removed; a test JPEG with camera model, artist, software, time and GPS fields comes out **without** them. libvips still writes a neutral technical EXIF block (orientation, resolution, pixel size, colour space); that holds no personal data. Videos: `-map_metadata -1`.
- No open proxy: remote media is downloaded through the guard into local storage (`/media_proxy/:id` works by database id, rate limit 30 per 10 min and IP). Static file headers: `X-Content-Type-Options: nosniff`, `Content-Security-Policy: default-src 'none'; form-action 'none'` - **patched: `; sandbox` added** (`lib/mastodon/middleware/public_file_server.rb`, upstream spec adjusted). For production nginx add the same header for `/system/` (R8; `dist/nginx.conf` has the CSP and nosniff lines).
- Files are stored under random names (`obfuscate_file_name`), outside the code path, served from `public/system` or object storage (US S3 stays off, `docs/us-integrations.md`).
- ImageMagick is not used for processing (vips); `policy.xml` is not needed unless `convert` is used by something else - **unsicher**: not checked on the server.
- Upload rate: the API throttle `throttle_api_media` was 30 uploads per 30 min and account, which is only 3 posts with 10 images. **Patched to 100** (`config/initializers/rack_attack.rb`).

## 5. 10 images per post

`Status::MEDIA_ATTACHMENTS_LIMIT` 4 -> 10 (one constant, used by `PostStatusService`, `UpdateStatusService`, `Status#ordered_media_attachments`, `StatusEdit`, `ActivityPub::Activity::Create`,
`ProcessStatusUpdateService`, both instance serializers `max_media_attachments`). Web UI: fallback `?? 4` -> `?? 10` in `compose.js` and `footer.tsx` (the value normally comes from the instance API); `media_gallery.jsx`:
layout for more than 4 images (two columns, rows as needed) as a stop-gap until stage R3 replaces the gallery with the grid. Error text en/de ("... more than 10 files"); other locales still say 4 (Crowdin; cosmetic).
Remote servers (stock Mastodon) show at most 4 of our images; remote posts with up to 10 images are now accepted from other servers.

## 6. `AUTHORIZED_FETCH` recommendation

Upstream default (nothing set): mode `actors` - actor documents need a signed GET, statuses are public. Non-public objects are always signature-gated (section 3).
**Recommendation: production sets `AUTHORIZED_FETCH=true` (mode `all`) in `/etc/ghostnode/ghostsozials.env` (stage R8), the code default stays unchanged.** Reasons: blocked or suspended servers cannot read even public
posts; consistent with 5a.3/5a.4 (every fetch is attributable); no change of federation write path. Costs: unsigned readers (crawlers, simple scripts, the website's own ActivityPub client) get 401 and public JSON responses
are cached per signature (`Vary: Signature`). **The website's own ActivityPub client (stage R6b) and GhostNode tools that read GhostSocials JSON must sign their GETs** - then nothing else changes. Alternative if that is not wanted: keep `actors`.

## 7. Open points for the lead (not decided here)

- Opus review needed for: `PrivateAddressCheck` ranges, backfill signing change, username case change, `sandbox` header, throttle value.
- 5a.1 POST `host` rule (section 3, item 1).
- ImageMagick `policy.xml` / delegates on the server (4.).
- Inbox rate limit and Content-Type rule in the nginx template (R8).

## 8. Opus review (2026-12-20) - decisions and follow-ups

Review of `work/r2` against `work/r0`. Fixed in small commits on the branch:
- SSO name: the suffix (`_1`, `_2`, ...) could push a 30-character GhostID name over `Account::USERNAME_LENGTH_LIMIT`, so the sign-in failed
  with `RecordInvalid`; the base is now shortened so name + suffix stay within 30. The lookup uses the same scope as `UniqueUsernameValidator`
  (`with_username` + `with_domain(nil)`). New specs pin that a name collision **never** signs into the existing local account (identity stays bound to
  `sub`, reattach by e-mail stays off: same name and e-mail -> refused, not merged).
- SSRF spec: the two new prefixes `2001:2::/48`, `100:0:0:1::/64` are now tested, plus public neighbours (`2001:3::1`, `2001:4860:4860::8888`, `2a01:4f8::1`).
- Error text "more than 10 files" also in `fr`, `ja` and `en-GB` (target languages de/en/fr/ja).

Checked and fine:
- Limit 10: every Ruby use goes through `Status::MEDIA_ATTACHMENTS_LIMIT` (post/update services, `ordered_media_attachments`, `StatusEdit`, incoming
  `Create` and `Update`, both instance serializers v1/v2). No other hard-coded 4 in validators, polls, scheduled posts, mailers or views
  (they iterate all attachments). Web UI only had the two fallbacks and the gallery layout. Uploads in the compose form are a vertical list.
- IANA: `5f00::/16` (RFC 9602, SRv6 SIDs, not globally reachable), `2001:2::/48` (RFC 5180), `100:0:0:1::/64` (RFC 9780), `fec0::/10` and `::ffff:0:0:0/96`
  are all outside global unicast `2000::/3` or explicitly non-global - nothing reachable is blocked by mistake.
- Backfill with the instance actor: only **public** `Create` items are imported anyway, so nothing is lost that the follower key would have added.
  Servers that serve an outbox only to followers (followers-only threads, user-scoped authorized fetch) now return less or nothing - the backfill then
  imports nothing (fail-safe, no error); a user key is never used for a fetch the user did not trigger.
- `sandbox` CSP: only affects documents opened directly (top-level navigation to a `/system` URL); `<img>`, `<video>`, `<audio>` and `fetch` subresources
  ignore the response CSP, so display in the web UI and apps is unchanged.
- Throttle 100 uploads / 30 min / account: 10 full posts per half hour, only for signed-in GhostID users; unattached uploads are removed by the vacuum job.

Decisions (lead may overrule):
- **POST `host`:** keep upstream (not required). Stock peers sign it anyway; the residual risk is replaying a correctly signed delivery to another server
  within 5 minutes, which only delivers what the actor already sent. Update plan 5a.1 accordingly.
- **JSON depth:** keep 100 (`JSON.parse` default in `body_to_json`). The 1 MB body and the JSON-LD node budget bound the work; a 32 limit would need a patch of
  an upstream helper used by all JSON input. Update plan 5a.2 accordingly.
- **Video in V1:** recommendation: **keep video** in the code and the compose form. The running Mastodon instance already allows video for current users;
  removing it would take away an existing feature. "V1 = text + up to 10 images" applies to the new photo features (grid, albums, discover grid show images only).
  Needs the owner's confirmation.

Follow-ups (not in R2):
- Translations: the other upstream locales still say "4"; proposal for R3/i18n: interpolate `%{limit}` in `too_many` for de/en/fr/ja only.
- Interop: stock Mastodon peers show only the first 4 of our images; show a hint in the compose form (R3). Incoming remote posts may now carry up to 10 media
  downloads instead of 4.
- Server (R8): nginx must send `sandbox` for `/system/` too; ML-DSA-44 signatures need OpenSSL >= 3.5 (the test container has 3.0.13: the 3 ML-DSA specs fail
  on `work/r0` as well - environment, not R2); production with older OpenSSL refuses such signatures (fail closed).
- Tests: parallel spec runs share Redis `127.0.0.1:6379` and `spec/rails_helper.rb` deletes all keys between examples -> `spec/ghostnode/backfill_spec.rb`
  is flaky when another worktree runs at the same time. Run with an own `GS_REDIS_PORT` per worktree (all green that way).
- Option for later: treat every IPv6 address outside `2000::/3` (except the explicit exceptions) as private, instead of listing reserved ranges one by one.
