@echo off
:: ============================================================
::  JinOnline Client Updater - Easy Launcher  v3.0
::  Pulls updates from GitHub Releases
::  Compatible with Windows 7, 8, 10, 11
:: ============================================================
title JinOnline Client Updater

:: Check if PowerShell is available
where PowerShell >nul 2>&1
if errorlevel 1 (
    echo.
    echo  ERROR: PowerShell is not installed or not in PATH.
    echo  Please install Windows Management Framework 5.1:
    echo  https://aka.ms/wmf5download
    echo.
    pause
    exit /b 1
)

echo.
echo  ================================================
echo   JinOnline Client Updater
echo   Source: github.com/aimanmail/jinonline_client
echo  ================================================
echo.
echo  [1] Check GitHub for new updates (recommended)
echo  [2] Paste a patch URL (Google Drive or direct link)
echo  [3] Rollback to a previous backup
echo  [4] View patch history
echo  [5] Clean old backups
echo  [6] Exit
echo.
set /p choice="Enter choice (1-6): "

if "%choice%"=="1" (
    PowerShell -NoProfile -ExecutionPolicy Bypass -File "%~dp0UpdateClient.ps1" -AutoCheck
) else if "%choice%"=="2" (
    PowerShell -NoProfile -ExecutionPolicy Bypass -File "%~dp0UpdateClient.ps1"
) else if "%choice%"=="3" (
    PowerShell -NoProfile -ExecutionPolicy Bypass -File "%~dp0UpdateClient.ps1" -Rollback
) else if "%choice%"=="4" (
    PowerShell -NoProfile -ExecutionPolicy Bypass -File "%~dp0UpdateClient.ps1" -ShowHistory
) else if "%choice%"=="5" (
    PowerShell -NoProfile -ExecutionPolicy Bypass -File "%~dp0UpdateClient.ps1" -CleanBackups
) else (
    exit
)
