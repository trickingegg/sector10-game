# Re-import assets so Godot sees new PNG/JPG/OGG/WAV files in assets/.
# Run: double-click tools\import-assets.cmd
# Needed after adding art or audio: without import, load("res://assets/...") returns null.
# Kept ASCII-only on purpose: Windows PowerShell 5.1 reads BOM-less scripts as ANSI.

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$godot = 'G:\programs\Godot\4.7.2\Godot_v4.7.2-stable_win64_console.exe'
$log = Join-Path $root '.godot\import.log'

if (-not (Test-Path -LiteralPath $godot)) {
	Write-Host "Godot not found: $godot" -ForegroundColor Red
	exit 1
}

New-Item -ItemType Directory -Force -Path (Split-Path -Parent $log) | Out-Null

Write-Host "Importing assets in $root ..." -ForegroundColor Cyan
& $godot --headless --path $root --import *> $log
$code = $LASTEXITCODE

# Godot prints SCRIPT ERROR to stdout and may still exit with 0.
$problems = Select-String -Path $log -Pattern 'SCRIPT ERROR|Parse Error|Failed to load' -Encoding UTF8

if ($code -ne 0 -or $problems) {
	Write-Host "Import finished with errors (exit $code):" -ForegroundColor Red
	$problems | Select-Object -First 15 | ForEach-Object { Write-Host ("  " + $_.Line.Trim()) -ForegroundColor Red }
	Write-Host "Full log: $log" -ForegroundColor Yellow
	exit 1
}

$count = (Get-ChildItem -Path (Join-Path $root 'assets') -Recurse -File `
	-Include *.png, *.jpg, *.jpeg, *.ogg, *.wav -ErrorAction SilentlyContinue).Count
Write-Host "Done: $count assets in assets/, no errors." -ForegroundColor Green
exit 0
