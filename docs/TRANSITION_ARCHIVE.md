# Transition-skip research archive — 2026-12-16

## Status / decision

**Retired from the first Monster Hunter Wilds Archipelago release at the user's request (2026-12-16).** Do not schedule more transition experiments, claim the feature works, or require its tests before release. Concentrate on packaging, release quality and Archipelago integration.

**Production behavior starting client v0.0.106:** `AP_CLIENT/StreamlinedTransitions.lua` is an inert no-op replacement included in the production manifest to overwrite potentially installed old v0.0.105 hook code. The optional APWorld `streamlined_transitions` setting remains accepted (default OFF) so existing APWorld v0.0.24 YAML, room slot-data and seed/journal compatibility remain unchanged, but either ON or OFF has **no runtime effect**. No client-side cutscene, travel, killcam or story movement hooks are installed.

This is **not** a claim that story skips were validated: **none was proven** on actual gameplay. Other features and APWorld generation are not modified by the retirement.

## User goal to retain for future reconsideration

- **First regular playthrough:** keep Wilds' intended introductory tutorial and story presentation.
- **New character for Archipelago/challenge/repeat run:** ideally shorten or skip *non-interactive on-rails movement and dialogue where player speed/control is locked* without breaking chapter triggers, pickups or quests.
- Examples: the **Balahara escape** tutorial (pods can be thrown but optional actions do not alter outcome); **post-Chatacabra** NPC escort through Plains, gathering honey and proceeding to Kunafa; forced escort after **Quematrice**; **Plains→Forest** scripted travel. These are not the same as ordinary skippable cinematic Demo timelines.
- Preferred future user control would be an explicit, opt-in mode (seed or local config), never automatic based on age of Wilds save. No save flags, teleport or forced actor action-end without proving quest/story state safety.

## Investigations and evidence (chronological)

1. **2026-09-30:** restricted story ride windows identified from Demo pairs `2→4`, `5→100`, `9→10`, plus open window after Demo 12; `get_DefinedActionSpeed` boosted ×4 then ×6. No credible visible improvement.
2. **2026-12-15:** Transition Lab v1/v2 explored action, navigation, NPC getter speed, safe known Demo skip and fast-travel departure. Recorded `eligible.action=0`, `eligible.navigation=0`, `eligible.npc=0`, `modified=0` across sessions; eight allowlisted Demo enums and four fast-travel hook registrations are **not successful skips**. Position snapshots failed because `getMasterPlayer` exposed an info wrapper rather than a transform. Read-only Inspector v2 added to examine TDB types/controllers.
3. **2026-12-16 morning:** two ordered ZIPs (tutorial Balahara, post-Chatacabra) revealed `cPorterRideNPCGeneral.doUpdate` active during Balahara (~2,243 calls) and `cPorterRideStart.doUpdate` (~943 calls) plus six calls to `cCheckStoryMoveSpeed_Param.applyParam` in the later segment. Crucially `get_DefinedActionSpeed` returns **`app.PorterDef.SPEED_LV` enum**, **not float `System.Single`**. The production x6 float override was type-invalid and later guarded.
4. **2026-12-16 10:29** ZIP after Quematrice and Plains→Forest: five v3 opt-in modes A/B/combined genuinely pressed; `porter_calls=2,809,823` but **`porter_changed=0`, `npc_changed=0`, `npc_calls=0`**. Monitoring the wrong `app.PlayerCommonAction.cPorterRideNPCGeneral.doUpdate` got zero calls while its **SubAction** variant showed **678**. All active 30-second test windows missed the actual SubAction periods; no speed gain is evidenced.
5. **2026-12-16 v4:** replaced fixed 30-second button window with `ARM A` and `ARM B`, waiting at most 240 seconds for the actual SubAction or NPC evaluator before starting 30 seconds. CI validated; **not live-tested**. The user then opted to stop this feature entirely.

## Preserved source and docs

- **Original production prototype:** [`research/transition_skip_2026_12_16/StreamlinedTransitions_legacy.lua`](../research/transition_skip_2026_12_16/StreamlinedTransitions_legacy.lua). This is archived source and **must not** be loaded by the current runtime.
- **Experimental tools:** `debug_tools/step16_transition_scout.lua`, `step16_transition_lab.lua`, `step16_transition_inspector.lua`, `step16_story_rail_lab.lua`; build packer `scripts/build_transition_lab_pack.py`. These remain in GitHub **outside the production manifest**, not part of the release.
- **Original testing instructions:** [`TRANSITION_LAB.md`](TRANSITION_LAB.md). Historical only.
- **Detailed day-by-day evidence:** [`VALIDATION_BASELINE.md`](VALIDATION_BASELINE.md). Also see PR #28 discussion and prior CI artifacts. The binary user-submitted game logs are **not copied into GitHub** and CI artifacts may expire; preserve these notes as the durable record.
- **Last validated transition-lab packaging CI:** [GitHub Actions #49765136597](https://github.com/Alkarun/MHWilds-Archipelago/actions/runs/49765136597). The v4 debug package was green, but no runtime speedup was proven.

## If restarted later

Start from observed method/type signatures and exact scripted story sequence. Inspect `acNavigate`, `app.PorterDef.SPEED_LV`, NPC `_SpeedLv` and dialogue/goal gating. Do **not** multiply a native enum as a float, infer physical acceleration from hook counts, or force-skip arbitrary Demo IDs. Test only with explicit opt-in, backed-up saves, and verify next story objective completion. Re-enable in production only after a new user request and positive gameplay evidence.

**Release boundary:** this archive must not block or expand the current Archipelago release scope. The archived prototype is **not part of the production** package and cannot be loaded by the current runtime.
