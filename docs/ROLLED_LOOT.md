# Rolled loot and individual inventory — implementation draft

This branch preserves all existing template IDs, six race equipment slots and four black-market slots. The 30 race families now use simple names, with rarity displayed separately. No new slots or affixes are introduced until balance and physics are validated.

- Each valid solo or host-confirmed online race award generates an item with a deterministic versioned seed. Each existing stat independently rolls 80–120% of its template value, including signed trade-offs and absolute cooldowns. Physics clamps remain in force. Rarity odds, gates, and targeted pools are unchanged. These are provisional ranges, not approved final balance values.
- Inventory entries retain their UID and template ID. Old saves, black-market purchases and manually created legacy entries remain fixed-stat; malformed seeds fall back to fixed values. Rolled stats reproduce from the seed and current catalog baseline, so deliberate future baseline rebalancing affects existing rolls. This is not tamper-proof server-side storage.
- The quick-upgrade picker defaults to owned inventory, displays individual copies, supports a catalog view, compares the selected copy and sells only that exact eligible spare. Card finish tint is cosmetic and stable. The existing 2,500 item capacity, cross-car ownership, rarity restrictions and rollback paths are retained.
- Online rewards use the same item resolver; existing live online equip restrictions and split-screen career limitations are unchanged. Full multiplayer equipment synchronization is not part of this branch and must be completed before calling the feature parity-complete.
- Not yet implemented: new equipment slots, unique effects, crafting, recalibration, gear score, contract loot and garage facilities. Existing career and vehicle XP remain unchanged.

Validation: code review and catalog consistency checks only at authoring time; run the Godot 4.6.3 CI and actual solo and multiplayer playtests before merging.
