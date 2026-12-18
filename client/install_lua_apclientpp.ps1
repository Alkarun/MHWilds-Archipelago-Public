param(
    [string]$GamePath = (Get-Location).Path,
    [ValidateSet("ucrt64-static", "mingw64-static", "clang64-static")]
    [string]$Variant = "ucrt64-static"
)

$ErrorActionPreference = "Stop"

$Version = "v0.6.5"
$ArchiveUrl = "https://github.com/black-sliver/lua-apclientpp/releases/download/$Version/lua54.7z"
$ExpectedSha256 = "c0dd6596f876521a031d85aec2408e1150e037ee3ec0865b07f0a8bdbbd646e5"

$GamePath = (Resolve-Path $GamePath).Path
$GameExe = Join-Path $GamePath "MonsterHunterWilds.exe"
if (-not (Test-Path $GameExe)) {
    throw "MonsterHunterWilds.exe not found in: $GamePath"
}

$TempRoot = Join-Path $env:TEMP "MHWildsAP-lua-apclientpp-$Version"
$Archive = Join-Path $TempRoot "lua54.7z"
$Extracted = Join-Path $TempRoot "extracted"

Remove-Item $TempRoot -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Path $Extracted -Force | Out-Null

Write-Host "Downloading lua-apclientpp $Version (Lua 5.4)..."
Invoke-WebRequest -Uri $ArchiveUrl -OutFile $Archive

$ActualSha256 = (Get-FileHash $Archive -Algorithm SHA256).Hash.ToLowerInvariant()
if ($ActualSha256 -ne $ExpectedSha256) {
    throw "SHA256 mismatch. Expected $ExpectedSha256, got $ActualSha256"
}
Write-Host "Archive SHA256 verified."

$SevenZip = Get-Command 7z.exe -ErrorAction SilentlyContinue
if ($SevenZip) {
    & $SevenZip.Source x $Archive "-o$Extracted" -y | Out-Null
} else {
    $Tar = Get-Command tar.exe -ErrorAction SilentlyContinue
    if (-not $Tar) {
        throw "Neither 7z.exe nor tar.exe was found. Extract lua54.7z manually."
    }
    & $Tar.Source -xf $Archive -C $Extracted
    if ($LASTEXITCODE -ne 0) {
        throw "tar.exe could not extract the .7z archive. Install 7-Zip and run again."
    }
}

$WantedDirName = "lua54-$Variant"
$Candidate = Get-ChildItem $Extracted -Recurse -Filter "lua-apclientpp.dll" |
    Where-Object { $_.Directory.Name -eq $WantedDirName } |
    Select-Object -First 1

if (-not $Candidate) {
    $Available = Get-ChildItem $Extracted -Recurse -Filter "lua-apclientpp.dll" |
        ForEach-Object { $_.Directory.Name } |
        Sort-Object -Unique
    throw "Variant $WantedDirName not found. Available: $($Available -join ', ')"
}

$Destination = Join-Path $GamePath "lua-apclientpp.dll"
Copy-Item $Candidate.FullName $Destination -Force
Write-Host "Installed: $Destination"
Write-Host "Variant: $WantedDirName"

$License = Get-ChildItem $Extracted -Recurse -Filter "lua-apclientpp-license.txt" | Select-Object -First 1
if ($License) {
    Copy-Item $License.FullName (Join-Path $GamePath "lua-apclientpp-license.txt") -Force
}

Write-Host "Done. Launch Wilds and open REFramework -> Monster Hunter Wilds Archipelago."
