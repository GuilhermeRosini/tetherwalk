# SPDX-License-Identifier: GPL-3.0-or-later

## The fast-forward of a room: it runs only once every player has asked for the same speed, and ends for all when one goes back to x1.
## Pure decisions, no scene: game_flow.gd gives them what this player chose (`own`) and the slowest (`lo`) and fastest (`hi`) wish of the
## partners (the client's x.fl and x.fp; 0 while there is no partner), and shows what they say.
extends RefCounted

const Portal := preload("res://portal.gd")
const ASK_MS := 600 # a partner's wish has to last this long before it is told: a speed passed over on the way to another is no request

var agreed := false
var _met := false # a partner was there once in this game
var _told := 1    # the wish of the partner's that was told last
var _hi := 1
var _since := 0


## The speed after a press of the Speed key
func press(own: int, hi: int) -> int:
	if agreed:
		return 1
	return hi if hi > 1 and hi != own else Portal.next_speed(own)


## Every tick: {own, say}; `say` is "" or "ask" (a partner wants `hi`), "on" (everyone agreed), "off" (back to x1)
func step(own: int, lo: int, hi: int, now: int) -> Dictionary:
	if lo <= 0:
		agreed = false
		_told = 1
		_hi = 1
		return {"own": own, "say": ""}
	if not _met: # a room starts at the normal speed, whatever was chosen while playing alone
		_met = true
		return {"own": 1, "say": ""}
	if hi != _hi:
		_hi = hi
		_since = now
	if agreed:
		if own == 1: # this player ended it: the partner's game follows in a moment, and that is no request
			agreed = false
			_told = hi
			return {"own": 1, "say": "off"}
		if lo < own:
			agreed = lo > 1
			return {"own": lo, "say": "" if agreed else "off"}
	elif own > 1 and lo == own and hi == own:
		agreed = true
		_told = own
		return {"own": own, "say": "on"}
	if hi <= 1:
		_told = 1
	elif hi != own and hi != _told and now - _since >= ASK_MS:
		_told = hi
		return {"own": own, "say": "ask"}
	return {"own": own, "say": ""}
