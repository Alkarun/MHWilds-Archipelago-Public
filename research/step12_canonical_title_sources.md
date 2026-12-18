# Step 12B canonical quest title sources

Archipelago location identity is keyed by the stable Wilds Mission ID. Display names are canonical English names stored in `ap_world/data/canonical_quest_titles.json`.

Source policy used for the 206-entry map:

- Base-game assignments and optional quests: English in-game names cross-checked against Kiranico's Wilds quest database and WildCustomQuest's Mission-ID catalog.
- Post-launch assignment/optional quests: current English quest lists/guides (Game8, Monster Hunter Wiki/MH Wilds Hub) matched to the runtime Mission ID by mission type, target set, rank/level and stage.
- Persistent event/challenge quests: current English permanent event schedule, matched one-for-one to the verified runtime type-6/type-7 catalog (60 + 10 = 70) by targets, rank/level and category.
- Arena quests: current English arena/challenge names matched by target and runtime mission type.

Important invariants:

- `quest_catalog.json` remains the authoritative runtime dump for Mission ID, mission type, stage, quest level and targets.
- `runtime_title` is never used for AP identity because it can contain French text, streamed Japanese text or unresolved `<REF>` / `<EMID>` tokens.
- `localized_title` exists for diagnostics only.
- `canonical_title` is the AP-facing name and must cover all 206 catalog IDs exactly.
- Numeric AP addresses remain `9_500_000 + Mission ID`; title changes do not change location IDs.
- Transient rotating online events remain outside the seedable catalog.

The contract tests reject missing/extra title IDs, duplicate canonical titles, unresolved REF/EMID tokens and Japanese/CJK characters in AP-facing canonical names.
