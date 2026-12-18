# Monster Hunter Wilds Archipelago — Development and reference

Archipelago integration for **Monster Hunter Wilds** using an Archipelago APWorld plus a REFramework Lua client.

Current development baseline:

- APWorld: `0.0.24`
- REFramework client: `0.0.106`
- Slot-data protocol: `14`

The core solo loop is runtime validated: Archipelago networking, durable quest checks, ReceivedItems, physical Wilds filler rewards, Low/High Rank goals, equipment rarity locks, native notifications, ItemSend feed and tracker/hints. DeathLink is live-multiplayer validated. Free-quest cross-map randomization is runtime validated. A two-player test confirms that Wilds propagates the host's randomized runtime donor to a joining guest; the client treats that guest path as host-authoritative and suppresses an AP check when the host's original logical Mission ID is unavailable.

## License

Original project code and documentation are available under the [MIT License](LICENSE), to the extent of the contributors' rights. Credit the project as **Alkarun and contributors** by retaining the copyright and license notices. Third-party dependencies, game data, trademarks and reference-derived material remain subject to their own rights and permissions; see [THIRD_PARTY.md](THIRD_PARTY.md).

## AI disclosure

This project was developed with extensive assistance from generative AI (ChatGPT), including drafting and revising Lua and Python code, build scripts, tests, technical research, debugging and documentation. AI-generated code is a substantial part of the project, not just autocomplete or proofreading.

The human maintainer, Alkarun, directs the design, makes release decisions and carries out live game testing, including two-PC validation. Automated tests and human gameplay testing were used to validate the release, but they do not guarantee that every generated line was independently audited or that the project is free of bugs. Please report issues with reproducible steps and relevant redacted logs.

## Quick start

1. Install REFramework for Monster Hunter Wilds.
2. Put a compatible `lua-apclientpp.dll` in the Monster Hunter Wilds game root.
3. Install the packaged `reframework/autorun` client files.
4. Install the matching `mhwilds.apworld` in Archipelago.
5. Generate a seed with your YAML.
6. Start the Archipelago room, launch Wilds, open REFramework -> `Monster Hunter Wilds Archipelago`, then enter Host / Slot / Password.

See [`docs/INSTALL.md`](docs/INSTALL.md) for the full installation, update and `archipelago.gg` hosting workflow.

**RC1 staging:** [RC1 candidate notes](docs/RELEASE_NOTES_RC1_DRAFT.md). Release files are a clean Lua client ZIP, matching APWorld, and (if the seed uses a non-off Bazaar) a separate matching static-Bazaar ZIP. **REFramework and lua-apclientpp.dll are external prerequisites**. Combat-Mantle AP unlock, activation and effects passed the RC1 solo test for all four combat Mantles (2026-12-17, tester report; OFF by default); **transition skips are retired/disabled** in this release, even when an old YAML sets them to true. Full findings are [archived](docs/TRANSITION_ARCHIVE.md).

## Build release artifacts

Build only the APWorld:

```powershell
python .\scripts\build_apworld.py
```

Build the clean client archive, versioned APWorld copy and SHA-256 file:

```powershell
python .\scripts\build_release.py
```

The release packager follows [`release_manifest.json`](release_manifest.json). Debug probes, research files, test YAMLs and legacy runtime guards are excluded from production packaging.

`lua-apclientpp.dll` is an external dependency and is not bundled by default. A local packager may explicitly provide it with `--lua-apclientpp <path>` only when redistribution is appropriate.

## Seed options

Example:

```yaml
Monster Hunter Wilds:
  progression_balancing: 50
  accessibility: items
  goal: high_rank
  free_quest_checks: true
  event_quest_checks: false
  arena_quest_checks: false
  quest_randomizer: false
  death_link: false
  mantle_items: false
  bazaar_items: off
  zenny_only_crafting: false
  streamlined_transitions: false
  quest_unlock_items: rank
```

Implemented options:

