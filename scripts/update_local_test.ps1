param(
    [string]$GamePath = "G:\SteamLibrary\steamapps\common\MonsterHunterWilds",
    [switch]$BuildAPWorld,
    [switch]$InstallStep9LoadoutProbe,
    [switch]$RemoveStep9LoadoutProbe,
    [switch]$InstallStep9LoadoutBlocker,
    [switch]$RemoveStep9LoadoutBlocker,
    [switch]$InstallStep9LoadoutInspector,
    [switch]$RemoveStep9LoadoutInspector,
    [switch]$InstallStep10Debug,
    [switch]$RemoveStep10Debug,
    [switch]$InstallStep11FillerProbe,
    [switch]$RemoveStep11FillerProbe,
    [switch]$InstallStep11RewardWriteTest,
    [switch]$RemoveStep11RewardWriteTest,
    [switch]$InstallStep11VanillaNoticeProbe,
    [switch]$RemoveStep11VanillaNoticeProbe,
    [switch]$InstallStep14RandomizerProbe,
    [switch]$InstallStep16SmithyScout,
    [switch]$InstallStep16DeathLinkScout,
    [switch]$InstallStep16MantleScout,
    [switch]$InstallStep16MantleEffectScout,
    [switch]$InstallStep16MultiplayerScout,
    [switch]$InstallStep16BazaarScout,
    [switch]$InstallStep16EquipmentUIRefreshScout,
    [switch]$InstallStep16TransitionScout,
    [switch]$InstallStep16TransitionLab,
    [switch]$InstallStep16DevChecks,
    [switch]$GenerateBazaarStatic,
    [ValidateSet("", "off", "on", "consumables", "consumables_ingredients", "materials", "everything")]
    [string]$BazaarModeOverride = "",
    [switch]$InstallZoneStageProbe,
    [switch]$RemoveZoneStageProbe,
    # Compatibility aliases for the briefly misnamed stage-mapping test.
    [switch]$InstallStep11StageProbe,
    [switch]$RemoveStep11StageProbe,
    [switch]$CleanDebugData,
    [switch]$NoPull
)

$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$Autorun = Join-Path $GamePath "reframework\autorun"
$DataDir = Join-Path $GamePath "reframework\data"
$APClientDir = Join-Path $Autorun "AP_CLIENT"
$APRefDir = Join-Path $Autorun "AP_REF"

$Step9ProbeTarget = Join-Path $Autorun "MHWildsAP_EquipmentLoadoutProbe.lua"
$Step9BlockerTarget = Join-Path $Autorun "MHWildsAP_Step9RLoadoutBlocker.lua"
$Step9InspectorTarget = Join-Path $Autorun "MHWildsAP_Step9RLoadoutInspect.lua"
$Step10DebugTarget = Join-Path $Autorun "MHWildsAP_Step10RewardScout.lua"
$Step11FillerProbeTarget = Join-Path $Autorun "MHWildsAP_Step11FillerProbe.lua"
$Step11RewardWriteTestTarget = Join-Path $Autorun "MHWildsAP_Step11RewardWriteTest.lua"
$Step11VanillaNoticeProbeTarget = Join-Path $Autorun "MHWildsAP_Step11VanillaNoticeProbe.lua"
$Step14RandomizerProbeTarget = Join-Path $Autorun "MHWildsAP_Step14RandomizerProbe.lua"
$Step16SmithyScoutTarget = Join-Path $Autorun "MHWildsAP_Step16SmithyScout.lua"
$Step16DeathLinkScoutTarget = Join-Path $Autorun "MHWildsAP_Step16DeathLinkScout.lua"
$Step16MantleScoutTarget = Join-Path $Autorun "MHWildsAP_Step16MantleScout.lua"
$Step16MantleEffectScoutTarget = Join-Path $Autorun "MHWildsAP_Step16MantleEffectScout.lua"
$Step16MultiplayerScoutTarget = Join-Path $Autorun "MHWildsAP_Step16MultiplayerQuestScout.lua"
$Step16BazaarScoutTarget = Join-Path $Autorun "MHWildsAP_Step16BazaarScout.lua"
$Step16EquipmentUIRefreshScoutTarget = Join-Path $Autorun "MHWildsAP_Step16EquipmentUIRefreshScout.lua"
$Step16TransitionScoutTarget = Join-Path $Autorun "MHWildsAP_Step16TransitionScout.lua"
$Step16TransitionLabTarget = Join-Path $Autorun "MHWildsAP_Step16TransitionLab.lua"
$Step16TransitionInspectorTarget = Join-Path $Autorun "MHWildsAP_Step16TransitionInspector.lua"
$Step16StoryRailsLabTarget = Join-Path $Autorun "MHWildsAP_Step16StoryRailsLab.lua"
$Step16DevChecksTarget = Join-Path $Autorun "MHWildsAP_Step16DevChecks.lua"
$ZoneStageProbeTarget = Join-Path $Autorun "MHWildsAP_ZoneStageProbe.lua"

