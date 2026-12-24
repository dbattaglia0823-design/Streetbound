# Optional offline preparation for Windows source/editor builds. Rebuild after
# changing art, import settings, or upgrading Godot. Never touches save data.
param([Parameter(Mandatory=$true)][string]$Godot)
$ErrorActionPreference = 'Stop'
$Engine = (Resolve-Path -LiteralPath $Godot).Path
$Project = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
Push-Location -LiteralPath $Project
try {
    & $Engine --headless --path $Project --editor --import --quit
    if ($LASTEXITCODE -ne 0) { throw 'Godot import failed.' }
    & $Engine --headless --path $Project --script res://tools/prepare_scenery.gd
    if ($LASTEXITCODE -ne 0) { throw 'Scenery preparation failed. Source art remains usable.' }
} finally {
    Pop-Location
}