| Option | Behavior |
| --- | --- |
| `goal` | Low Rank or High Rank goal. High Rank goal is Q686. |
| `free_quest_checks` | Adds stable Free Quest locations. |
| `event_quest_checks` | Adds the 60 normal persistent Event Quest locations. |
| `arena_quest_checks` | Adds the 4 Arena locations. |
| `quest_randomizer` | One switch: Free↔Free and Event↔Event, with cross-map donors. Main/Challenge/Arena stay vanilla. Default OFF. |
| `death_link` | Share local carts/quest failures and receive remote carts through Archipelago DeathLink. Default OFF. |
| `mantle_items` | Adds Rocksteady/Mending (and Evasion/Corrupted for High Rank) as useful AP items. Vanilla story/Gemma ownership stays intact; AP gates activation. Default OFF. |
| `bazaar_items` | `off` (default) or `on`: expanded safe shop without monster hunt materials or certificates. Old enabled names/numbers map to ON. |
| `zenny_only_crafting` | Keeps Smithy zenny costs and vanilla unlock gates, but makes recipe material quantities zero at runtime. AP rarity guards still apply. Default OFF. |
| `streamlined_transitions` | **Retired compatibility setting; has no effect in client v0.0.106+.** Retained for old APWorld 0.0.24 seeds/YAML, default OFF. Do not enable for this release. |
| `quest_unlock_items` | `off`, `category`, `rank`, or `per_quest`. Category uses one Free/Event permit; rank uses progressive Free/Event permits where N copies unlock Rank N; per-quest creates one permit for each enabled Free/Event quest. Default OFF. |

Main quest checks are always part of the seed.
Main/story quests ignore AP equipment rarity gates so automatic story starts cannot loop on an over-cap loadout.

Quest permits are real Archipelago progression items placed in the item pool.
They have no physical Wilds inventory effect. In `rank` and `per_quest`
modes, the required permit is tied to the logical selected quest; a randomized
runtime donor does not change which permit or AP location belongs to the check.

Python/APWorld changes require rebuilding/reinstalling the `.apworld` and generating a **new seed**. Client-only Lua changes do not require a new seed unless release notes explicitly say otherwise.

## Quest catalog and checks

Verified runtime catalog: **206 quests**.

- 37 Main
- 95 Free
- 60 normal Event
- 10 Challenge (preset equipment / ranked time)
- 4 Arena

The Archipelago location catalog contains at most **196 quest checks**: the 10
Challenge/type-7 quests are kept only for runtime classification and fixed-loadout
handling and are **never locations/checks**, whether Wilds exposes them permanently
or through a schedule. Archipelago-facing quest names use canonical English titles
keyed by Wilds Mission ID.

Location addresses are stable:

```text
9_500_000 + Wilds Mission ID
```

A quest check is sent only after a successful real quest clear. FAIL and ABORT do not check the location. Pending checks are journaled locally so reconnect/restart can recover safely.

## Equipment progression

R1 is available from the start. Progressive Weapon Rarity and Progressive Armor Rarity raise the usable rarity cap. Low Rank seeds always contain progression through R4; R3/R4 are optional extra power rather than requirements for the Low Rank goal. High Rank seeds progress through R8.

Validated policy:

- Weapon equip confirmation is blocked when the candidate exceeds the AP cap. Client 0.0.106 also fails closed for unresolved, changed, or stale weapon selections while AP is armed: a stale hover can no longer silently bypass the rarity cap. If a legal selection has been idle for over 30 seconds, move the cursor away and back before confirming.
- Armor rarity uses Wilds' native `EquipUtil.getRare(ArmorData.cData)` path.
- Talismans are unrestricted: Progressive Armor Rarity gates only the five armor pieces, never talismans (equip, menu close and quest join). Older 0.0.24 seeds remain compatible; no new seed is required for this client-only policy correction.
- Quest acceptance is the final normal-loadout validation.
- Arena mission type 8 is exempt because Wilds replaces player equipment internally.
- Applying saved equipment sets is blocked while connected because saved sets bypass individual equip confirmation hooks.
- Disconnected vanilla behavior is left untouched.

The project blocks use rather than deleting or downgrading vanilla equipment.

**New AP room with the same seed:** creating a new server room using the same `.archipelago` seed does not reset the local `seed::slot` item/check journals. If the new room has fewer ReceivedItems than the local history, the client logs `ITEM_HISTORY_SHORTER_THAN_LOCAL` and shows a visible in-game warning, without wiping the journal or re-granting physical loot. The check is heuristic: a partial server replay can also look shorter; the client cannot safely identify a different room from the AP RoomInfo seed alone. To perform a genuine reset, generate a new seed (or deliberately back up and reset the two local AP journals, taking care not to confuse existing physical inventory with new-room rewards). A new seed is **not** needed for a normal client update. For an intentional new room with the same seed, close Wilds and run `.\scripts\reset_ap_new_room_state.cmd` to **preview** the local key, then rerun with `-Apply` to back up and clear only the selected `seed::slot` journals. Player 2 ZIPs include `RESET_AP_NEW_ROOM.cmd` (preview) and `RESET_AP_NEW_ROOM.cmd -Apply` (actual reset). This leaves the in-game inventory unchanged, so physical rewards may be additive on replay. Never reset the journals for an ordinary reconnect.