function Remove-KnownFile([string]$Path, [string]$Label) {
    if (Test-Path $Path) {
        Remove-Item $Path -Force
        Write-Host "  removed $Label"
    }
}

Write-Host "MHWilds Archipelago local test updater"
Write-Host "Repo: $RepoRoot"
Write-Host "Game: $GamePath"

if (-not (Test-Path $GamePath)) {
    throw "Monster Hunter Wilds path not found: $GamePath"
}

# Bazaar static-data diagnostics. Current Wilds loads ItemShopData before Lua
# autorun, so the reliable expansion path is the same boot-loaded loose asset
# used by Shop Tweaks. We never install/copy the third-party asset here.
$BazaarAssetPath = Join-Path $GamePath "natives\STM\GameDesign\Facility\ItemShopData.user.3"
$RefConfigPath = Join-Path $GamePath "re2_fw_config.txt"
$BazaarBootstrapPath = Join-Path $DataDir "MHWildsAP_bazaar_bootstrap.json"
$BazaarOverridePath = Join-Path $DataDir "MHWildsAP_bazaar_dev_override.json"
$BazaarMode = 0
$BazaarModeName = "off"
$BazaarSeedMode = 0
$BazaarSeedModeName = "off"
$BazaarVariant = "none"
$BazaarModeNumbers = @{
    "off" = 0
    "on" = 1
    "consumables" = 1
    "consumables_ingredients" = 1
    "materials" = 1
    "everything" = 1
}
$BazaarVariants = @{
    0 = "none"
    1 = "RC1 Bazaar ON (292 rows)"
}

if (Test-Path $BazaarBootstrapPath) {
    try {
        $Bootstrap = Get-Content $BazaarBootstrapPath -Raw | ConvertFrom-Json
        $LegacyMode = [int]$Bootstrap.mode
        if ($LegacyMode -in @(1, 2, 3, 4)) { $BazaarMode = 1; $BazaarModeName = "on" }
    } catch {
        Write-Warning "Could not parse Bazaar bootstrap: $BazaarBootstrapPath"
    }
}
$BazaarSeedMode = $BazaarMode
$BazaarSeedModeName = $BazaarModeName

New-Item -ItemType Directory -Force $DataDir | Out-Null
if (-not [string]::IsNullOrWhiteSpace($BazaarModeOverride)) {
    $BazaarMode = [int]$BazaarModeNumbers[$BazaarModeOverride]
    $BazaarModeName = if ($BazaarMode -eq 1) { "on" } else { "off" }
    @{
        mode = $BazaarMode
        mode_name = $BazaarModeName
        dev_override = $true
    } | ConvertTo-Json | Set-Content -Path $BazaarOverridePath -Encoding UTF8
} elseif (Test-Path $BazaarOverridePath) {
    Remove-Item $BazaarOverridePath -Force
}

if ($BazaarVariants.ContainsKey($BazaarMode)) {
    $BazaarVariant = $BazaarVariants[$BazaarMode]
}

$LooseFileLoaderEnabled = $false
if (Test-Path $RefConfigPath) {
    $MatchingConfigLine = Get-Content $RefConfigPath |
        Where-Object { $_.Contains("LooseFileLoader_Enabled") -and $_.ToLowerInvariant().Contains("true") } |
        Select-Object -First 1
    $LooseFileLoaderEnabled = $null -ne $MatchingConfigLine
}

