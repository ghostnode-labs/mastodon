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

## Build & run

The image is built on the GhostNode server itself (no external registry):
`ghostnode mastodon quelle ghostnode` (switch) · `ghostnode mastodon quelle original` (back to upstream).
