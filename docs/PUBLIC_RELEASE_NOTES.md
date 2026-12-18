# Monster Hunter Wilds Archipelago — RC1

**Client 0.0.106 · APWorld 0.0.24 · protocol 14**

First public release candidate. Tested with Archipelago 0.6.7 and the PC version of Monster Hunter Wilds. This is a prerelease, not a guarantee of compatibility with future game or Archipelago updates.

## Features

- Archipelago quest checks, item delivery and progression, tracker and hints.
- Compact in-game panel with player progression and warnings; detailed support diagnostics are available in collapsible sections.
- Progressive weapon and armor rarity; unrestricted talismans.
- Optional Free and persistent Event quest randomization, with logical quest identity preserved. Historical multiplayer and join-in-progress validation.
- Optional DeathLink, combat Mantle items (all four positive paths and same-character seed isolation tested), and Zenny-only smithy crafting.
- Optional expanded Bazaar: 292 entries, excluding monster hunt materials and certificates. Validated on two PCs.

## Downloads

| File | Purpose |
| --- | --- |
| `MHWilds-Archipelago-client-0.0.106.zip` | Production Lua client |
| `mhwilds-0.0.24.apworld` | Matching custom world |
| `MHWilds-Archipelago-bazaar-on-0.0.106.zip` | Optional boot-time Bazaar asset |
| `SHA256-0.0.106-0.0.24.txt` | Integrity checks for the three payloads |
| `MHWildsAP-lua-apclientpp-v0.6.5-ref-lua543-msvc-x64.zip` | Separate tested native bridge, licenses, provenance and SHA-256 |

## Installation

[Player installation guide](https://github.com/Alkarun/MHWilds-Archipelago-Public/blob/v0.0.106-rc1/README.md)

Back up your Wilds save and existing AP journals. Install a game-compatible REFramework and a compatible external `lua-apclientpp.dll` in the game root. They are not bundled in the main client ZIP. Use the separate native bridge archive supplied with this prerelease; the rebuilt binary passed local AP and hosted-room connection/reconnect smoke. Follow `INSTALL_GUIDE.md` inside the client archive. Install the matching APWorld for generation. Existing compatible seeds do not need regeneration for client-only changes.

If your seed enables Bazaar, install its optional ZIP before launching Wilds, enable LooseFileLoader, and disable conflicting shop mods. The static Bazaar asset targets Wilds v1.041 / TDB81; do not assume future native data compatibility.

## Known limitations

- Main/story, Challenge and Arena quests are not randomized; Challenge/type-7 locations and rotating temporary Event checks are excluded.
- Transition skip is retired and inert even when enabled in older YAMLs.
- Full fresh-save and all option-combination coverage has not been established. A one-off startup hang was not reproduced.
- Preserve AP journals on normal reconnect. A deliberately new room reusing the same seed and slot may require a backed-up local reset; this can replay physical rewards into an existing save.

## License

Original project code and documentation: MIT. Copyright (c) 2026 Alkarun and contributors. Retain the copyright and license notices when reusing substantial portions. Third-party material and game data retain their own rights.

## AI disclosure

This project was developed with extensive assistance from generative AI (ChatGPT), including drafting and revising Lua and Python code, build scripts, tests, technical research, debugging and documentation. AI-generated code is a substantial part of the project, not just autocomplete or proofreading.

The human maintainer, Alkarun, directs the design, makes release decisions and carries out live game testing, including two-PC validation. Automated tests and human gameplay testing were used to validate the release, but they do not guarantee that every generated line was independently audited or that the project is free of bugs. Please report issues with reproducible steps and relevant redacted logs.

## Credits

Thanks to the Archipelago, REFramework and lua-apclientpp contributors; kmy0 (QuestRandomizer); LordGregory and Synthlight (Shop Tweaks); and the research projects identified in `THIRD_PARTY.md`. No original Shop Tweaks archive or external DLL is included in the main client ZIP. The compatible native bridge is a separate release asset; retain its original license notices and build provenance.
