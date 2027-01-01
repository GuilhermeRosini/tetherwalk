#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# Starts the copy made by portal/local-build.sh, with the room server of this computer: it is started when none answers on the
# port, and stopped when the game closes. Two windows, or two people, can then meet with a room code without opening anything.
cd "$(dirname "$0")" || exit 1
data="${XDG_DATA_HOME:-$HOME/.local/share}/godot/app_userdata/Tetherwalk"
if [ ! -e "$data/portal.cfg" ]; then
  mkdir -p "$data"
  printf '[portal]\n\nonline_rooms=true\n' >"$data/portal.cfg"
fi
server=
if command -v node >/dev/null 2>&1 && [ -f ../server/index.mjs ]; then
  HOST=127.0.0.1 CODE_LENGTH=6 VIEW_KEY=required node ../server/index.mjs 7777 >/dev/null 2>&1 &
  server=$!
  trap 'kill "$server" 2>/dev/null' EXIT INT TERM
fi
if [ -f Tetherwalk.sh ]; then sh ./Tetherwalk.sh "$@"; else ./Tetherwalk.x86_64 "$@"; fi # an update takes the launcher away
