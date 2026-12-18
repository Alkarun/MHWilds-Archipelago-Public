from __future__ import annotations

import hashlib
import json
import re
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"
CLIENT = (ROOT / "client/MHWildsAP.lua").read_text(encoding="utf-8")
MATCH = re.search(r'CLIENT_VERSION\s*=\s*"([^"]+)"', CLIENT)
if MATCH is None:
    raise RuntimeError("Could not read runtime version from MHWildsAP.lua")
VERSION = MATCH.group(1)
OUTPUT = DIST / f"MHWildsAP-TransitionLab-v{VERSION}.zip"
SHA = OUTPUT.with_suffix(".zip.sha256")
EPOCH = (1980, 1, 1, 0, 0, 0)

FILES = {
    "debug_tools/step16_transition_lab.lua":
        "reframework/autorun/MHWildsAP_Step16TransitionLab.lua",
    "debug_tools/step16_transition_scout.lua":
        "reframework/autorun/MHWildsAP_Step16TransitionScout.lua",
    "debug_tools/step16_transition_inspector.lua":
        "reframework/autorun/MHWildsAP_Step16TransitionInspector.lua",
    "debug_tools/step16_story_rail_lab.lua":
        "reframework/autorun/MHWildsAP_Step16StoryRailsLab.lua",
    "docs/TRANSITION_LAB.md": "TRANSITION_LAB_GUIDE.md",
}


def add(archive: zipfile.ZipFile, target: str, data: bytes) -> None:
    info = zipfile.ZipInfo(target, EPOCH)
    info.compress_type = zipfile.ZIP_DEFLATED
    info.external_attr = 0o644 << 16
    archive.writestr(info, data)


COLLECT_CMD = r"""@echo off
setlocal
set "GAME=%~dp0"
if not exist "%GAME%reframework\autorun\MHWildsAP_Step16TransitionLab.lua" (
  echo [STOP] Extract the Transition Lab ZIP to the MonsterHunterWilds game root.
  pause
  exit /b 2
)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%GAME%COLLECT_TRANSITION_RESULTS.ps1" -GamePath "%GAME%."
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" echo [STOP] Transition collection failed: %RC%
pause
exit /b %RC%
"""

COLLECT_PS = r"""param(
    [string]$GamePath = (Resolve-Path "$PSScriptRoot\.").Path
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path $GamePath).Path
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$desktop = [Environment]::GetFolderPath('Desktop')
if ([string]::IsNullOrWhiteSpace($desktop)) { $desktop = $env:USERPROFILE }
$name = "MHWildsAP_TransitionLab_$stamp"
$folder = Join-Path $desktop $name
New-Item -ItemType Directory -Force $folder | Out-Null
$wanted = @(
    're2_framework_log.txt',
    'reframework\data\MHWildsAP_step16_transition_lab.json',
    'reframework\data\MHWildsAP_step16_transition_scout.json',
    'reframework\data\MHWildsAP_step16_transition_inspector.json',
    'reframework\data\MHWildsAP_step16_story_rails.json'
)
$copies = 0
foreach ($relative in $wanted) {
    $source = Join-Path $root $relative
    if (Test-Path $source -PathType Leaf) {
        Copy-Item $source (Join-Path $folder (Split-Path $source -Leaf)) -Force
        Write-Host "[OK] $relative"
        $copies++
    } else {
        Write-Host "[MISSING] $relative"
    }
}
if ($copies -eq 0) { throw 'No transition logs found; launch Wilds first.' }
$zip = "$folder.zip"
Compress-Archive -Path (Join-Path $folder '*') -DestinationPath $zip -Force
Write-Host "Results ZIP: $zip"
"""


def main() -> None:
    DIST.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(OUTPUT, "w") as archive:
        for source, target in FILES.items():
            add(archive, target, (ROOT / source).read_bytes())
        add(archive, "COLLECT_TRANSITION_RESULTS.cmd", COLLECT_CMD.encode("utf-8"))
        add(archive, "COLLECT_TRANSITION_RESULTS.ps1", COLLECT_PS.encode("utf-8"))
    digest = hashlib.sha256(OUTPUT.read_bytes()).hexdigest()
    SHA.write_text(f"{digest}  {OUTPUT.name}\n", encoding="utf-8")
    print(f"Transition Lab: {OUTPUT}")
    print(f"SHA256: {digest}")


if __name__ == "__main__":
    main()
