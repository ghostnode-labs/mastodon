<!-- SPDX-License-Identifier: AGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: 2026 GhostNode Labs -->

# Local load test, stage R9

Script: `tools/ghostnode_loadtest.rb` (own code). Only for the **test environment** (it aborts unless `RAILS_ENV=test`); it seeds rows in a
transaction that is rolled back at the end. Never run it against a real server or real data.

```
cd <ghostsozials> && bash tools/test-env.sh <checkout> shell bundle exec rails runner tools/ghostnode_loadtest.rb
# knobs: GN_LOAD_STATUSES (default 10000), GN_LOAD_RUNS (default 15), GN_LOAD_SHOW_QUERIES=1 (query shapes), GN_LOAD_TRACE=1, GN_LOAD_DEBUG=1
```

It measures Discover (`Ghostnode::PhotoFeed`, `GET /api/v1/ghost_photos`), the album endpoint, the adult view default scope
(`Ghostnode::AdultView`, `adult_mark`) and the private media gate cache (`Ghostnode::PrivateMedia.gate_open?`), prints `EXPLAIN ANALYZE`
and counts SQL queries for 10 vs 40 items (N+1 check). Exit status 1 on an N+1 or when the gate cache does not hold.

Result of the run (PostgreSQL, test machine, median):

| Path | 10,000 posts | 200,000 posts |
| --- | --- | --- |
| Discover query, limit 24 | 1.1 ms (plan 0.1 ms, index scan on the primary key) | 1.4 ms (plan 0.6 ms) |
| Discover query, deep page | 1.3 ms | 2.8 ms |
| Discover API incl. serializer, 10 / 40 posts | 12 queries, 63 / 160 ms | 12 queries, 63 / 170 ms |
| Album statuses API, 10 / 40 posts | 16 queries, 76 / 214 ms | same |
| Adult view (closed viewer vs unrestricted), newest 40 | 0.84 / 0.85 ms | 0.38 / 0.35 ms |
| `marked_status?` lookup (private media) | 1.1 ms | 0.6 ms |
| Gate cache, 2000 checks | 1 gate call (instead of 2000) | same |

Found and fixed: both endpoints asked for the account of every media attachment once per post (`MediaAttachment#on_hold?`) and the album
endpoint did not preload at all (Discover 22 -> 12 queries for 10 posts, 31 -> 12 for 40; album 70 -> 16 for 10 posts, 251 -> 16 for 40).
Now one query per association (`Ghostnode::Photos.preload_media_accounts`, `preload_collection`); guarded by
`spec/ghostnode/photo_queries_spec.rb`. No missing index found (all plans use `statuses_pkey`, `index_media_attachments_on_status_id`,
`index_ghost_import_map_on_source_and_kind_and_target_id`), so no migration. The remaining time of a request is the serializer (about 3-4 ms
per post without cache), not the database.
