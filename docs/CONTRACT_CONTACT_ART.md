# Contract contact character art

The contract contact is a realistic overhead character matching the
Underground Meetup spectator art. The original artwork was generated for
Streetbound from the team's own existing spectator art as a style reference;
no external game assets, logos or real-person references were used. The
approved lossless, tightly cropped 256 x 227 RGBA WebP is
`assets/environment/characters/Contract Contact.webp`.
SHA-256: `bb813f348d1fb7417acebe4b800114a7ac8593a4be8ffec85348da7d28da5529`.

Runtime rendering uses its native aspect and a 0.65 m wide footprint. A
small style-colored grounded ring and separate existing amber interaction
beacon preserve readability. The character is not a collider. Native editor
detail view displays the same artwork centered at the authored coordinates;
overview retains its original marker. Browser editor uses a centered
thumbnail at detail zoom and falls back to the original marker until loaded.
No marker schema, coordinates, grade selection, contracts, rewards, saves,
maps or collider rules were modified.

Verification on Godot 4.6.3 Windows, in isolated application-data directories:
- 51 stacked-meet fixture checks passed, including real texture alpha and
  dimensions, exact scale, one visible contact at each grade, correct draw
  order and actual interaction prompt and contract board.
- 57 non-headless checks passed, including actual GPU captures at surface and
  underground on the disposable fixture at overview and detail zoom.
- 87 native editor interaction checks passed, including grade-specific
  overlapping marker selection.
- 284 browser renderer, editor and schema tests passed, including original
  contact art rendered once only on selected grade; 12 map-catalog and 7
  project-catalog tests passed.
