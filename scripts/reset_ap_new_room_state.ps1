<#
.SYNOPSIS
  Safely reset LOCAL AP received-item and pending-check journals for one seed::slot
  when creating a NEW Archipelago room using the SAME seed file.
.DESCRIPTION
  Dry run by default. -Apply requires the game to be closed, copies backups of
  both JSON files, removes ONLY the target key, and rolls back on write failure.
  Does not change Monster Hunter Wilds' save data, AP server, or physical inventory.
  Server item history will replay on next connection (physical pack rewards might
  add to inventory already retained from an earlier room).
#>
[CmdletBinding()]
param(
    [string]$GamePath = "G:\SteamLibrary\steamapps\common\MonsterHunterWilds",
    [string]$StateKey = "",
    [switch]$Apply
)
$ErrorActionPreference = "Stop"
$game = (Resolve-Path -LiteralPath $GamePath).Path
$dataDir = Join-Path $game "reframework\data"
$logPath = Join-Path $game "re2_framework_log.txt"
if (-not (Test-Path -LiteralPath $dataDir -PathType Container)) {
    throw "REFramework data directory missing: $dataDir"
}
if (Get-Process -Name "MonsterHunterWilds" -ErrorAction SilentlyContinue) {
    throw "Monster Hunter Wilds is running. CLOSE the game before inspecting/resetting its AP journal."
}

if ([string]::IsNullOrWhiteSpace($StateKey)) {
    if (-not (Test-Path -LiteralPath $logPath -PathType Leaf)) {
        throw "No REFramework log. Pass -StateKey 'seed::slot' explicitly."
    }
    $matchesInLog = @(Select-String -LiteralPath $logPath -Pattern 'Loaded state key=([^\s]+)' -AllMatches)
    if ($matchesInLog.Count -eq 0) {
        throw "No item state key in REFramework log. Pass -StateKey 'seed::slot' explicitly."
    }
    $lastEntry = $matchesInLog[$matchesInLog.Count - 1]
    $StateKey = $lastEntry.Matches[$lastEntry.Matches.Count - 1].Groups[1].Value
}

if ($StateKey -notmatch '^[^:\r\n]+::[^:\r\n]+$') {
    throw "Invalid state key. Expected seed::slot; got: $StateKey"
}
$slot = ($StateKey -split '::', 2)[1]
$configPath = Join-Path $dataDir "MHWildsAP.json"
if (Test-Path -LiteralPath $configPath -PathType Leaf) {
    $config = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($null -ne $config.slot -and [string]$config.slot -ne $slot) {
        throw "Configuration slot '$($config.slot)' does not match key slot '$slot'. Explicitly check the correct game folder."
    }
}

$names = @("MHWildsAP_items.json", "MHWildsAP_quest_checks.json")
$records = @()
foreach ($name in $names) {
    $path = Join-Path $dataDir $name
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        Write-Host "[NOT FOUND] $name"
        continue
    }
    $jsonText = Get-Content -LiteralPath $path -Raw -Encoding UTF8
    $document = ConvertFrom-Json -InputObject $jsonText
    if ($null -eq $document -or -not ($document -is [pscustomobject])) {
        throw "Invalid root JSON object in $path"
    }
    $property = $document.PSObject.Properties[$StateKey]
    $present = $null -ne $property
    Write-Host ("[{0}] {1} key={2}" -f ($(if ($present) {"FOUND"} else {"NO KEY"})), $name, $StateKey)
    if ($present -and $name -eq "MHWildsAP_items.json") {
        $index = $property.Value.last_received_index
        Write-Host ("[PREVIEW] Existing local ReceivedItems index={0}" -f ($(if ($null -eq $index) {"unknown"} else {$index})))
    }
    $records += [pscustomobject]@{ Path = $path; Document = $document; Present = $present; Name = $name }
}
$targets = @($records | Where-Object { $_.Present })
if ($targets.Count -eq 0) {
    Write-Host "[NO CHANGES] No matching local journal key."
    exit 0
}
Write-Host "[SCOPE] This reset clears only local AP items/check journals for $StateKey."
Write-Host "[WARNING] Run -Apply ONLY for a truly NEW AP room with the SAME seed, not a reconnect."
Write-Host "[WARNING] Wilds inventory is NOT cleared; physical rewards may be duplicated when server history replays."
if (-not $Apply) {
    Write-Host "[DRY RUN] Nothing changed. Close the game and rerun with -Apply to reset this key only."
    Write-Host "[WARNING] Physical inventory remains untouched; server items replay on reconnect."
    exit 0
}

$timestamp = Get-Date -Format "yyyyMMdd-HHmmss-fff"
$backupDir = Join-Path $dataDir ("MHWildsAP_new_room_backup_" + $timestamp)
New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
foreach ($record in $records) {
    Copy-Item -LiteralPath $record.Path -Destination (Join-Path $backupDir $record.Name) -Force
}
$written = @()
try {
    foreach ($record in $targets) {
        $record.Document.PSObject.Properties.Remove($StateKey)
        $updatedJson = ConvertTo-Json -InputObject $record.Document -Depth 100
        $utf8NoBom = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false
        [System.IO.File]::WriteAllText($record.Path, $updatedJson, $utf8NoBom)
        $written += $record
        Write-Host "[RESET] $($record.Name) : $StateKey"
    }
} catch {
    foreach ($record in $records) {
        Copy-Item -LiteralPath (Join-Path $backupDir $record.Name) -Destination $record.Path -Force
    }
    throw "Failed to write AP journals; restored both backups. Details: $_"
}
Write-Host "[OK] Backup: $backupDir"
Write-Host "[OK] Only the local seed::slot key was reset. No game save or server check was changed."
Write-Host "[NEXT] Restart Wilds and reconnect. The server's ReceivedItems history must be replayed."
Write-Host "[CAUTION] Existing physical inventory remains; physical reward packs may be received again."
