@echo off
setlocal

rem Run from the repository: -GamePath resolves the actual game directory.
if /I not "%~1"=="-GamePath" (
    echo [STOP] Usage: collect_multi_results.cmd -GamePath "X:\SteamLibrary\steamapps\common\MonsterHunterWilds"
    exit /b 2
)
if "%~2"=="" (
    echo [STOP] Missing Monster Hunter Wilds game folder.
    exit /b 2
)

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0collect_multi_results.ps1" %*
exit /b %ERRORLEVEL%
