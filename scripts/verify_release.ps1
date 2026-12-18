param(
    [string]$ReleaseDir = (Join-Path $PSScriptRoot "..\dist\release"),
    [string]$ChecksumFile = ""
)

$ErrorActionPreference = "Stop"

$ReleaseDir = (Resolve-Path $ReleaseDir).Path

if ([string]::IsNullOrWhiteSpace($ChecksumFile)) {
    $files = @(Get-ChildItem -Path $ReleaseDir -Filter "SHA256-*.txt" -File | Sort-Object LastWriteTimeUtc -Descending)
    if ($files.Count -eq 0) {
        throw "No SHA256-*.txt file found in $ReleaseDir"
    }
    $ChecksumFile = $files[0].FullName
} else {
    $ChecksumFile = (Resolve-Path $ChecksumFile).Path
}

Write-Host "Verifying release artifacts"
Write-Host "Release dir: $ReleaseDir"
Write-Host "Checksums:   $ChecksumFile"
Write-Host ""

$failed = $false
$rows = Get-Content $ChecksumFile | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }

foreach ($row in $rows) {
    if ($row -notmatch '^([0-9a-fA-F]{64})  (.+)$') {
        throw "Invalid checksum row: $row"
    }

    $expected = $Matches[1].ToLowerInvariant()
    $name = $Matches[2]
    $path = Join-Path $ReleaseDir $name

    if (-not (Test-Path $path -PathType Leaf)) {
        Write-Host "[MISSING] $name"
        $failed = $true
        continue
    }

    $actual = (Get-FileHash -Path $path -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -eq $expected) {
        Write-Host "[OK]      $name"
    } else {
        Write-Host "[MISMATCH] $name"
        Write-Host "  expected: $expected"
        Write-Host "  actual:   $actual"
        $failed = $true
    }
}

if ($failed) {
    throw "Release checksum verification failed."
}

Write-Host ""
Write-Host "All release SHA-256 checksums match."