Write-Host "`n[Bazaar static shop]"
Write-Host "  AP seed/bootstrap mode: $BazaarSeedModeName ($BazaarSeedMode)"
if (-not [string]::IsNullOrWhiteSpace($BazaarModeOverride)) {
    Write-Host "  DEV override mode: $BazaarModeName ($BazaarMode)"
} else {
    Write-Host "  effective mode: $BazaarModeName ($BazaarMode)"
}
Write-Host "  expected static variant: $BazaarVariant"
if (Test-Path $BazaarAssetPath) {
    Write-Host "  ItemShopData.user.3: FOUND"
} else {
    Write-Host "  ItemShopData.user.3: MISSING"
}
Write-Host "  LooseFileLoader_Enabled: $LooseFileLoaderEnabled"

if ($BazaarMode -ne 0 -and -not (Test-Path $BazaarAssetPath)) {
    if ($GenerateBazaarStatic) {
        Write-Host "  AP static asset is missing; the local generator will create it after git pull."
    } else {
        Write-Warning "Bazaar mode $BazaarModeName needs a matching boot-loaded ItemShopData.user.3 before Wilds starts."
    }
}
if ($GenerateBazaarStatic -and $BazaarMode -ne 0) {
    Write-Host "  Fluffy note: disable Shop Tweaks BEFORE running this updater."
    Write-Host "  Disabling/uninstalling Shop Tweaks AFTER this updater may remove the generated ItemShopData.user.3."
}
if ($BazaarMode -ne 0 -and -not $LooseFileLoaderEnabled) {
    Write-Warning "Bazaar mode $BazaarModeName needs REFramework LooseFileLoader_Enabled=true before Wilds starts."
}

if (-not $NoPull) {
    Write-Host "`n[1/5] git pull --ff-only"
    & git -C $RepoRoot pull --ff-only
    if ($LASTEXITCODE -ne 0) {
        throw "git pull failed with exit code $LASTEXITCODE"
    }
} else {
    Write-Host "`n[1/5] git pull skipped (-NoPull)"
}

if ($GenerateBazaarStatic) {
    Write-Host "`n[Bazaar static generator]"
    $Generator = Join-Path $RepoRoot "scripts\generate_bazaar_shop.py"
    if (-not (Test-Path $Generator)) {
        throw "Bazaar generator missing: $Generator"
    }

    if (Test-Path $BazaarAssetPath) {
        Write-Host "  existing asset:"
        & python $Generator --inspect $BazaarAssetPath
        if ($LASTEXITCODE -ne 0) {
            throw "Bazaar static inspection failed with exit code $LASTEXITCODE"
        }
    }

    & python $Generator --mode $BazaarModeName --output $BazaarAssetPath
    if ($LASTEXITCODE -ne 0) {
        throw "Bazaar static generation failed with exit code $LASTEXITCODE"
    }

    if ($BazaarMode -eq 0) {
        if (Test-Path $BazaarAssetPath) {
            throw "Bazaar mode off requested but ItemShopData.user.3 still exists."
        }
        Write-Host "  mode off: generated Bazaar asset removed/absent."
    } elseif (Test-Path $BazaarAssetPath) {
        $GeneratedAsset = Get-Item $BazaarAssetPath
        $GeneratedHash = (Get-FileHash $BazaarAssetPath -Algorithm SHA256).Hash
        Write-Host "  generated/validated: $BazaarAssetPath"
        Write-Host "  generated size: $($GeneratedAsset.Length) bytes"
        Write-Host "  generated SHA256: $GeneratedHash"
    } else {
        throw "Bazaar generator returned success but ItemShopData.user.3 is still missing."
    }
}

Write-Host "`n[2/5] Cleaning stale MHWilds Archipelago runtime/debug files"
New-Item -ItemType Directory -Force $Autorun, $APClientDir, $APRefDir | Out-Null

