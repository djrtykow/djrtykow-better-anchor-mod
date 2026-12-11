# Builds dist\djrtykow_better_anchor_mod.zip, ready to drop into BeamNG's mods folder.
Set-Location $PSScriptRoot
New-Item -ItemType Directory -Force dist | Out-Null
Remove-Item dist\djrtykow_better_anchor_mod.zip -ErrorAction SilentlyContinue
Compress-Archive -Path lua, scripts, settings, ui -DestinationPath dist\djrtykow_better_anchor_mod.zip
