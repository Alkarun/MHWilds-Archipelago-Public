@echo off
setlocal

rem Update Player 2 directly from the checked-out private GitHub repository.
rem Requires a local checkout of step16/gameplay-progression-polish.
rem Usage: update_player2.cmd -GamePath "D:\SteamLibrary\steamapps\common\MonsterHunterWilds"

if /I not "%~1"=="-GamePath" (
    echo [STOP] Usage: update_player2.cmd -GamePath "X:\SteamLibrary\steamapps\common\MonsterHunterWilds"
    exit /b 2
)
if "%~2"=="" (
    echo [STOP] Missing Monster Hunter Wilds game folder.
    exit /b 2
)
if not exist "%~2\MonsterHunterWilds.exe" (
    echo [STOP] MonsterHunterWilds.exe not found in "%~2".
    exit /b 2
)

echo [P2] Updating from GitHub, installing current AP runtime and boot-time Bazaar asset.
rem -CleanDebugData affects scout outputs, never AP item/check journals.
call "%~dp0update_local_test.cmd" -GenerateBazaarStatic -InstallStep16MultiplayerScout -InstallStep16BazaarScout -CleanDebugData %*
exit /b %ERRORLEVEL%
