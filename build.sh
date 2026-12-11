#!/usr/bin/env sh
# Builds dist/djrtykow_better_anchor_mod.zip, ready to drop into BeamNG's mods folder.
set -e
cd "$(dirname "$0")"
mkdir -p dist
rm -f dist/djrtykow_better_anchor_mod.zip
zip -r -X dist/djrtykow_better_anchor_mod.zip lua scripts settings ui
