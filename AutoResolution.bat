@echo off
:: ============================================================
::  JinOnline Auto Resolution Configurator
::  Works on any Windows machine (no Python needed)
::  - Detects screen resolution
::  - Generates GUI.ini with correct UI positioning
::  - Fixes DPI scaling for sharp rendering
:: ============================================================
title JinOnline Auto Resolution Setup
PowerShell -NoProfile -ExecutionPolicy Bypass -File "%~dp0AutoResolution.ps1"
if %ERRORLEVEL% NEQ 0 (
    echo.
    echo [ERROR] Script failed. Make sure PowerShell is available.
    pause
)
