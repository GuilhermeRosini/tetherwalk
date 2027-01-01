#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# The downloads of this fork, for Linux and Windows (x86_64), from this source tree. Like portal/local-build.sh it needs no export
# templates: this tree's project and lua/ go into the official release of the same extension. No ROM and no save ever goes in.
# Usage: GODOT=<godot 4.7.2> sh portal/local-release.sh <version> <official Linux folder> <official Windows folder>
#   -> portal/dist/TetherwalkOnline-v<version>-linux-x64.tar.gz, -windows-x64.zip and SHA256SUMS.txt
# What a player sees in each: the program to open and the folder arquivos/. The emulator's library has to be beside the program, so it is
# hidden: a name with a dot on Linux; on Windows the attribute, in the zip and again at the first start (portal/project/self_update.gd).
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
trap 'rm -rf "$WORK"' EXIT
# a copy of the project: what a download changes in it never reaches the source tree
PROJECT="$WORK/src/portal/project"
mkdir -p "$WORK/src/portal"
git -C "$ROOT" archive HEAD portal/project | tar -C "$WORK/src" -xf -
SO=libmgba_godot.linux.template_release.x86_64.so
sed -i "s|res://bin/$SO|res://bin/.$SO|" "$PROJECT/mgba.gdextension"
grep -q "res://bin/.$SO" "$PROJECT/mgba.gdextension" || { echo "no $SO in mgba.gdextension" >&2; exit 1; }
printf '%s %s\n' "$(git -C "$ROOT" rev-list --count HEAD)" "$(git -C "$ROOT" rev-parse --short HEAD)" >"$PROJECT/build.txt"

# a download of this fork looks for the next ones here (portal/project/self_update.gd)
printf 'online %s %s\n' "${REPO:-GuilhermeRosini/tetherwalk}" "$VERSION" >"$PROJECT/update.txt"

# one <official folder> <program> <export preset> <how to open it>
one() {
  rm -rf "$PROJECT/notices"
  mkdir -p "$PROJECT/notices/licenses"
  cp "$1/NOTICE.txt" "$PROJECT/notices/"
  cp "$1"/licenses/*.txt "$PROJECT/notices/licenses/"
  rm -rf "$WORK/app.pck" "${WORK:?}/$NAME"
  "$GODOT" --headless --path "$PROJECT" --import >"$WORK/log" 2>&1 || { tail -n 20 "$WORK/log" >&2; exit 1; }
  "$GODOT" --headless --path "$PROJECT" --export-pack "$3" "$WORK/app.pck" >"$WORK/log" 2>&1 || true
  [ -s "$WORK/app.pck" ] || { tail -n 20 "$WORK/log" >&2; exit 1; }
  cp -R "$1" "$WORK/$NAME"
  python3 "$P/put-project.py" "$WORK/$NAME/$2" "$WORK/app.pck"
  in="$WORK/$NAME/arquivos"
  mkdir "$in"
  mv "$WORK/$NAME/licenses" "$WORK/$NAME/NOTICE.txt" "$in/"
  rm -rf "$WORK/$NAME/lua"
  cp -R "$ROOT/lua" "$in/lua"
  rm -rf "$in/lua/test"
  cp "$ROOT/LICENSE" "$in/"
  if [ -f "$WORK/$NAME/$SO" ]; then mv "$WORK/$NAME/$SO" "$WORK/$NAME/.$SO"; fi
  if [ -f "$WORK/$NAME/Tetherwalk.sh" ]; then # the launcher that names what this Linux lacks
    sed 's|^cd "$(dirname "$0")" |cd "$(dirname "$0")/.." |' "$WORK/$NAME/Tetherwalk.sh" >"$in/se-nao-abrir.sh"
    grep -q '/\.\." || exit 1' "$in/se-nao-abrir.sh" || { echo "the launcher of $1 has changed" >&2; exit 1; }
    chmod +x "$in/se-nao-abrir.sh"
    rm "$WORK/$NAME/Tetherwalk.sh"
  fi
  seen=$(cd "$WORK/$NAME" && ls | grep -v '\.dll$' | tr '\n' ' ')
  [ "$seen" = "$2 arquivos " ] || [ "$seen" = "arquivos $2 " ] || { echo "more than the program and arquivos/ in the download: $seen" >&2; exit 1; }
  cat >"$in/LEIA-ME.txt" <<TXT
Tetherwalk Online v$VERSION ($(git -C "$ROOT" rev-parse --short HEAD)), fork do Tetherwalk

1. $4
2. Deixe a pasta "arquivos" junto do programa: o jogo precisa dela. Há também um arquivo escondido (libmgba_godot); não o apague.
3. Para atualizar depois, clique em "Atualizar" na primeira tela: não precisa baixar de novo.
4. Escolha o jogo e mostre a sua própria ROM. Nenhuma ROM vem aqui. Por enquanto, o recomendado é o Emerald em inglês (EUA/Europa).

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
one "$LINUX" Tetherwalk.x86_64 Linux 'Extraia a pasta e abra Tetherwalk.x86_64. Se não abrir, execute arquivos/se-nao-abrir.sh: ele diz o que falta neste Linux.'
tar -C "$WORK" --owner=0 --group=0 --numeric-owner -czf "$OUT/$NAME-v$VERSION-linux-x64.tar.gz" "$NAME"
one "$WINDOWS" Tetherwalk.exe 'Windows Desktop' 'Extraia a pasta inteira e abra Tetherwalk.exe. O programa não é assinado: se o Windows avisar, "Mais informações" e "Executar assim mesmo".'
sed -i 's/$/\r/' "$WORK/$NAME/arquivos/LEIA-ME.txt"
python3 - "$WORK" "$NAME" "$OUT/$NAME-v$VERSION-windows-x64.zip" <<'PY'
import os
import sys
import zipfile
top = os.path.join(sys.argv[1], sys.argv[2])
with zipfile.ZipFile(sys.argv[3], "w", zipfile.ZIP_DEFLATED) as z:
    for folder, dirs, files in os.walk(top):
        dirs.sort()
        for name in sorted(files):
            path = os.path.join(folder, name)
            info = zipfile.ZipInfo.from_file(path, os.path.relpath(path, sys.argv[1]))
            info.compress_type = zipfile.ZIP_DEFLATED
            if name.endswith(".dll"):
                info.create_system = 0  # as made on Windows: its attributes are read
                info.external_attr = 0x22  # hidden, archive
            with open(path, "rb") as f:
                z.writestr(info, f.read())
PY
(cd "$OUT" && sha256sum "$NAME"-* >SHA256SUMS.txt && cat SHA256SUMS.txt)
