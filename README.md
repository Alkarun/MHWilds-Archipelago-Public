# Monster Hunter Wilds Archipelago

Play Monster Hunter Wilds as part of an Archipelago multiworld. Complete quests, send items to friends and unlock your equipment progression.

**RC1 · Windows PC · Open source (MIT)**

Client `0.0.106` · APWorld `0.0.24` · Protocol `14` · Tested with Archipelago `0.6.7`

**[Download RC1](https://github.com/Alkarun/MHWilds-Archipelago-Public/releases/tag/v0.0.106-rc1)** · [Installation](#2-install-the-mod) · [How to play](#5-how-to-play) · [Troubleshooting](#6-troubleshooting--updating)

## 1. Download

Choose the files for your setup. No developer tools or Git installation required.

| File | Who needs it? |
| --- | --- |
| **[Client mod (ZIP)](https://github.com/Alkarun/MHWilds-Archipelago-Public/releases/download/v0.0.106-rc1/MHWilds-Archipelago-client-0.0.106.zip)** | All players |
| **[Compatible Lua DLL (ZIP)](https://github.com/Alkarun/MHWilds-Archipelago-Public/releases/download/v0.0.106-rc1/MHWildsAP-lua-apclientpp-v0.6.5-ref-lua543-msvc-x64.zip)** | All players; required native bridge |
| [APWorld](https://github.com/Alkarun/MHWilds-Archipelago-Public/releases/download/v0.0.106-rc1/mhwilds-0.0.24.apworld) | Seed generator / host |
| [Bazaar expansion (ZIP)](https://github.com/Alkarun/MHWilds-Archipelago-Public/releases/download/v0.0.106-rc1/MHWilds-Archipelago-bazaar-on-0.0.106.zip) | Optional; only when enabled in the seed |
| [SHA-256 checksums](https://github.com/Alkarun/MHWilds-Archipelago-Public/releases/download/v0.0.106-rc1/SHA256-0.0.106-0.0.24.txt) | Recommended; verify the three production payloads |

**Prerequisites:** [REFramework for Wilds](https://github.com/praydog/REFramework/releases) (choose the MHWILDS build) and [Archipelago 0.6.7](https://archipelago.gg/) for local generation/hosting.

Use the supplied REFramework-compatible lua-apclientpp build, not the generic upstream DLL. The native ZIP includes its own SHA-256, license notices and source provenance. [Third-party notices](THIRD_PARTY.md) explain the build and dependencies.

This is a free, unofficial prerelease. Back up your save, use a legitimate copy of the game, review the [game's terms](https://store.steampowered.com/eula/2246340_eula_0), and avoid public matchmaking or competitive content with gameplay-changing mods. Game updates can break compatibility.

## 2. Install the mod

1. Close Wilds and back up your save.
2. In Steam, right-click Monster Hunter Wilds > Manage > Browse local files. This is your game folder.
3. Extract the Wilds REFramework archive into that folder (`dinput8.dll` must be next to the game executable).
4. Extract the separate compatible DLL archive. Verify its SHA-256, retain the accompanying licenses and provenance, and place `lua-apclientpp.dll` next to the game executable. Back up an existing DLL before replacing it.
5. Extract the **client ZIP** directly into the game folder, preserving the folder structure. Do not copy the repository's developer scripts or test probes into autorun.

Your installation should look like this:

```text
MonsterHunterWilds/
  MonsterHunterWilds.exe
  dinput8.dll
  lua-apclientpp.dll
  reframework/
    autorun/
      MHWildsAP.lua
      AP_CLIENT/
      AP_REF/
```

## 3. Optional Bazaar (expanded shop)

Match the seed's `bazaar_items` option. The shop contains 292 entries (19 pages) when ON, excluding monster hunt materials and certificates. This optional ZIP contains generated, game-specific shop data and modifies the game's item-shop data; it is not the original Shop Tweaks download. Install it deliberately only when wanted.

**ON**
- Close the game. Disable Shop Tweaks or other conflicting shop mods.
- Back up any existing file at `natives/STM/GameDesign/Facility/ItemShopData.user.3`.
- Extract the Bazaar ON ZIP into the game folder.
- Enable REFramework's LooseFileLoader (in `re2_fw_config.txt`, `LooseFileLoader_Enabled=true`).
- Launch the game. The static asset is version-specific (Wilds v1.041 / TDB81).

**OFF / remove**
- Close the game.
- Remove only the AP-generated `natives/STM/GameDesign/Facility/ItemShopData.user.3`; restore a backed-up conflicting asset only if you intend to use that other mod. Do not delete unknown game or mod files.
- Restart with a seed using `bazaar_items: off`. For a fully vanilla shop, no other shop replacement should be installed.

The client does not install or remove the static file automatically when connecting to a different seed. A restart is required after changing the file. See [the full guide](docs/INSTALL.md) if the shop stays vanilla.

## 4. Generate or join a multiworld

**If you are generating the seed:**

1. Install Archipelago 0.6.7. Install the matching `.apworld` through the Archipelago Launcher (or open the APWorld with its custom world installer).
2. Generate a template YAML using the Launcher, configure Monster Hunter Wilds, and include the YAML in your multiworld generation.
3. Generate locally. Host locally or upload the generated multiworld to [archipelago.gg](https://archipelago.gg/).

**If you are joining someone else's room:**

You need the client, REFramework and compatible DLL, plus the Bazaar asset if enabled. Obtain the host/port, your exact slot name and password (if any) from your host. You do not need to generate another seed.

Launch Wilds, load your character, open REFramework (Insert by default), expand **Script Generated UI > Monster Hunter Wilds Archipelago**, enter the connection details and click **Connect**. Verify that the client reports a connected, compatible slot.

## 5. How to play

- Complete eligible quests to send Archipelago checks. **Tracker & Hints** shows your checks, remaining quests and hint requests.
- Receive progressive weapon/armor rarity unlocks, physical rewards and optional Mantles. Talismans remain unrestricted.
- Goals: finish Low Rank or High Rank, as specified by your seed.
- Optional rules include quest permits, Free/Event quest randomization, DeathLink, Mantles, Bazaar and Zenny-only smithy crafting.
- Main/story and Arena quests are never randomized. Challenge/type-7 and rotating temporary Event quests are not checks.

For all YAML settings, rules, technical details and development tools see [Development & reference](DEVELOPMENT.md).

## 6. Troubleshooting / updating

| Problem | What to check |
| --- | --- |
| No Archipelago panel | Check REFramework and the `autorun/MHWildsAP.lua` installation path. |
| DLL not loaded | Check that the compatible DLL is in the game root, not in autorun. |
| Connection refused | Check host/port, password and exact slot name. |
| Incompatible seed | Match the client/APWorld/protocol; do not bypass the warning. |
| Bazaar still vanilla | Check seed mode, loose file, loader setting and restart. |
| Missing check/reward | Inspect Tracker & Hints and the relevant Diagnostics section. |

When reading the extracted client ZIP offline, the full installation guide is `INSTALL_GUIDE.md` and the candidate notes are `RC1_NOTES_DRAFT.md`. Repository-only links require the source repository.

For updates, close Wilds and replace the client files. Keep `reframework/data` and your saves. Do not reset AP journals on a normal reconnect; an intentionally new room reusing the same seed and slot is a special case (see the [installation guide](docs/INSTALL.md)).

For bug reports, open an issue on this repository with versions, reproducible steps, relevant expanded **Diagnostics (support)** and a redacted `re2_framework_log.txt` from the game folder. Remove private room information, credentials and personal paths before sharing.

## Documentation and credits

[Full installation and update guide](docs/INSTALL.md) · [Release notes](docs/PUBLIC_RELEASE_NOTES.md) · [Development and reference](DEVELOPMENT.md) · [Third-party notices](THIRD_PARTY.md)

Original project code and documentation: [MIT License](LICENSE), copyright Alkarun and contributors. Third-party dependencies and game data retain their own rights. Thanks to Archipelago, praydog/REFramework, black-sliver/lua-apclientpp, kmy0/QuestRandomizer, LordGregory and Synthlight/Shop Tweaks, and the other credited research projects.

### AI disclosure

This project was developed with extensive assistance from generative AI (ChatGPT), including drafting and revising Lua/Python code, build scripts, tests, research, debugging and documentation. AI-generated code is a substantial part of the project. Alkarun directs the project, makes release decisions and performs live gameplay tests, including two-PC validation. This does not imply a complete independent audit of every generated line. Contributions and reproducible bug reports are welcome.
