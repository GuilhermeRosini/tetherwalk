#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# The downloads of this fork, for Linux and Windows (x86_64), from this source tree. Like portal/local-build.sh it needs no export
# templates: this tree's project and lua/ go into the official release of the same extension. No ROM and no save ever goes in.
# Usage: GODOT=<godot 4.7.2> sh portal/local-release.sh <version> <official Linux folder> <official Windows folder>
#   -> portal/dist/TetherwalkOnline-v<version>-linux-x64.tar.gz, -windows-x64.zip and SHA256SUMS.txt
set -eu

P=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$P")
VERSION=${1:?the version, for example 0.1.0}
LINUX=${2:?the folder of the official Linux release}
WINDOWS=${3:?the folder of the official Windows release}
GODOT=${GODOT:-$(command -v godot || true)}
case $VERSION in *[!0-9.]*) echo "the version is numbers and dots, without a v" >&2; exit 1 ;; esac # players' copies compare it
NAME=TetherwalkOnline
OUT="$P/dist"
[ -x "$GODOT" ] || { echo "missing Godot: $GODOT (set GODOT)" >&2; exit 1; }
[ -f "$LINUX/Tetherwalk.x86_64" ] || { echo "no Tetherwalk.x86_64 in $LINUX" >&2; exit 1; }
[ -f "$WINDOWS/Tetherwalk.exe" ] || { echo "no Tetherwalk.exe in $WINDOWS" >&2; exit 1; }
[ -z "$(git -C "$ROOT" status --porcelain)" ] || { echo "commit first: the download names the commit it was made from" >&2; exit 1; }

WORK=$(mktemp -d)
trap 'rm -rf "$WORK" "$P/project/notices"; rm -f "$P/project/build.txt" "$P/project/update.txt"' EXIT
printf '%s %s\n' "$(git -C "$ROOT" rev-list --count HEAD)" "$(git -C "$ROOT" rev-parse --short HEAD)" >"$P/project/build.txt"

# a download of this fork looks for the next ones here (portal/project/self_update.gd)
printf 'online %s %s\n' "${REPO:-GuilhermeRosini/tetherwalk}" "$VERSION" >"$P/project/update.txt"

# one <official folder> <program> <export preset> <how to open it>
one() {
  rm -rf "$P/project/notices"
  mkdir -p "$P/project/notices/licenses"
  cp "$1/NOTICE.txt" "$P/project/notices/"
  cp "$1"/licenses/*.txt "$P/project/notices/licenses/"
  rm -rf "$WORK/app.pck" "${WORK:?}/$NAME"
  "$GODOT" --headless --path "$P/project" --import >"$WORK/log" 2>&1 || { tail -n 20 "$WORK/log" >&2; exit 1; }
  "$GODOT" --headless --path "$P/project" --export-pack "$3" "$WORK/app.pck" >"$WORK/log" 2>&1 || true
  [ -s "$WORK/app.pck" ] || { tail -n 20 "$WORK/log" >&2; exit 1; }
  cp -R "$1" "$WORK/$NAME"
  python3 "$P/put-project.py" "$WORK/$NAME/$2" "$WORK/app.pck"
  rm -rf "$WORK/$NAME/lua"
  cp -R "$ROOT/lua" "$WORK/$NAME/lua"
  rm -rf "$WORK/$NAME/lua/test"
  cp "$ROOT/LICENSE" "$WORK/$NAME/"
  cat >"$WORK/$NAME/LEIA-ME.txt" <<TXT
Tetherwalk Online v$VERSION ($(git -C "$ROOT" rev-parse --short HEAD)), fork do Tetherwalk

1. $4
2. Para atualizar depois, clique em "Atualizar" na primeira tela: não precisa baixar de novo.
3. Escolha o jogo e mostre a sua própria ROM. Nenhuma ROM vem aqui. Por enquanto, o recomendado é o Emerald em inglês (EUA/Europa).

Teclado: WASD anda, Shift corre, E confirma, Q volta, Tab é o Start, Caps Lock é o Select, F liga e desliga a velocidade x2.
Em dupla: no mesmo PC, no mesmo Wi-Fi, ou pela internet com um código. Os dois precisam desta mesma versão.

Código-fonte: https://github.com/GuilhermeRosini/tetherwalk/tree/v$VERSION-online
Licença: GPL-3.0-or-later (LICENSE, NOTICE.txt, licenses/)
TXT
  found=$(find "$WORK/$NAME" -type f \( -iname '*.gba' -o -iname '*.gb' -o -iname '*.gbc' -o -iname '*.sav' -o -iname '*.srm' -o -iname '*.ss[0-9]' -o -name 'portal.cfg' \))
  [ -z "$found" ] || { echo "personal files in the download: $found" >&2; exit 1; }
}

mkdir -p "$OUT"
rm -f "$OUT/$NAME"-* "$OUT/SHA256SUMS.txt"
one "$LINUX" Tetherwalk.x86_64 Linux 'Abra Tetherwalk.sh (se abrir como texto: botão direito, "Executar como programa").'
tar -C "$WORK" --owner=0 --group=0 --numeric-owner -czf "$OUT/$NAME-v$VERSION-linux-x64.tar.gz" "$NAME"
one "$WINDOWS" Tetherwalk.exe 'Windows Desktop' 'Abra Tetherwalk.exe. O programa não é assinado: se o Windows avisar, "Mais informações" e "Executar assim mesmo".'
sed -i 's/$/\r/' "$WORK/$NAME/LEIA-ME.txt"
python3 - "$WORK" "$NAME" "$OUT/$NAME-v$VERSION-windows-x64.zip" <<'PY'
import shutil
import sys
shutil.make_archive(sys.argv[3][:-4], "zip", sys.argv[1], sys.argv[2])
PY
(cd "$OUT" && sha256sum "$NAME"-* >SHA256SUMS.txt && cat SHA256SUMS.txt)