### Smithy rarity guard

While connected to a compatible AP slot, the Smithy refuses weapon forge/upgrade transactions and armor forge transactions whose target rarity is above the current AP rarity cap. Wilds armor has no equivalent smithy upgrade path, so validated armor crafting closes that route. This also closes the weapon path where upgrading an already-equipped weapon silently leaves the upgraded version equipped without a normal equip-confirmation dialog. Unknown candidate rarity fails open; legal recipes are unchanged.

## Physical filler rewards

The old Supply Cache placeholder is removed. Current physical rewards include:

- Zenny Pack
- Potions Pack
- Trap Pack
- Sphere+ Pack
- Buff Pack (attack/defense buffs: 2 Mega Demondrugs / Mega Demon Drugs + 2 Mega Armorskins + seeds; available immediately at any rank)
- Heavy Sphere Pack (available immediately at any rank)
- Meal Voucher Pack
- Hunter Points Pack

Physical save mutations use validated Wilds APIs and are journaled separately from logical Archipelago progression.

Buff Pack and Heavy Sphere Pack are delivered immediately when received; neither is deferred by hunter/equipment rank.


## Mantles

With `mantle_items: true`, combat Mantles become useful Archipelago items:

- Rocksteady Mantle
- Mending Mantle
- Evasion Mantle (High Rank seeds)
- Corrupted Mantle (High Rank seeds)

The current client does not write Wilds story-save flags for AP Mantles. Live testing proved that StoryPackageFlag 617/620 can be set successfully while the combat-Mantle row still remains absent. The client now resolves the exact live `VariousDataManager -> _EquipDatas -> _HunterActiveSkillData` table and changes only the received Mantle row's serialized `_StoryFlag` to `INVALID`, then reruns `HunterActiveSkillData.onLoad()`. This lets the normal Change Equipment ActiveSkill list see the AP-owned Mantle without granting unrelated vanilla story rewards. The AP equip/use guard remains active on `startASkill`, `startASkillAction`, `startASkillEffectiveTimer` and the `updateMain` safety net; Ghillie stays vanilla and fixed-loadout Main/Challenge/Arena contexts remain exempt.

## Bazaar

`bazaar_items` must be applied through the boot-loaded `ItemShopData.user.3` layer. Live TDB81 testing proved why: late Lua mutations can grow the manager table and even the final GUI item list while the already-built shop controls still display the old stock.

The repository now contains an independent, source-only generator for the exact Wilds v1.041 / TDB81 `ItemShopData` USR/RSZ shape:

```text
scripts/generate_bazaar_shop.py
scripts/data/bazaar_shop_catalog.json
```

The generator builds one AP variant without bundling any third-party `.user.3` asset:

- `on` -> 292 rows
- `off` -> vanilla shop (no generated asset)

The 676-row previous AP everything catalog is the reference. ON excludes 383 reviewed hunt-material/reward IDs and Monstie Egg (838, already blacklisted in Lua), preserves all 26 vanilla IDs, and retains the existing 18 quest-supply exclusions. Old variants are kept internally only to recognize and safely replace/remove their installed files. Old enabled YAML values and slot-data modes 1–4 map to ON; no new seed is needed solely for this migration. Close Wilds and replace the old AP asset before starting the game.

`update_local_dev.cmd` enables `-GenerateBazaarStatic`. It reads `MHWildsAP_bazaar_bootstrap.json` and creates or validates `natives\STM\GameDesign\Facility\ItemShopData.user.3` before Wilds starts. An already matching file is left untouched, while an unrecognized conflicting file is never overwritten implicitly.

REFramework's `LooseFileLoader_Enabled=true` is still required before game startup. The runtime Bazaar module detects the boot-loaded static table and leaves it untouched; the old live-array/list mutation path remains diagnostic/fail-open only. In `off`, the serialized vanilla table is 26 rows, while the actually visible buy list remains governed by vanilla story gates (13 visible on the validated test save); AP injects nothing.

