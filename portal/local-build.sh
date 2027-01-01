#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# Linux x86_64: a playable copy of this source tree in Jogo/ (git-ignored), with a launcher to double-click. It needs no export
# templates: it takes an official Linux release of the same extension and puts this tree's project and lua/ in it.
# Usage: GODOT=<godot 4.7.2> sh portal/local-build.sh <folder of the official release, the one with Tetherwalk.x86_64> [version, for the Update button]
set -eu

P=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$P")
BASE=${1:?the folder of the official Linux release}
GODOT=${GODOT:-$(command -v godot || true)}
OUT="$ROOT/Jogo"
[ -x "$GODOT" ] || { echo "missing Godot: $GODOT (set GODOT)" >&2; exit 1; }
[ -f "$BASE/Tetherwalk.x86_64" ] || { echo "no Tetherwalk.x86_64 in $BASE" >&2; exit 1; }

WORK=$(mktemp -d)
trap 'rm -rf "$WORK" "$P/project/notices"; rm -f "$P/project/build.txt" "$P/project/update.txt"' EXIT
printf '%s %s\n' "$(git -C "$ROOT" rev-list --count HEAD)" "$(git -C "$ROOT" rev-parse --short HEAD)" >"$P/project/build.txt"
# with a version, the copy looks for newer downloads and replaces itself (portal/project/self_update.gd)
[ -z "${2:-}" ] || printf 'online %s %s\n' "${REPO:-GuilhermeRosini/tetherwalk}" "$2" >"$P/project/update.txt"
mkdir -p "$P/project/notices/licenses"
cp "$BASE/NOTICE.txt" "$P/project/notices/"
cp "$BASE"/licenses/*.txt "$P/project/notices/licenses/"
"$GODOT" --headless --path "$P/project" --import >"$WORK/import.log" 2>&1 || { tail -n 20 "$WORK/import.log" >&2; exit 1; }
"$GODOT" --headless --path "$P/project" --export-pack Linux "$WORK/app.pck" >"$WORK/export.log" 2>&1 || true
[ -s "$WORK/app.pck" ] || { tail -n 20 "$WORK/export.log" >&2; exit 1; }

cp -R "$BASE" "$WORK/app"
# The project sits at the end of the executable: <project> <its size, 8 bytes> "GDPC"
python3 "$P/put-project.py" "$WORK/app/Tetherwalk.x86_64" "$WORK/app.pck"
rm -rf "$WORK/app/lua"
cp -R "$ROOT/lua" "$WORK/app/lua"
rm -rf "$WORK/app/lua/test"
cp "$P/play-local.sh" "$WORK/app/Jogar.sh"
cp "$P/project/icon.png" "$WORK/app/icone.png"
chmod +x "$WORK/app/Jogar.sh"
rm -rf "$OUT"
mv "$WORK/app" "$OUT"

cat >"$ROOT/Jogar Pokemon Online.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Pokémon Online (Tetherwalk)
Comment=Pokémon em dupla
Exec="$OUT/Jogar.sh"
Path=$OUT
Icon=$OUT/icone.png
Terminal=false
Categories=Game;
DESKTOP
chmod +x "$ROOT/Jogar Pokemon Online.desktop"
echo "ready: $OUT"
