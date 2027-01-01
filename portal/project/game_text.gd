# SPDX-License-Identifier: GPL-3.0-or-later

## The language of the game's own texts: the app's. lua/lib/translation.lua puts the translation in the running game's memory, for the
## games and languages it has one for; anything else keeps the texts of the ROM.
extends RefCounted

const Lang := preload("res://lang.gd")

var _told := ""


static func lua_call(code: String) -> String:
	return "if coop and coop.language then coop.language('%s') end" % code


## Every frame while a game runs: tells each game once, and again when the app's language changes
func tick(core: Object) -> void:
	var now := "%d %s" % [core.get_instance_id(), Lang.code]
	if now == _told:
		return
	_told = now
	core.run_lua(lua_call(Lang.code))
