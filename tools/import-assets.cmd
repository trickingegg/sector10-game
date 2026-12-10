@echo off
rem Double-click: pull new images/sounds into Godot.
rem Creates .import files and .godot/imported; without them load() returns null.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0import-assets.ps1"
if errorlevel 1 pause