# Every local test starts from a known autorun state. This list is deliberately
# limited to files owned by this project; unrelated REFramework mods are left
# untouched.
$KnownDebugLuaNames = @(
    "MHWildsAP_EquipmentLoadoutProbe.lua",
    "MHWildsAP_Step9RLoadoutBlocker.lua",
    "MHWildsAP_Step9RLoadoutInspect.lua",
    "MHWildsAP_Step10RewardScout.lua",
    "MHWildsAP_Step11FillerProbe.lua",
    "MHWildsAP_Step11RewardWriteTest.lua",
    "MHWildsAP_Step11VanillaNoticeProbe.lua",
    "MHWildsAP_Step14RandomizerProbe.lua",
    "MHWildsAP_Step16SmithyScout.lua",
    "MHWildsAP_Step16DeathLinkScout.lua",
    "MHWildsAP_Step16MantleScout.lua",
    "MHWildsAP_Step16MantleEffectScout.lua",
    "MHWildsAP_Step16MultiplayerQuestScout.lua",
    "MHWildsAP_Step16BazaarScout.lua",
    "MHWildsAP_Step16EquipmentUIRefreshScout.lua",
    "MHWildsAP_Step16TransitionScout.lua",
    "MHWildsAP_Step16TransitionLab.lua",
    "MHWildsAP_Step16TransitionInspector.lua",
    "MHWildsAP_Step16StoryRailsLab.lua",
    "MHWildsAP_Step16DevChecks.lua",
    "MHWildsAP_ZoneStageProbe.lua",
    "MHWildsAP_Step11StageProbe.lua",
    "MHWildsAP_ArmorSeriesProbe.lua",
    "MHWildsAP_EquipmentProbe.lua",
    "MHWildsAP_EquipmentActionProbe.lua",
    "MHWildsAP_EquipmentCommitProbe.lua",
    "MHWildsAP_EquipmentSelectionProbe.lua",
    "MHWildsAP_QuestFlowProbe.lua",
    "MHWildsAP_WeaponConfirmProbe.lua",
    "MHWildsAP_probe_armor_series.lua",
    "MHWildsAP_probe_equipment.lua",
    "MHWildsAP_probe_equipment_actions.lua",
    "MHWildsAP_probe_equipment_commit.lua",
    "MHWildsAP_probe_equipment_selection.lua",
    "MHWildsAP_probe_quest_flow.lua",
    "MHWildsAP_probe_weapon_confirm.lua",
    "probe_armor_series.lua",
    "probe_equipment.lua",
    "probe_equipment_actions.lua",
    "probe_equipment_commit.lua",
    "probe_equipment_selection.lua",
    "probe_quest_flow.lua",
    "probe_weapon_confirm.lua"
)
foreach ($Name in $KnownDebugLuaNames) {
    Remove-KnownFile (Join-Path $Autorun $Name) "debug Lua $Name"
}

# Historical client modules are kept in the repository as reverse-engineering
# documentation but must never remain in the live autorun/AP_CLIENT install.
$LegacyClientNames = @(
    "Equipment.lua",
    "EquipmentCommitGuard.lua",
    "EquipmentSelectionGuard.lua",
    "ArmorEquipGuard.lua",
    "Lookups.lua",
    "Monsters.lua",
    "Session.lua"
)
foreach ($Name in $LegacyClientNames) {
    Remove-KnownFile (Join-Path $APClientDir $Name) "legacy AP_CLIENT/$Name"
}

