param(
    [Parameter(Mandatory = $true)]
    [string]$GamePath
)

$ErrorActionPreference = "Stop"
$GamePath = (Resolve-Path -LiteralPath $GamePath).Path
$log = Join-Path $GamePath "re2_framework_log.txt"
if (-not (Test-Path -LiteralPath $log -PathType Leaf)) {
    throw "No REFramework log in: $GamePath. Check -GamePath and run the game once."
}

$desktop = [Environment]::GetFolderPath("Desktop")
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$output = Join-Path $desktop "MHWildsAP_MULTI_RESULTS_$stamp"
New-Item -ItemType Directory -Path $output -Force | Out-Null

$files = @(
    "re2_framework_log.txt",
    "TEST_PACK_VERSION.txt",
    "reframework\data\MHWildsAP_items.json",
    "reframework\data\MHWildsAP_quest_checks.json",
    "reframework\data\MHWildsAP_step16_multiplayer_quest_scout.json",
    "reframework\data\MHWildsAP_step16_bazaar_scout.json",
    "reframework\data\MHWildsAP_step16_mantle_scout.json",
    "reframework\data\MHWildsAP_step16_smithy_scout.json",
    "reframework\data\MHWildsAP_step16_equipment_ui_refresh_scout.json"
)
$present = @()
$missing = @()
foreach ($relative in $files) {
    $source = Join-Path $GamePath $relative
    if (Test-Path -LiteralPath $source -PathType Leaf) {
        Copy-Item -LiteralPath $source -Destination (Join-Path $output (Split-Path -Path $relative -Leaf)) -Force
        $present += $relative
        Write-Host "[OK] $relative"
    } else {
        $missing += $relative
        Write-Host "[NOT FOUND] $relative"
    }
}


# Diagnostic metadata only: never alter AP journals or Monster Hunter Wilds saves.
$logText = Get-Content -LiteralPath $log -Raw
$versions = [regex]::Matches($logText, '\[MHWildsAP\] Loading client v([0-9A-Za-z._-]+)')
$slots = [regex]::Matches($logText, '\[MHWildsAP\] SLOT_CONNECTED: slot=([^\s]+)')
$times = [regex]::Matches($logText, '(?m)^\[(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d+)\]')
$runtimeVersion = if ($versions.Count) { $versions[$versions.Count - 1].Groups[1].Value } else { $null }
$lastSlot = if ($slots.Count) { $slots[$slots.Count - 1].Groups[1].Value } else { $null }
$logStart = if ($times.Count) { $times[0].Groups[1].Value } else { $null }
$logEnd = if ($times.Count) { $times[$times.Count - 1].Groups[1].Value } else { $null }

$packVersion = $null
$packPath = Join-Path $GamePath "TEST_PACK_VERSION.txt"
if (Test-Path -LiteralPath $packPath -PathType Leaf) {
    $match = [regex]::Match((Get-Content -LiteralPath $packPath -Raw), '(?m)^Client\s+([0-9A-Za-z._-]+)')
    if ($match.Success) { $packVersion = $match.Groups[1].Value }
}
$mismatch = ($null -ne $runtimeVersion -and $null -ne $packVersion -and $runtimeVersion -ne $packVersion)
$logInfo = Get-Item -LiteralPath $log
$ageMinutes = [math]::Round(((Get-Date).ToUniversalTime() - $logInfo.LastWriteTimeUtc).TotalMinutes, 1)

$scoutEventCount = $null
$scoutPath = Join-Path $GamePath "reframework\data\MHWildsAP_step16_multiplayer_quest_scout.json"
if (Test-Path -LiteralPath $scoutPath -PathType Leaf) {
    try {
        $scout = Get-Content -LiteralPath $scoutPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $scoutEventCount = if ($null -eq $scout.events) { 0 } else { @($scout.events).Count }
    } catch {
        Write-Warning "Could not inspect multiplayer scout events: $_"
    }
}
$info = [ordered]@{
    schema_version = 1
    collected_at_utc = (Get-Date).ToUniversalTime().ToString("o")
    log_last_write_utc = $logInfo.LastWriteTimeUtc.ToString("o")
    log_age_minutes = $ageMinutes
    log_first_timestamp = $logStart
    log_last_timestamp = $logEnd
    log_client_version = $runtimeVersion
    installed_test_pack_version = $packVersion
    client_pack_version_mismatch = $mismatch
    connected_slot_in_log = $lastSlot
    multiplayer_scout_event_count = $scoutEventCount
    collected_files = @($present)
    missing_files = @($missing)
}
$infoPath = Join-Path $output "MHWildsAP_MULTI_COLLECTION_INFO.json"
$info | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $infoPath -Encoding UTF8
Write-Host "[INFO] Client=$runtimeVersion Pack=$packVersion Slot=$lastSlot ScoutEvents=$scoutEventCount LogAgeMinutes=$ageMinutes"
if ($mismatch) {
    Write-Warning "Runtime client and installed test pack differ. Reinstall the same pack on both PCs, then restart the game."
}
if ($ageMinutes -gt 30) {
    Write-Warning "Log not updated for over 30 minutes; verify this archive covers the intended test session."
}
Write-Host "[OK] $infoPath"

$archive = "$output.zip"
Compress-Archive -LiteralPath $output -DestinationPath $archive -CompressionLevel Optimal -Force
Write-Host "[OK] Upload this archive: $archive"