Shop Tweaks v1.11 remains credited as the behavioral reference for category semantics, blacklist decisions and the discovery that this shop must be modified at the static UserData layer. AP intentionally filters quest supplies, hunt materials and the unsafe egg as described above. Its binary assets are not distributed by this repository.


## Zenny-only Smithy crafting

With `zenny_only_crafting: true`, the client patches only the live Smithy recipe
`_ItemNum` arrays for weapons, armor/transcendence, talismans, kinsects and
Palico equipment. Zenny prices, recipe/story unlock flags and AP rarity locks are
left intact. The original material quantities are cached and restored when the AP
slot disconnects or the script resets.

This follows the same validated `VariousDataManager -> _Setting -> _EquipDatas`
runtime boundary used by current Wilds no-requirement mods, but deliberately
stops short of their unlock-flag/price cheats.

## Streamlined transitions — retired

The `streamlined_transitions` YAML option is **deprecated and ignored** by the v0.0.106 client, even if a legacy room has it enabled. The packaged module intentionally installs **no Demo/fast-travel/hunt-camera/movement hooks**. Main story, NPC escorts and the vanilla skip system remain untouched. This avoids distributing an incompletely validated gameplay modifier with the Archipelago release. Historical research, source and deferred leads remain in [`docs/TRANSITION_ARCHIVE.md`](docs/TRANSITION_ARCHIVE.md).

## Archipelago notification identity

AP-authored textual notices use Wilds' native titled system-log route with a `TXT_Accent`-colored `[AP]` title. Menu-safe refusals use the separate AP-accent error overlay. Physical Wilds item pickup notices keep the game's normal native item presentation. If the titled route becomes unavailable after a game update, AP info falls back to a plain `[AP]` system log.

## Tracker and hints

`Tracker & Hints` provides:

- server-authoritative checked/remaining counts;
- Main / Free / Event / Arena category totals;
- Remaining / Checked / Hinted / All filters;
- category filters, search and sorting;
- current weapon/armor progression, unrestricted talisman policy and configured goal;
- in-game hint requests via `LocationScouts(..., 2)`;
- hint point/cost information when exposed by lua-apclientpp;
- display of external Archipelago `PrintJSON Hint` messages created by a web tracker/client.

Hints never perform `LocationChecks`.

## Optional QuestRandomizer

`quest_randomizer: true` generates a **seed-owned deterministic mapping**. Lua never rerolls locally.

Current contract:

- one option, `quest_randomizer: true`;
- Free quests randomize among Free quests;
- normal Event checks randomize only among normal Event donors;
- donors may come from another Wilds stage/map;
- Main/story, Challenge and Arena quests are never randomized;
- Free-quest cross-map substitution is runtime validated;
- donor difficulty/rank is unbounded (LR and HR may mix);
- transient rotating online events are never part of the seedable pool;
- Archipelago identity, permit requirement and check remain the original/logical Mission ID;
- access logic uses the harder of logical and runtime donor rarity assumptions.

Example:

```text
logical Q104 -> runtime donor Q135
SUCCESS donor -> checks logical location 9500104
```

The external Wilds QuestRandomizer can post arbitrary available quest IDs and treats current stage as a preference rather than a hard restriction, which supports cross-map feasibility. Our AP accept-hook cross-map path has passed a live Free-quest runtime test. Persistent Event -> Event substitution was live-tested: logical Event 418 played runtime donor 420 and checked 418. The same host-authoritative identity rule also passed live multiplayer tests.

Multiplayer runtime quest propagation is validated for host-posted randomized Free quests in both tested player directions: the guest receives and plays the host donor and does not rerandomize it. The host logical Mission ID is synchronized through Archipelago Bounce messages; request/resend/bind/ACK and join-in-progress resend logic are implemented, and synced guests clear the host logical Mission ID in their own AP slot when that location exists. The literal late-join smoke case passed on 2026-11-04: host Q85->83 was already in the field before Player2 joined and both slots confirmed the Q85 check. A separate first join failed in Wilds loading without a correlated AP exception; the later attempt succeeded. Live join rejection now calls native join-failed/session-leave cleanup. Guest quest permits are intentionally bypassed because joining the host is the access gate.

Upstream reverse-engineering work from `kmy0/QuestRandomizer` is credited in [`THIRD_PARTY.md`](THIRD_PARTY.md).

## DeathLink