# Preserve live AP item/check/config state. Diagnostic JSON can be wiped
# explicitly when wanted.
if ($CleanDebugData -and (Test-Path $DataDir)) {
    $DebugDataNames = @(
        "MHWildsAP_equipment_loadout_probe.json",
        "MHWildsAP_selected_loadout_inspect.json",
        "MHWildsAP_step11_stage_probe.json",
        "MHWildsAP_step11_filler_probe.json",
        "MHWildsAP_step11_reward_test.json",
        "MHWildsAP_step11_reward_restart_snapshot.json",
        "MHWildsAP_step11_vanilla_notice_probe.json",
        "MHWildsAP_step14_randomizer_probe.json",
        "MHWildsAP_step16_smithy_scout.json",
        "MHWildsAP_step16_deathlink_scout.json",
        "MHWildsAP_step16_mantle_scout.json",
        "MHWildsAP_step16_mantle_effect_scout.json",
        "MHWildsAP_step16_mantle_profiles.json",
        "MHWildsAP_step16_multiplayer_quest_scout.json",
        "MHWildsAP_step16_bazaar_scout.json",
        "MHWildsAP_step16_equipment_ui_refresh_scout.json",
        "MHWildsAP_step16_transition_scout.json",
        "MHWildsAP_equipment_selection_probe.json",
        "MHWildsAP_weapon_confirm_probe.json",
        "MHWildsAP_armor_series_probe.json",
        "MHWildsAP_equipment_probe.json",
        "MHWildsAP_equipment_actions_probe.json",
        "MHWildsAP_equipment_commit_probe.json",
        "MHWildsAP_quest_flow_probe.json"
    )
    foreach ($Name in $DebugDataNames) {
        Remove-KnownFile (Join-Path $DataDir $Name) "debug data $Name"
    }
}

Write-Host "`n[3/5] Installing active Lua client"
$Copies = @(
    @{ Source = "client\MHWildsAP.lua"; Destination = "MHWildsAP.lua" },
    @{ Source = "client\AP_REF\core.lua"; Destination = "AP_REF\core.lua" },
    @{ Source = "client\AP_CLIENT\Items.lua"; Destination = "AP_CLIENT\Items.lua" },
    @{ Source = "client\AP_CLIENT\RewardsNative.lua"; Destination = "AP_CLIENT\RewardsNative.lua" },
    @{ Source = "client\AP_CLIENT\Quests.lua"; Destination = "AP_CLIENT\Quests.lua" },
    @{ Source = "client\AP_CLIENT\DeathLink.lua"; Destination = "AP_CLIENT\DeathLink.lua" },
    @{ Source = "client\AP_CLIENT\Notifications.lua"; Destination = "AP_CLIENT\Notifications.lua" },
    @{ Source = "client\AP_CLIENT\NetworkFeed.lua"; Destination = "AP_CLIENT\NetworkFeed.lua" },
    @{ Source = "client\AP_CLIENT\Tracker.lua"; Destination = "AP_CLIENT\Tracker.lua" },
    @{ Source = "client\AP_CLIENT\EquipmentNative.lua"; Destination = "AP_CLIENT\EquipmentNative.lua" },
    @{ Source = "client\AP_CLIENT\WeaponEquipGuard.lua"; Destination = "AP_CLIENT\WeaponEquipGuard.lua" },
    @{ Source = "client\AP_CLIENT\ArmorEquipGuardNative.lua"; Destination = "AP_CLIENT\ArmorEquipGuardNative.lua" },
    @{ Source = "client\AP_CLIENT\EquipmentSetGuard.lua"; Destination = "AP_CLIENT\EquipmentSetGuard.lua" },
    @{ Source = "client\AP_CLIENT\ForgeGuard.lua"; Destination = "AP_CLIENT\ForgeGuard.lua" },
    @{ Source = "client\AP_CLIENT\MantleGuard.lua"; Destination = "AP_CLIENT\MantleGuard.lua" },
    @{ Source = "client\AP_CLIENT\Bazaar.lua"; Destination = "AP_CLIENT\Bazaar.lua" },
    @{ Source = "client\AP_CLIENT\ZennyCrafting.lua"; Destination = "AP_CLIENT\ZennyCrafting.lua" },
    @{ Source = "client\AP_CLIENT\StreamlinedTransitions.lua"; Destination = "AP_CLIENT\StreamlinedTransitions.lua" }
)

foreach ($Entry in $Copies) {
    $Source = Join-Path $RepoRoot $Entry.Source
    $Destination = Join-Path $Autorun $Entry.Destination
    Copy-Item $Source $Destination -Force
    Write-Host "  copied $($Entry.Source)"
}

Write-Host "`n[4/5] Installing requested debug tools"
$DebugInstalled = $false

if ($InstallStep9LoadoutProbe) {
    $DebugInstalled = $true
    Copy-Item (Join-Path $RepoRoot "debug_tools\probe_equipment_loadout.lua") $Step9ProbeTarget -Force
    Write-Host "  installed Step 9R equipment loadout probe [DEBUG ONLY]"
}

