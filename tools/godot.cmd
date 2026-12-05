@echo off
rem Обёртка над Godot 4.7.2 (portable, диск G). Примеры:
rem   godot.cmd                       запустить игру
rem   godot.cmd --path . -e           открыть редактор
rem   godot.cmd --headless --path . --script res://tests/run_level_checks.gd
"G:\programs\Godot\4.7.2\Godot_v4.7.2-stable_win64_console.exe" %*
