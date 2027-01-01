# 006. Two homes connect directly, by a code

Status: accepted

## Context

Two players in different homes should play without opening a port, renting a server or installing another program. The app already holds a whole
room: the in-app relay of a Local game ([003](003-two-relays-one-test-suite.md)). That relay trusts the home network and must never face the internet.

## Decision

The relay stays closed to the outside, and a sealed line between the two apps carries the guest's connections to it (`portal/project/far_link.gd`). To
the mod and to the protocol it is a Local game at an address of the guest's own device.

1. **The code** (`far_code.gd`): 56 random bits and a 4-bit check, as `K7PM-4XQ2-HT9C`. Everything else is derived from it: the name of the mailbox and every key.
2. **The mailbox** (`far_mailbox.gd`): a topic of ntfy.sh, where each side leaves its addresses. The notes are encrypted and authenticated; the service
   sees only random-looking text and who reads the topic.
3. **The way through**: each side asks two STUN servers which address its router gives it, offers its home, IPv6 and UPnP addresses too, and both
   send signed probes to all of them at once. When one router gives every destination another port, that side opens 200 ports and the other tries ports at random.
4. **The line**: the port that worked becomes an ENet connection. Each packet is encrypted (AES-256-CBC, HMAC-SHA-256) with keys of that meeting only, and
   numbered, so none can be repeated or left out. Only one guest is let in.
5. **Coming back**: when the line is lost both sides leave new notes under the same code and do 3 and 4 again. The room waits in the relay and the mod reconnects as in any Local game.

## Consequences

- No server of ours to run or to pay for. ntfy.sh and the STUN servers are others': when they are down, no new line can be made (one that is open goes on).
- Two routers that both change the port per destination cannot be joined. The page says so; there is no fallback through a server.
- The partner sees the player's internet address.
- Checks: `portal/far.test.mjs` (the line), `portal/far-play.test.mjs` (two apps on a real ROM), `portal/far-homes.sh` (two homes behind simulated routers, with
  delay and loss; Linux only).

The scheme follows Mario Party Trinity Online (by GuilhermeRosini) and the room codes of drwienerful, both GPL-3.0-or-later, written anew here.
