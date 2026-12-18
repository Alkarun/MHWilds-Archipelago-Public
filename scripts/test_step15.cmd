@echo off
setlocal
cd /d "%~dp0.."

echo [Step 15] Installing current production client and building APWorld...
call scripts\update_local_test.cmd -BuildAPWorld
if errorlevel 1 exit /b %errorlevel%

echo.
echo [Step 15] Checking Python test dependency...
python -c "import pytest" >NUL 2>NUL
if errorlevel 1 (
    echo pytest is not installed for this Python. Installing it for the current user...
    python -m pip install --user pytest
    if errorlevel 1 (
        echo.
        echo Could not install pytest automatically.
        echo Run: python -m pip install --user pytest
        exit /b 1
    )
) else (
    echo pytest is available.
)

echo.
echo [Step 15] Running release preflight...
python scripts\release_preflight.py
if errorlevel 1 exit /b %errorlevel%

echo.
echo [Step 15] Verifying generated SHA-256 manifest...
call scripts\verify_release.cmd
if errorlevel 1 exit /b %errorlevel%

echo.
echo Step 15 local preflight complete.
echo Next live test: docs\NETWORK_SMOKE_TEST.md
