@echo off
rem Clip Studio Russian patch: runs the installer with no setup needed.
chcp 65001 >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0installer\clipstudio-ru.ps1" %*