if ($InstallStep9LoadoutBlocker) {
    $DebugInstalled = $true
    Copy-Item (Join-Path $RepoRoot "debug_tools\step9r_block_all_loadouts.lua") $Step9BlockerTarget -Force
    Write-Host "  installed Step 9R all-loadout blocker [DEBUG ONLY]"
}

if ($InstallStep9LoadoutInspector) {
    $DebugInstalled = $true
    Copy-Item (Join-Path $RepoRoot "debug_tools\step9r_inspect_selected_loadout.lua") $Step9InspectorTarget -Force
    Write-Host "  installed Step 9R selected-loadout inspector [DEBUG ONLY]"
}

if ($InstallStep10Debug) {
    $DebugInstalled = $true
    Copy-Item (Join-Path $RepoRoot "debug_tools\step10_reward_scout.lua") $Step10DebugTarget -Force
    Write-Host "  installed Step 10 reward scout [DEBUG ONLY]"
}

if ($InstallStep11FillerProbe) {
    $DebugInstalled = $true
    Copy-Item (Join-Path $RepoRoot "debug_tools\step11_filler_probe.lua") $Step11FillerProbeTarget -Force
    Write-Host "  installed Step 11 read-only filler API probe [DEBUG ONLY]"
}

if ($InstallStep11RewardWriteTest) {
    $DebugInstalled = $true
    Copy-Item (Join-Path $RepoRoot "debug_tools\step11_reward_write_test.lua") $Step11RewardWriteTestTarget -Force
    Write-Host "  installed Step 11 physical reward WRITE test [DEBUG ONLY]"
}

if ($InstallStep11VanillaNoticeProbe) {
    $DebugInstalled = $true
    Copy-Item (Join-Path $RepoRoot "debug_tools\step11_vanilla_notice_probe.lua") $Step11VanillaNoticeProbeTarget -Force
    Write-Host "  installed Step 11 vanilla item notice probe [DEBUG ONLY / READ ONLY]"
}

if ($InstallStep14RandomizerProbe) {
    $DebugInstalled = $true
    Copy-Item (Join-Path $RepoRoot "debug_tools\step14_randomizer_probe.lua") $Step14RandomizerProbeTarget -Force
    Write-Host "  installed Step 14 QuestRandomizer mapping probe [DEBUG ONLY / READ ONLY]"
}

if ($InstallStep16SmithyScout) {
    $DebugInstalled = $true
    Copy-Item (Join-Path $RepoRoot "debug_tools\step16_smithy_scout.lua") $Step16SmithyScoutTarget -Force
    Write-Host "  installed Step 16 smithy schema scout [DEBUG ONLY / READ ONLY]"
}

if ($InstallStep16DeathLinkScout) {
    $DebugInstalled = $true
    Copy-Item (Join-Path $RepoRoot "debug_tools\step16_deathlink_scout.lua") $Step16DeathLinkScoutTarget -Force
    Write-Host "  installed Step 16 DeathLink schema scout [DEBUG ONLY / READ ONLY]"
}

if ($InstallStep16MantleScout) {
    $DebugInstalled = $true
    Copy-Item (Join-Path $RepoRoot "debug_tools\step16_mantle_scout.lua") $Step16MantleScoutTarget -Force
    Write-Host "  installed Step 16 mantle unlock scout [DEBUG ONLY / READ ONLY]"
}
if ($InstallStep16MantleEffectScout) {
    $DebugInstalled = $true
    Copy-Item (Join-Path $RepoRoot "debug_tools\step16_mantle_effect_scout.lua") $Step16MantleEffectScoutTarget -Force
    Write-Host "  installed Step 16 Evasion Mantle effect scout [DEBUG ONLY / READ ONLY]"
}

if ($InstallStep16MultiplayerScout) {
    $DebugInstalled = $true
    Copy-Item (Join-Path $RepoRoot "debug_tools\step16_multiplayer_quest_scout.lua") $Step16MultiplayerScoutTarget -Force
    Write-Host "  installed Step 16 multiplayer quest scout [DEBUG ONLY / READ ONLY]"
}