DeathLink is implemented behind `death_link: true`. Local hunter carts and quest failures send DeathLink, final-cart failure is deduplicated, and incoming DeathLinks queue until the local hunter is active before forcing HP to zero. Remote-induced carts are suppressed from echoing another DeathLink. In a shared multiplayer quest the host is authoritative for the shared FAIL event, preventing both slots from broadcasting the same capture/timeout failure; a guest also ignores the host's matching FAIL bounce after its own shared quest has already ended. Live cart send/receive and anti-loop behavior are validated.


## Localhost and archipelago.gg

The client uses the standard Archipelago network protocol; `localhost` is only the development default.

An Archipelago room log line of the form `Low sent <item> to High (Clear Quest X: ...)` is an ItemSend generated by **Low checking location X**. It does not increment High's location-check count; location counts are owned per slot.

For a hosted room, generate the multiworld locally with the matching custom APWorld installed, upload the generated Archipelago output to the Host Game page, then connect Wilds to the room's `archipelago.gg:<port>` address using the exact slot name/password.

A real `archipelago.gg` hosted-room smoke test has passed for connection, quest checks, cross-slot ItemSend delivery, reconnect/idempotence and external web/client-created Hint display.

## Production REFramework layout

```text
MonsterHunterWilds/
├── lua-apclientpp.dll
└── reframework/
    └── autorun/
        ├── MHWildsAP.lua
        ├── AP_REF/
        │   └── core.lua
        └── AP_CLIENT/
            ├── Items.lua
            ├── RewardsNative.lua
            ├── Quests.lua
            ├── DeathLink.lua
            ├── Notifications.lua
            ├── NetworkFeed.lua
            ├── Tracker.lua
            ├── EquipmentNative.lua
            ├── WeaponEquipGuard.lua
            ├── ArmorEquipGuardNative.lua
            ├── EquipmentSetGuard.lua
            ├── ForgeGuard.lua
            ├── ZennyCrafting.lua
            └── StreamlinedTransitions.lua
```

The authoritative production file list is [`release_manifest.json`](release_manifest.json).

Repository developers can install the active runtime into a local Wilds copy with:

```powershell
.\scripts\update_local_test.cmd
```

Debug probes under `debug_tools/` and historical guards retained for reverse-engineering documentation must never be copied into a normal release install.

## Known limitations / intentionally unsupported paths

- Area/story availability remains entirely vanilla; the AP integration does not add zone unlock items or zone checks.
- Transient rotating online events are not seedable catalog locations.
- All Challenge/type-7 quests are runtime-only: they never create AP locations or checks and are never randomized.
- Main/story randomization is not enabled.
- QuestRandomizer host/guest logical-ID synchronization, normal shared SUCCESS, and literal host-already-in-field join-in-progress are live-validated. One first guest loading attempt exited via cQuestLeaveInLoading (2026-11-04); no definitive root cause was logged.
- Deliberate player cheating/manipulation is out of scope; accidental bypasses are in scope.
- Cross-save atomicity between Wilds' save and the mod's JSON journal is impossible; physical filler delivery prefers at-least-once semantics over silently losing a reward.

## Release validation

The *deduplicated* historical/live/CI validation baseline is tracked in [`docs/VALIDATION_BASELINE.md`](docs/VALIDATION_BASELINE.md), including the exact minimum tests still worthwhile on the current build. The full optional release matrix remains in [`docs/RELEASE_CHECKLIST.md`](docs/RELEASE_CHECKLIST.md).

The repository CI checks progression/catalog contracts, QuestRandomizer invariants/runtime bridge source contracts, and release packaging contracts.


## Player2 multiplayer test pack

For two-machine/two-client validation, build a clean Player2 archive containing the current production runtime plus the multiplayer, mantle and Bazaar read-only scouts:

```powershell
python .\scripts\build_multiplayer_test_pack.py --bazaar-mode on
```

The archive is written under `dist/MHWildsAP-MultiplayerRandomizer-Test-v<client>.zip`. It contains focused multiplayer/Bazaar diagnostics plus the AP-generated static `ItemShopData.user.3` matching `--bazaar-mode`; no third-party binary is redistributed. This fixes an older Player2 test pack whose omitted static asset loaded only 26 vanilla rows against a seed expecting 676. Player2 uses its own AP slot in the same room/seed as Player1. Talisman equip/quest rarity gates are disabled client-side for old and new 0.0.24 seeds alike.
