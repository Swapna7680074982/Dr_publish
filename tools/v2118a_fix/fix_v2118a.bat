@echo off
setlocal EnableExtensions
title V2118A Signage Fix (Boot Animation + Clock/NTP)
cd /d "%~dp0"

set "ADB=%~dp0adb.exe"
set "ZIP=%~dp0bootanimation_stored.zip"

echo ========================================================
echo   V2118A Signage One-Time Fix Tool
echo   Fixes: 1) Stuck "Digital Signage" screen
echo          2) Broken NTP server ("time.apple.com ") and clock
echo ========================================================
echo.

if not exist "%ADB%" (
    echo [ERROR] adb.exe not found in this folder!
    echo Please extract ALL files from v2118a_fix.zip before running.
    goto :fail
)

if not exist "%ZIP%" (
    echo [ERROR] bootanimation_stored.zip not found in this folder!
    echo Please extract ALL files from v2118a_fix.zip before running.
    goto :fail
)

echo [1/5] Checking connected device...
"%ADB%" start-server >nul 2>&1

set "DEV_COUNT=0"
set "SERIAL="
for /f "skip=1 tokens=1,2" %%A in ('"%ADB%" devices') do (
    if "%%B"=="device" (
        set /a DEV_COUNT+=1
        set "SERIAL=%%A"
    ) else if "%%B"=="unauthorized" (
        echo [ERROR] Device %%A is UNAUTHORIZED.
        echo Please unlock the screen / allow USB Debugging and try again.
        goto :fail
    )
)

if "%DEV_COUNT%"=="0" (
    echo [ERROR] No Android device detected!
    echo.
    echo Please check:
    echo   - USB cable is securely connected to both laptop and board.
    echo   - Try a different USB port on the board ^(some boards have OTG/data on 1 port^).
    echo   - Board is powered ON.
    goto :fail
)

if not "%DEV_COUNT%"=="1" (
    echo [ERROR] More than one device is connected ^(%DEV_COUNT%^).
    echo Please unplug other Android phones/devices and run this again.
    goto :fail
)

echo Found device: %SERIAL%
echo.

echo [2/5] Installing permanent boot animation fix...
"%ADB%" -s "%SERIAL%" push "%ZIP%" /data/local/bootanimation.zip
if errorlevel 1 (
    echo [ERROR] Failed to push bootanimation_stored.zip!
    echo Check that this device allows ADB root access ^(eng firmware^).
    goto :fail
)
"%ADB%" -s "%SERIAL%" shell chmod 644 /data/local/bootanimation.zip
if errorlevel 1 (
    echo [ERROR] Failed to set permissions on /data/local/bootanimation.zip!
    goto :fail
)
"%ADB%" -s "%SERIAL%" shell ls -l /data/local/bootanimation.zip
echo.

echo [3/5] Fixing NTP server ^(time.google.com^) and setting clock...
"%ADB%" -s "%SERIAL%" shell settings put global ntp_server time.google.com
for /f "usebackq delims=" %%T in (`powershell -NoProfile -Command "Get-Date -Format 'MMddHHmmyyyy.ss'"`) do set "NOW_STR=%%T"
if defined NOW_STR (
    echo Setting device clock to %NOW_STR%...
    "%ADB%" -s "%SERIAL%" shell date %NOW_STR%
    "%ADB%" -s "%SERIAL%" shell hwclock -w >nul 2>&1
) else (
    echo [WARNING] Could not read laptop date automatically; NTP server was still updated.
)
echo Device date now:
"%ADB%" -s "%SERIAL%" shell date
echo.

echo [4/5] Stopping any stuck boot animation right now...
"%ADB%" -s "%SERIAL%" shell setprop ctl.stop bootanim >nul 2>&1
echo.

echo [5/5] Rebooting device to apply permanently...
"%ADB%" -s "%SERIAL%" reboot
echo.
echo ========================================================
echo   SUCCESS! The device is now rebooting.
echo   Wait 20-30 seconds for dr_publish to appear on screen.
echo   You do NOT need to run this tool again on this board
echo   ^(unless the board is factory reset^).
echo ========================================================
echo.
pause
exit /b 0

:fail
echo.
echo ========================================================
echo   FAILED - Please check the message above and try again.
echo ========================================================
echo.
pause
exit /b 1