if ($InstallStep16BazaarScout) {
    $DebugInstalled = $true
    Copy-Item (Join-Path $RepoRoot "debug_tools\step16_bazaar_scout.lua") $Step16BazaarScoutTarget -Force
    Write-Host "  installed Step 16 Bazaar/ItemShopData scout [DEBUG ONLY / READ ONLY]"
}

if ($InstallStep16EquipmentUIRefreshScout) {
    $DebugInstalled = $true
    Copy-Item (Join-Path $RepoRoot "debug_tools\step16_equipment_ui_refresh_scout.lua") $Step16EquipmentUIRefreshScoutTarget -Force
    Write-Host "  installed lightweight read-only equipment UI refresh scout [DEBUG ONLY]"
}

if ($InstallStep16TransitionScout) {
    $DebugInstalled = $true
    Copy-Item (Join-Path $RepoRoot "debug_tools\step16_transition_scout.lua") $Step16TransitionScoutTarget -Force
    Write-Host "  installed Step 16 transition/cutscene scout [DEBUG ONLY / READ ONLY]"
}
if ($InstallStep16TransitionLab) {
    $DebugInstalled = $true
    Copy-Item (Join-Path $RepoRoot "debug_tools\step16_transition_lab.lua") $Step16TransitionLabTarget -Force
    Copy-Item (Join-Path $RepoRoot "debug_tools\step16_transition_scout.lua") $Step16TransitionScoutTarget -Force
    Copy-Item (Join-Path $RepoRoot "debug_tools\step16_transition_inspector.lua") $Step16TransitionInspectorTarget -Force
    Copy-Item (Join-Path $RepoRoot "debug_tools\step16_story_rail_lab.lua") $Step16StoryRailsLabTarget -Force
    Write-Host "  installed opt-in Transition Lab, scout, Inspector, and Story Rails enum experiment [DEBUG ONLY]"
}

if ($InstallStep16DevChecks) {
    $DebugInstalled = $true
    Copy-Item (Join-Path $RepoRoot "debug_tools\step16_dev_checks.lua") $Step16DevChecksTarget -Force
    Write-Host "  installed Step 16 DEV check console [DEBUG ONLY / SENDS REAL AP CHECKS]"
}

if ($InstallZoneStageProbe -or $InstallStep11StageProbe) {
    $DebugInstalled = $true
    Copy-Item (Join-Path $RepoRoot "debug_tools\step11_stage_mapping_probe.lua") $ZoneStageProbeTarget -Force
    Write-Host "  installed future zone stage mapping probe [DEBUG ONLY]"
}

if (-not $DebugInstalled) {
    Write-Host "  none requested; autorun is clean of MHWildsAP debug tools"
}

Write-Host "`n[5/5] APWorld"
if ($BuildAPWorld) {
    & python (Join-Path $RepoRoot "scripts\build_apworld.py")
    if ($LASTEXITCODE -ne 0) {
        throw "APWorld build failed with exit code $LASTEXITCODE"
    }
    Write-Host "  built: $(Join-Path $RepoRoot 'dist\mhwilds.apworld')"
} else {
    Write-Host "  build skipped (use -BuildAPWorld when Python/APWorld changed)"
}

