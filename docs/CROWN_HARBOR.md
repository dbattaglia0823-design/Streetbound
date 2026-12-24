# Crown Harbor

Crown Harbor is a separate bundled World Builder map based on the approved city-and-coast concept, not a rendered concept pasted into a terrain layer. Size: **4,200 × 3,000 metres**. The editable source is `map-editor/maps/crown-harbor.world.json`; its catalog identity is `crown-harbor.world.json`. Testing Map remains the active PLAY world; Haven Reach and all player drafts remain unchanged. Open Crown Harbor as an independent draft through the native World Builder catalog, or explicitly activate the verified bundled package.

## City and places

A connected west/central city extends through 60 urban blocks from north boulevard to dock boulevard, with actual 12 m ordinary public streets, wider four-lane arterials, narrow service alleys and a curved western expressway. Its downtown uses original intrinsic-proportion skyscrapers, larger offices, long fitted attached storefront rows and real shared sidewalk strips. Mixed-use side streets have larger freestanding storefronts/apartments rather than repeating identical rows. Residential garden districts have original consistently scaled homes close to the street, individual entry paths and private driveways. Five dedicated parks keep their green parcels clear of all buildings and parking. In the commercial grid, 51 landscaped courtyard green parcels span about 416,094 m² across 26 blocks, retaining generous paved central aisles and all previously approved street, parking, building and pedestrian geometry. Existing shade trees and planters remain; no extra scenery was added.

Every one of 22 named built commercial/career sites has adjacent actual marked parking, a real curb-relative approach and its own clear pedestrian link. These include the default free garage, two dealerships, purchased garages, fuel, market/port contacts and the two convenience, pawn, jewelry, bank and warehouse targets. Seven robbery properties use existing native game contract/minigame rules. The ordinary local courier and convenience route connects Market Dispatch (855,1141), Royal Convenience (1380,1141) and Crown Freight Dispatch (1860,1141) through the same city boulevard. The existing save and game economy/progression logic is unchanged.

## Northern drives and motorsport

The mountain pass has broad hairpins, real slopes and exposed granite scenery, a genuine two-portal grade-separated tunnel, and an at-grade return to North Boulevard. The covered bore is layer −1; the east and west approaches have explicit collinear grade transitions, not decorative tunnel sprites or hidden teleports. The forest has a native dirt rally course, connected asphalt entry/staging and a gravel forestry spur. Motorsport Park has its independent tarmac Grand Prix loop, actual paddock/pit return lane, a separate 402 m quarter-mile with side-by-side grid and braking area/return road, and a freestyle drift arena. Each of the six north approach endpoints connects to the real global arterial.

## Coast and working harbor

Crown Ocean Drive follows the diagonal shoreline, with linked resort neighborhoods, real beachfront/promenade and a marina of original-style moored yachts and docks on the water. The industrial south has genuine working quays, warehouse lots, organized cargo rows, port crane landmarks, and a separate open container freestyle area. Its actual connected unmarked scoring route is below continuous asphalt artwork; no visible formal race track is painted across the freestyle surface. Legitimate cargo is confined to the working harbor and authored drift area.

All six new original-style artworks are placed in the actual world: Cliff Ridge, Cliff Outcrop, Pit Garages, Marina Yacht, Waterfront Pavilion and Quayside Crane. Sidecars use their real original-proportion metre dimensions and appropriate collision metadata. Original shared building sprites use the existing approved canonical world sizes, no stretched or random per-instance scale. There are 11 authored playable races: city, freight, coast, western scenic timed run, harbor drift, mountain pass, tunnel sprint, forest rally, Grand Prix, quarter-mile drag, and motorsport drift.

## Package and structural validation

The exact immutable bundled candidate is `a630942de573322b7b1c` (source SHA-256 `14177732716a87e300c39b980e7762ba5356e8eeb62131088cc1bda8ed299aaa`). Source contains 71 authored roads, 172 terrain regions, 6,786 props, 38 markers, 11 races, 109 marked parking lots and 2,115 precisely fitted touching storefront side seams. All 22 named commercial sites have adjacent parking and pedestrian links. Native game does not infer a route from scenery: the actual bake has one connected road component, 352 chunks, a peak of 113 props and 174 road segments per cell, and zero compiler audit errors or warnings. Archive size is 5,777,258 bytes. Subtracting only the 51 new lawn regions reproduces the prior source bytes exactly (SHA-256 `1147f4515c9e32f300deb3b5416ac5bf158f8733184b9b3fc596ef92c6ba14c0`); all roads, objects, paths, lots, markers, races and prior terrain are unchanged. Source tests independently verify the new nonsolid lawns exclude other structures, all road edges, parking throats and walking paths. Shared paths and selective scenery placement deliberately keep peak cell complexity below the existing Haven Reach candidate despite the larger overall world.

The eastern mountain portal's surface road starts with a 50 m straight recovery followed by a smooth broad turn, and the deterministic scenery clearance is evaluated against this updated actual road geometry. This preserves a continuous underground-to-surface route instead of an immediate corner at the grade transition.

## Authoring and immutable release

`tools/build_crown_harbor.py` composes deterministic original geometry, parks, commerce, waterfront and port. `tools/crown_harbor_north.py` composes northern districts. The authoring pipeline uses the existing source format, actual project-art catalog, grade-aware source roads and full-size native lot geometry. Canonical attached storefronts use measured opaque art sidewall bounds; exact pair seams touch while each row receives a continuous pedestrian ribbon, minimizing redundant props/draws. No edits to the driving physics or core economy were required.

```sh
python3 -B tools/build_crown_harbor.py --output /tmp/crown-harbor.world.json
python3 -B tests/crown_harbor_north_test.py -v
python3 -B tests/crown_harbor_map_test.py -v
```

`publish_custom_world.prepare` compiles the exact source without activation. Verify its immutable source/archive SHA, structural audit and native actual editor/gameplay tests before release. Do not invoke the normal publish/activate command merely to add this candidate to the catalog. The separate Crown Harbor timed-event policy explicitly opts in two verified street sprints (Coastal Sprint and Harbor Sprint) and all seven validated robbery locations at Market Dispatch. Existing high-heat, short-window bonus, host-authoritative claim/escape/receipt and reward rules remain in effect; the separate map-specific token namespace and shared account-slot limit prevent cross-map claims and double farming. Royal Exchange is available as an ordinary race, not a high-heat race. Testing Map timed events remain disabled; Haven's existing configuration is unchanged.
