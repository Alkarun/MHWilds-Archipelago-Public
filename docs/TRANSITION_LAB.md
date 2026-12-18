# Transition Lab — Step 16 / EXPERIMENTAL, not RC1 production

**RETIRED 2026-12-16. Historical documentation only — do not run this lab as part of the Archipelago release.** Source/results are preserved in [`TRANSITION_ARCHIVE.md`](TRANSITION_ARCHIVE.md). The production v0.0.106 client contains no transition hooks.

## 2026-12-15 evidence and why v1 speed tests did nothing

Two user-supplied test sessions (17:24 and 18:06 Wilds logs and both TransitionLab/Scout JSON sets) show:

- **`eligible.action=0`, `eligible.navigation=0`, `eligible.npc=0`** in **both** sessions. All speed tests recorded `modified=0`; no speed override ever became active. Do **not** retest these same disabled modes and do not claim x2 or x6 "failed physically" based on zero installed hooks.
- `eligible.safe_demo=8` and `eligible.fast_travel=4` means native Demo/fast-travel hook setup succeeded, **not** that a skip visibly worked. Safe Demo mode lasted only ~1 second in one session, and no `SAFE_DEMO_SKIP_REQUEST`/`FAST_TRAVEL_SKIP_REQUEST` is present. Story Demo IDs `2`, `5`, `9`, `100` etc. are **not** on the repetitive/cooking/smithy auto-skip allowlist.
- The scout **does** record `cPorterRideNPCGeneral`, `cPorterRideStart`, `cAutoMoveReaction`, and `cPorterRideNPCGeneral.setup/getStartMot` during long story rides. In the actual TDB, `cNaviMove` has **`_AcNav:app.PlayerCommonActionComponent.acNavigate`**, `_GoalPos`, `_TurnSpeed` (angular) and `_SafetyTimer`; `cCheckStoryMoveSpeed_Param` has **`_SpeedLv:app.NpcDef.SPEED_LV_Fixed`** (an enum, not a float multiplier). These are **structural leads, not validated speed controls**.
- Previous `samples` contain **no position, mission ID or riding state** (`nil` for all), and only the most recent 180 idle timestamps survived. They **cannot measure movement speed**. v2 fixes run-sample retention and adds a read-only inspector which reports exactly which player/transform getter or story controller does/does not resolve.
- Current Wilds/REFramework also logs unrelated native scanner, LooseFileLoader and third-party mod errors. No stack trace specifically ties them to this lab. Do not equate Lua syntax success with in-game patch success.

**Priority for next run: the independent `MHWildsAP - Transition Inspector [READ ONLY]`.** It scans `acNavigate`, the NPC speed-level enum and the known action classes for precise fields + method return types; samples actual `doUpdate` and NPC `applyParam` calls and explicitly reports `PlayerManager`/master-player/transform availability. It changes no story data or speed. This explains which control layer to patch next rather than guessing x12.


## Why this test exists

Historical attempts on **2026-09-30** introduced **x4, then x6 `get_DefinedActionSpeed`** for story-on-rails Seikret segments. The hooks were scoped to observed Demo start/end windows (IDs **2→4**, **5→100**, **9→10**, **12→next Demo/timeout**). The user reports **no perceptible speed-up**. The production hook does not prove that native navigation or NPC pacing changed; neither a high multiplier nor a count of speed-hook calls is a measure of physical distance travelled.

The existing `step16_transition_scout.lua` recorded the candidate action classes `cNaviMove`, `cPorterRideNPCGeneral`, `cAutoMoveReaction`, `cPorterRideStart` and `cCheckStoryMoveSpeed_Param`, but it only **observed** their lifecycles.

