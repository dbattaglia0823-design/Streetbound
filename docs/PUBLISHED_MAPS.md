# Playable map catalog and publication

Testing Map remains the active/default publication. Its source and compiled
archive are immutable, content-addressed files; the active pointer and their
hashes were not changed during catalog cleanup or road geometry repair.
Historical revisions of Testing Map remain available for rollback. The other catalog entries, [Haven Reach](HAVEN_REACH.md) and [Crown Harbor](CROWN_HARBOR.md), are separate production packages; neither is active.

## Authoring and play

- Open the native World Builder from a development game with F6. Its first
  selector item is the active PLAY world. Bundled maps from the validated
  catalog can be opened as independent editable local copies. Local drafts
  are never overwritten automatically.
- Use F6 Test Drive to validate the selected draft without earning or spending
  career progress. Save the draft, then explicitly Build Game World to make
  that exact author's latest source into a compiled playable publication.
- Activate bundled PLAY map selects a verified existing package without
  rebaking the source. Restore Testing Map selects the original exact default
  package. The prior active pointer is backed up in either case.
- The local web editor reads the active pointer, immutable source and archive.
  Only an authorized same-origin POST can publish a new revision; stale SHA,
  invalid data and missing artwork reject before the active pointer changes.

The current catalog is `worlds/map-catalog.json`. Each descriptor points to
an existing immutable `world-<hash>.world.json` and matching
`source-<hash>.world.json`, with exact source checksum. The active descriptor
is `worlds/active-world.json`. Never use a draft as a world archive.

## CLI (source project)

```sh
python3 tools/publish_custom_world.py --project . --source /path/to/map.world.json --backup-dir /path/to/backups
python3 tools/publish_custom_world.py --project . --select <catalog-source-id> --backup-dir /path/to/backups
python3 tools/publish_custom_world.py --project . --restore --backup-dir /path/to/backups
```

The commands modify the active pointer only on explicit success and never
modify an existing immutable package. For multiplayer, share the same game
build and exact active archive hash with every participant. Sources, prior
publications and career saves are not erased during switching.

### Windows checkout integrity

Published source snapshots and baked map archives bind their exact raw bytes
to SHA-256. Git must not convert their line endings, even when Windows Git is
configured with `core.autocrlf=true`. The repository's `.gitattributes`
protects these immutable files, editable source copies, and selectors.
The map checkout regression simulates Windows checkout and verifies all
bundled maps' exact file hashes. If a pre-fix checkout cannot list a bundled
map, protect any local edits first, then restore only affected tracked map
files from the matching Git revision with the new attributes in effect.
Never overwrite a personal Map Builder draft or disable checksum validation.
