# Builds dist\speed_limit_display.zip, ready to drop into BeamNG's mods folder.
Set-Location $PSScriptRoot
New-Item -ItemType Directory -Force dist | Out-Null
Remove-Item dist\speed_limit_display.zip -ErrorAction SilentlyContinue
Compress-Archive -Path lua, scripts, settings, ui -DestinationPath dist\speed_limit_display.zip