External context: Auto-Skip Repetitive Cutscenes (Nexus #573) targets Demo timelines; other Wilds mods such as Seikret Bond (Nexus #4898) target actual mount-speed limits. That corroborates **two distinct mechanisms**; this project's lab is an independent new diagnostic and does not copy their code.

## Installation (only on the PC used for the test)

**This is NOT part of the production RC1.** The pack does not replace any production APWorld/client Lua files.

1. Back up your Wilds save by your normal method. Close the game.
2. Get the GitHub Actions artifact named `MHWildsAP-transition-lab-v0.0.105`; extract its inner `MHWildsAP-TransitionLab-v0.0.105.zip` directly into `MonsterHunterWilds/`.
3. Check `reframework/autorun/MHWildsAP_Step16TransitionLab.lua`, `MHWildsAP_Step16TransitionScout.lua`, and new `MHWildsAP_Step16TransitionInspector.lua`.
4. Start Wilds. These diagnostic Lua tools do **not** depend on an AP connection or on `streamlined_transitions: true`, so your current server/seed stays untouched.
5. In REFramework's **Script Generated UI**, expand `MHWildsAP - Transition Lab [DEBUG / OPT-IN]`. Defaults to observation only.
6. For first tests, go **solo/offline** (avoid online multiplayer). Disable other mods that change Seikret/NPC movement, so results are attributable. **No manual speed buttons are needed in v2:** first reproduce ONE naturally slow on-rails section with the read-only Inspector installed, or travel ordinarily and see what controller activates. If you have already passed these early-story scenes, don't restart the story solely to repeat them.

No Dev Checks. No AP item/check sends. No save flag writes, teleports, scripted story completion or forced arbitrary Demo skips. **Do not activate two modes at the same time.** This is an experimental diagnostics build; a game update or an unusual native hook still merits a backed-up save.

## Target the thing that is actually slow

For a naturally occurring story movement where you cannot steer freely, try **one** of these modes using the buttons **during that segment**, ideally over comparable segments or a second story character:

| Mode | Hypothesis | What indicates useful evidence |
| --- | --- | --- |
| `0 Baseline / observe` | Measure the vanilla movement (no modification) | `samples` show rider state and time/distance where position API is exposed |
| `1 Ride action speed x2` | Old `get_DefinedActionSpeed` approach | `FIRST_OVERRIDE` + visible change, *not just hook count* |
| `2 Auto-navigation speed x2` | Actual route/autopilot speed getters | At least one `navigation` hook found & modified + visible movement change |
| `3 NPC/story pace speed x2` | Slow companion pace rather than your Seikret | At least one `npc` hook found & modified + group movement faster |
| `4 Ride + navigation x2` | Player's action and autopilot both bottlenecked | Combined result faster than 1 or 2 |
| `5 Safe Demo skip` | The game's own `DemoMediator.requestSkip` on **eight existing allowlisted** repetitive scenes | `SAFE_DEMO_SKIP_REQUEST` plus a visible early end; **does not bypass arbitrary story scenes** |
| `6 Fast-travel skip` | The existing normal/Porter departure transition can be shortened | `FAST_TRAVEL_SKIP_REQUEST` plus visibly shorter departure/fade |

Each **speed** mode lasts **30 seconds**, automatically resets to normal, or use **STOP all overrides now**. No config survives a restart. Speeds are capped and the source getter must have an exact `System.Single` return type. The lab installs only scalar speed *getter* hooks found in the current TDB. If there are **zero compatible NPC/navigation getters**, the UI reports that; this is a useful negative result, not a bug or a reason to hook unsafe NPC event completions.

Modes 5/6 are separately opt-in and run for 30 seconds; they use the same allowlist/fast-travel boundaries as the production client but do **not** rely on the current seed's `streamlined_transitions` flag. They are **not expected** to accelerate forced NPC walk-and-talk and should be tested at Smithy/cooking/ordinary fast travel when those events arise naturally. `SAFE_DEMO_SKIP_REQUEST` only proves that the method was called, not that the scene visibly ended sooner.

The separate read-only `MHWilds AP - Step 16 Transition Scout [DEBUG]` logs Demo IDs, seamless quest starts, and native story-ride method calls. Press **Scan / save transition JSON** once before or after a forced segment.

**Do not test this by completing a random Archipelago Free Quest.** Most of the slow periods in question are **main-story automatic walk/ride + NPC talk**; the normal Free Quest flow rarely exercises their controllers. A Smithy Demo or ordinary fast travel is a distinct category already handled by other transition hooks.

## Return diagnostics

After your test, fully close Wilds and run **`COLLECT_TRANSITION_RESULTS.cmd`** from the **game root**. It creates a desktop ZIP containing:

- `re2_framework_log.txt`
- `MHWildsAP_step16_transition_lab.json` (which methods exist, actual getter calls, modified count, 1-sec movement samples)
- `MHWildsAP_step16_transition_scout.json` (Demo IDs/story-route hooks and method schemas)
- `MHWildsAP_step16_transition_inspector.json` (actual method return types, `acNavigate`/NPC enum metadata, live controller calls, player/position availability)

Send that ZIP, the **story chapter/transition** you tested, and ideally a rough comparison: "vanilla ~90 s, mode 2 ~90 s" or "Seikret moved faster, Alma stayed slow." Do not infer success from `modified > 0` alone.

## Diagnosing the result

- **No hooks called**: wrong control layer or class not used during the event. Extend observation to the exact route actor, not arbitrary event skips.
- **Called, overwritten, yet no world-speed effect**: animation or action timing is not the navigation/companion pace limiter (likely the old x6 situation).
- **Player moves faster, NPC is still slow / forced to wait**: focus on the NPC story path/escort distance synchronizer, not Seikret top speed.
- **NPC moves faster but player is forced**: locate player `cNaviMove` limits and position/steering lock.
- **Visible transition fast-forwards and next story objective triggers correctly**: candidate for a conservative production allowlist; require one repeatable runtime validation before shipping as stable.

## Cleanup

Close Wilds; remove ONLY these three debug autorun files and the two `COLLECT_TRANSITION_RESULTS` scripts. Keep your AP journals. `reframework/data/MHWildsAP_step16_transition_lab.json` and `...transition_scout.json` are expendable diagnostics.

**No new Archipelago seed or room reset is necessary.** Production RC1 behavior stays unchanged.

## 2026-12-16 — V4: arm before movement, trigger on real SubAction (supersedes V3 procedure)

The 10:29 user ZIP confirms **5 mode activations but 0 applied overrides**. The V3 Lua watched the wrong class: `app.PlayerCommonAction.cPorterRideNPCGeneral.doUpdate` never fired, but **678 real calls** occurred on `app.PlayerCommonSubAction.cPorterRideNPCGeneral.doUpdate`. Crucially those subaction calls occurred **outside** the user's short v3 test windows. NPC speed evaluator calls were **zero**. Do **not** repeat any v3 tests.

**V4 corrects the trigger and timing without touching story progression:** use the newest Transition Lab artifact and open `MHWildsAP - Story Rails v4 [EXPERIMENTAL]`. With a backed-up save and solo play, click **ARM A** *before the next NPC/Seikret on-rails segment* or **ARM B** before a forced NPC escort/walk. ARM waits **up to 240 seconds** for the *actual* native `SubAction.doUpdate` (A) or `cCheckStoryMoveSpeed_Param.applyParam` (B). **Only after that event** does its 30-second test start automatically. No matching method within 240s produces a transparent `STOP reason=no_matching_controller_in_240s`; it does not silently pretend to accelerate.

**A:** native Porter enum `DASH=4`, only if the live `SPEED_LV` is lower; never downgrades `TOP=5` or `MAX=6`. It can still be ineffective if the separate getter doesn't control the NPC story autopilot; `PORTER_ENUM_OVERRIDE` plus visibly faster movement is required. **B:** native NPC `TOP=5` (earlier inspector showed level 4 already set), original field restored immediately after the evaluator invocation. That evaluator was **not invoked** in the user's latest session, so don't assume B will trigger in every escort.

The UI and `MHWildsAP_step16_story_rails.json` separately report **`ARMED`**, **`TRIGGER`**, **`PORTER_ENUM_OVERRIDE/NPC_ENUM_OVERRIDE`**, **`STOP`** and counters. **Only one mode at a time; no combined mode.** The test is OFF by default, auto-cancels its arm after 240s, auto-stops after 30s, or STOP restores vanilla. First-run vanilla gameplay is unaffected. No AP room reset needed. If A/B trigger but movement stays normal, the next engineering focus is navigation/NPC **goal or dialogue synchronizers**, not higher speed enums.


## 2026-12-16 — V3 old instructions (superseded by V4)

The uploaded **tutoriel Balahara** and **post-Chatacabra** Inspector sessions resolved the earlier blocker: `get_DefinedActionSpeed()` returns a typed **`app.PorterDef.SPEED_LV` enum**, **not** a float. V3 tests the integer **DASH enum** during a real NPC Seikret action, and separately tests the `NpcDef.SPEED_LV_Fixed.DASH` parameter when `cCheckStoryMoveSpeed_Param.applyParam` actually executes. These are experimental and entirely absent from the production RC1 ZIP.

**To test:** with the game closed, unzip the newest Transition Lab artifact and its internal ZIP into Wilds. It adds `MHWildsAP_Step16StoryRailsLab.lua` next to Lab, Scout and Inspector. On a *backed-up solo replay character* and during a **forced story ride**, open REFramework → **MHWildsAP - Story Rails Experiment [OPT-IN]**. Default is **OBSERVE** (no changes).

- **A. Story Seikret DASH enum (30s):** start *while the character is in the forced Balahara/NPC riding action*. Count `porter_calls` and `porter_changed`. Only overrides enum return during last-two-second observed `cPorterRideNPCGeneral.doUpdate`.
- **B. NPC story speed DASH enum (30s):** start near forced companion-walk segments; monitors `applyParam`. The existing Inspector caught only **six** such calls in post-Chatacabra, so run B when the NPC is *actually active*. Restores the original `_SpeedLv` value immediately after each evaluation.
- **C. Both:** only if A/B individually produce effective overrides and are visually safe; don't begin with C.

Every run expires automatically after 30 seconds; **STOP** restores vanilla immediately. The ZIP collector now also captures `MHWildsAP_step16_story_rails.json` with methods, enum names, raw old/target levels, timeouts and counters. Watch for movement/control changes and whether progression to the next normal objective still works. **`changed>0` alone does not prove faster real travel**. Do not expect any direct *skip* yet: unsafe story completion, quest flags and teleport are deliberately avoided.

Because these first two scenes may already be finished on the current character, **do not restart a save just to repeat them**; the experiments apply opportunistically to the next comparable forced-NPC segment. Without a repeatable scene and before/after timing, this remains a hypothesis, not a proven improvement. For a first blind playthrough, leave both experimental modes disabled and keep the AP `streamlined_transitions` default OFF.

