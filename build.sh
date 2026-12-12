#!/usr/bin/env sh
# Builds dist/speed_limit_display.zip, ready to drop into BeamNG's mods folder.
set -e
cd "$(dirname "$0")"
mkdir -p dist
rm -f dist/speed_limit_display.zip
zip -r -X dist/speed_limit_display.zip lua scripts settings ui
