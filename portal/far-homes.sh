#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later

# Two homes on one Linux computer, each behind a router of its own (network namespaces, no administrator): does the line of far_link.gd get
# through, and does it come back? Nothing leaves this computer. Needs ip, tc, nft and a kernel that lets a user make namespaces.
# Usage: GODOT=<godot> portal/far-homes.sh [kind of the first router] [kind of the second] [seconds] [cut]
#   kinds: cone (one port for every destination, as in most homes), symmetric (another port each); cut: the line is broken for 12 s half way
set -eu
A=${1:-cone}; B=${2:-cone}; S=${3:-25}; CUT=${4:-}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
if [ -z "${FAR_INSIDE:-}" ]; then FAR_INSIDE=1 exec unshare -Urnm "$0" "$@"; fi
W=$(mktemp -d); mount -t tmpfs none /run; mkdir -p /run/netns
trap 'kill $(jobs -p) 2>/dev/null; wait 2>/dev/null; rm -rf "$W"' EXIT
ip link set lo up
ip link add name net0 type bridge; ip link set net0 up; ip addr add 203.0.113.1/24 dev net0; ip addr add 203.0.113.2/24 dev net0
home() { # name, public address, home network, kind
  ip netns add "r$1"; ip netns add "h$1"
  ip link add "w$1" type veth peer name wan netns "r$1"; ip link set "w$1" master net0 up
  ip -n "r$1" link add lan type veth peer name eth0 netns "h$1"
  ip -n "r$1" addr add "$2/24" dev wan; ip -n "r$1" addr add "$3.1/24" dev lan; ip -n "h$1" addr add "$3.5/24" dev eth0
  ip -n "r$1" link set wan up; ip -n "r$1" link set lan up; ip -n "h$1" link set eth0 up; ip -n "h$1" link set lo up
  ip -n "h$1" route add default via "$3.1"
  ip netns exec "r$1" sysctl -qw net.ipv4.ip_forward=1
  local how=masquerade; [ "$4" = symmetric ] && how='masquerade random,fully-random'
  ip netns exec "r$1" nft -f - <<NFT
table ip nat {
  chain out {
    type nat hook postrouting priority 100
    oifname "wan" $how
  }
}
table ip filter {
  chain itself {
    type filter hook input priority 0; policy accept
    iifname "wan" ct state new drop
  }
  chain passing {
    type filter hook forward priority 0; policy drop
    iifname "lan" accept
    ct state established,related accept
  }
}
NFT
  tc -n "r$1" qdisc add dev wan root netem delay 35ms 8ms loss 2% # a fair line in Brazil, and some loss
}
home a 203.0.113.10 192.168.0 "$A"; home b 203.0.113.20 192.168.1 "$B"
node --input-type=module -e "
import { mailbox, stun } from '$ROOT/portal/far-stand-ins.mjs';
await mailbox({ host: '203.0.113.1', port: 8080 }); await stun({ host: '203.0.113.1', port: 3478 }); await stun({ host: '203.0.113.2', port: 3478 });" &
sleep 0.7
side() { # home, role
  env HOME="$W" XDG_DATA_HOME="$W/$1" XDG_CONFIG_HOME="$W/$1" FAR_ROLE="$2" FAR_CODE_FILE="$W/code" FAR_SECONDS="$S" COOP_FAR_MAILBOX=http://203.0.113.1:8080 \
    COOP_FAR_STUN=203.0.113.1:3478,203.0.113.2:3478 COOP_FAR_UPNP=0 \
    ip netns exec "h$1" "$GODOT" --headless --path "$ROOT/portal/project" --script res://tests/far_peer.gd 2>&1 | grep --line-buffered -E "HOMES|ERROR|error" &
}
side a h
while [ ! -s "$W/code" ]; do sleep 0.1; done
side b g
if [ -n "$CUT" ]; then
  sleep $((S / 3)); echo "HOMES -- cut"; ip link set wb down; sleep 12; ip link set wb up; echo "HOMES -- back"
fi
wait %2 %3 2>/dev/null || true
