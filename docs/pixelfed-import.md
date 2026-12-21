# GhostPictures (Pixelfed) -> GhostSocials (stage R6a)

Own code (`app/lib/ghostnode/pixelfed_import/*`, `lib/tasks/ghostnode_import.rake`). Pixelfed v0.15.2 was read for orientation only.
GhostStrip (the separate 18+ Pixelfed instance) is never read, imported or moved; nothing 18+ is imported and the 18+ mark is never set here.

## Configuration (environment, `/etc/ghostnode/ghostsozials.env`; no secret in code or argument list)

| Variable | Meaning |
| --- | --- |
| `GHOSTNODE_PIXELFED_DB_NAME` | database of GhostPictures (`pixelfed`); names containing `darkroom`, `strip`, `nsfw` or `18` are refused |
| `GHOSTNODE_PIXELFED_DB_USER`, `_PASSWORD` | a read-only MariaDB account (`GRANT SELECT` only; the import refuses an account that can write or pass on rights) |
| `GHOSTNODE_PIXELFED_DB_SOCKET` / `_HOST`, `_PORT`, `_SSL=1` | unix socket (default `/run/mysqld/mysqld.sock`) or TCP; hosts/sockets with `darkroom`, `strip`, `nsfw` (hosts also `18`) are refused |
| `GHOSTNODE_PIXELFED_MEDIA_ROOT` | Pixelfed `storage/app` (the `media_path` of a row is relative to it; symlinks out of it are refused; the root is checked by name AND real path) |
| `GHOSTNODE_PIXELFED_HOST` | host name of GhostPictures (`pixel.<domain>`), needed for the Move alias; a host of the 18+ instance is refused |
| `GHOSTNODE_PIXELFED_DB_BIN` | optional: `mariadb`/`mysql` or an absolute path to one of them (started with `--no-defaults`, no option file is read) |

## Commands

```
bin/rails ghostnode:import:pixelfed                  dry run: counts and conflicts, writes nothing (default)
bin/rails 'ghostnode:import:pixelfed[run]'           real run; repeatable and resumable; ONLY_SUB=<GhostID> for one person;
                                                     ALLOW_MISSING_MEDIA=1 imports a post without its missing pictures
bin/rails ghostnode:import:pixelfed_status           mapped rows and the last run
bin/rails ghostnode:import:pixelfed_aliases          list the Pixelfed actors in alsoKnownAs of the mapped accounts (DRY_RUN=1: count only)
bin/rails 'ghostnode:import:pixelfed_aliases[remove]'
bin/rails 'ghostnode:import:pixelfed_redirects[/path/redirects.tsv]'   old GhostPictures path <TAB> new address
```

## What the import does

* Accounts are matched **only by GhostID** (`user_oidc_mappings.oidc_id` = GhostID sign-in of the GhostSocials account), never by name.
  No GhostSocials account yet = "pending"; the next run picks the person up after the first sign-in. Same name for another person: the Mastodon name stays.
* Posts become local **archive posts** with original date (the id sorts at that date), visibility, sensitive flag, content warning and alt text.
  They are created without any service: no distribution, fan-out, delivery, notification, webhook, FASP announcement or mention processing. Replies,
  boosts, stories and direct posts are not imported as posts. Archived, draft and unknown-visibility posts (only the author sees them in Pixelfed)
  are not imported. A private Pixelfed profile keeps all its posts and albums followers-only and locks the GhostSocials account (an account is
  only ever locked, never unlocked). The Pixelfed admin flags of a profile stay: "unlisted" makes public posts unlisted, "cw" makes all posts sensitive.
* Archive posts never appear in the Discover grid; profile and albums show them.
* Pictures go through the normal upload model (metadata removed), never a raw copy. Collections become albums. Follows between two mapped accounts become
  follows. Two-person direct conversations between two mapped accounts become direct posts (only the two people see them, shown as read; skipped when one blocked the other).
* `ghost_import_map` makes it repeatable (no duplicates) and resumable; `ghost_import_runs` and the log hold numbers and codes only.
* Nothing in Pixelfed is changed or deleted. Not imported: likes, bookmarks, stories, group conversations, conversations with remote people, hashtag links.

## Move of the Pixelfed actors

1. Import (real run), then `ghostnode:import:pixelfed_aliases`: the GhostSocials account lists `https://<pixel host>/users/<name>` in alsoKnownAs.
   The same can be done by a signed website call `account.alias` with that address (only accepted for the account the import mapped to exactly that actor).
2. The `Move` is sent by Pixelfed (its own account migration, see below), staggered by account (at most 50 accounts per hour).
3. GhostPictures stays online read-only for at least 12 months (actor documents with `movedTo`, old links); old paths are redirected with the redirect list.