Write-Host "`nDone."
if ($InstallStep9LoadoutProbe) {
    Write-Host "Step 9R probe installed: observe saved-set callbacks only; it does NOT block anything."
}
if ($InstallStep9LoadoutBlocker) {
    Write-Host "Step 9R blocker installed: while AP is connected, ALL saved equipment-set applies should be blocked."
}
if ($InstallStep9LoadoutInspector) {
    Write-Host "Step 9R inspector installed: select/load one legal and one illegal preset; applies remain blocked."
    Write-Host "Inspector JSON: reframework\data\MHWildsAP_selected_loadout_inspect.json"
}
if ($InstallStep10Debug) {
    Write-Host "Step 10 scout: REFramework UI -> 'MHWilds AP - Step 10 Reward Scout [DEBUG]'."
}
if ($InstallStep11FillerProbe) {
    Write-Host "Step 11 filler probe: load a character; read-only dump runs when save data is ready."
    Write-Host "Filler JSON: reframework\data\MHWildsAP_step11_filler_probe.json"
}
if ($InstallStep11RewardWriteTest) {
    Write-Host "Step 11 WRITE test: load a character, open REFramework UI, then run the explicit full test button."
    Write-Host "WARNING: it grants one of every filler pack to that character."
    Write-Host "Write-test JSON: reframework\data\MHWildsAP_step11_reward_test.json"
}
if ($InstallStep11VanillaNoticeProbe) {
    Write-Host "Step 11 vanilla notice probe: enter the world and pick up ONE normal item."
    Write-Host "This probe is read-only; do NOT run the Step 11 reward write test again."
    Write-Host "Notice JSON: reframework\data\MHWildsAP_step11_vanilla_notice_probe.json"
}
if ($InstallStep14RandomizerProbe) {
    Write-Host "Step 14 randomizer probe: connect to a NEW APWorld 0.0.14 seed with quest_randomizer=true."
    Write-Host "Open REFramework UI and click 'Scan Step 14 mapping'."
    Write-Host "Randomizer JSON: reframework\data\MHWildsAP_step14_randomizer_probe.json"
}
if ($InstallStep16SmithyScout) {
    Write-Host "Step 16 smithy scout: open the Smithy, then use REFramework UI -> Step 16 Smithy Scout -> Scan."
    Write-Host "Smithy JSON: reframework\data\MHWildsAP_step16_smithy_scout.json"
}
if ($InstallStep16DeathLinkScout) {
    Write-Host "Step 16 DeathLink scout: use REFramework UI -> Step 16 DeathLink Scout -> Scan."
    Write-Host "DeathLink JSON: reframework\data\MHWildsAP_step16_deathlink_scout.json"
}
if ($InstallStep16MantleScout) {
    Write-Host "Step 16 mantle scout: equip/use/change a mantle if possible, then REFramework UI -> Step 16 Mantle Scout -> Scan."
    Write-Host "Mantle JSON: reframework\data\MHWildsAP_step16_mantle_scout.json"
}
if ($InstallStep16MultiplayerScout) {
    Write-Host "Step 16 multiplayer scout: install/run on host + guest, then post/join/clear and test join-in-progress."
    Write-Host "Multiplayer JSON: reframework\data\MHWildsAP_step16_multiplayer_quest_scout.json"
}
if ($InstallStep16BazaarScout) {
    Write-Host "Step 16 Bazaar scout: open the Item Shop/Bazaar, then REFramework UI -> Step 16 Bazaar Scout -> Scan."
    Write-Host "Bazaar JSON: reframework\data\MHWildsAP_step16_bazaar_scout.json"
}
if ($InstallStep16EquipmentUIRefreshScout) {
    Write-Host "Step 16 Equipment UI scout: hover a candidate before/after AP progression, take snapshots, scan type methods."
    Write-Host "Equipment UI JSON: reframework\data\MHWildsAP_step16_equipment_ui_refresh_scout.json"
}
if ($InstallStep16TransitionScout) {
    Write-Host "Step 16 transition scout: reproduce an unwanted cutscene/fast-travel/story movement, then Scan."
    Write-Host "Transition JSON: reframework\data\MHWildsAP_step16_transition_scout.json"
}
if ($InstallStep16DevChecks) {
    Write-Host "Step 16 DEV checks: REFramework UI -> 'MHWilds AP - Step 16 DEV Checks [DANGEROUS]'."
    Write-Host "DEV batches send real server LocationChecks and exclude the goal quest."
}
if ($InstallZoneStageProbe -or $InstallStep11StageProbe) {
    Write-Host "Zone stage probe: future read-only TypeDB research, separate from Step 11 filler work."
    Write-Host "Stage JSON: reframework\data\MHWildsAP_step11_stage_probe.json"
}
Write-Host "Production tracker/hints are installed from AP_CLIENT/Tracker.lua."
Write-Host "Production saved-set guard is installed from AP_CLIENT/EquipmentSetGuard.lua."
Write-Host "Each updater/test run automatically removes stale MHWildsAP debug Lua and legacy client files first."
