# SPDX-License-Identifier: GPL-3.0-or-later

# A new player joins, by the code alone, somebody who is well into the story, on a REAL ROM: this runs once as the host and once as the
# guest, each its own app (portal/newcomer.test.mjs starts both, with a stand-in mailbox). The app asks the new player for a starter, no key
# closes the question without an answer, and the one picked arrives.
# Args after "--": as check_far_play.gd, and --state=FILE, the savestate each game goes on from. SHOT=FILE saves a picture of the question.
extends "res://tests/check_far_play.gd"

const ChoiceDialog := preload("res://choice_dialog.gd")
const Portal := preload("res://portal.gd")

# The game goes on from a savestate of the bench, as from a checkpoint
func go_on_from(path: String) -> bool:
	return main.core.run_lua("assert(coop.client.env.state_load(%s) == true)" % Portal.to_lua(path))


func lua(cond: String) -> bool:
	return main.core != null and main.core.run_lua("local c = coop.client local A = require('data.symbols').addr assert(%s)" % cond)


func why() -> String:
	main.core.run_lua("local c = coop.client local A = require('data.symbols').addr c.env.log('why ' .. require('lib.json').encode({ nc = tostring(c.nc), free = c.nc and tostring(c.nc.free), "
		+ "says = c:_nc_says() or 'nil', pend = tostring(c.pending_state), ow = c.save:overworld(), ingame = tostring(c.ingame), lock = c.env.mem.read8(A.sLockFieldControls), ctx = c.env.mem.read8(A.sGlobalScriptContextStatus), "
		+ "must = tostring(c.must_reload), synced = tostring(c.synced), ind = tostring(require('lib.flagpolicy').individual), cp = tostring(c.cp_expect), n = c:_n() }))")
	return str(main.status.get("nc"))


func question() -> Control:
	for d in ChoiceDialog.pending():
		if str(d.opts.get("name", "")) == "D59":
			return d
	return null


func run() -> void:
	StartMenu.force_headless = true
	main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var imported: Dictionary = main.library.import_file(args.rom)
	ok("rom", imported.has("sha1"), str(imported))
	main.selected_rom = str(imported.get("sha1", ""))
	main.roms_ctl._fill_roms()
	main.lobby_ctl._refresh_play()
	await meet(1, "")
	if failed > 0:
		finish()
		return
	if args.role == "host":
		ok("well_into_the_story", go_on_from(args.state))
		await wait_for(func(): return lua("c.ingame and c.life and c.save:overworld()"), 20000)
		# a team, two badges and the Pokédex
		ok("a_team", main.core.run_lua("local c, K = coop.client, require('data.symbols').const for _, f in ipairs({ 0x860, 0x861, 0x867, 0x868 }) do c.save:write_flag(f, 1) end "
			+ "c.save:write_var(0x92, 7) local m = { k = 3, i = 281, n = 24, h = 0, nc = true } c.gift_q[#c.gift_q + 1] = { c = require('lib.gifts').command(m), msg = m }"))
		ok("the_team_is_there", await wait_for(func(): return lua("c.env.mem.read8(A.gPlayerPartyCount) >= 1 and #c.gift_q == 0"), 20000))
		say("host_ready")
		await heard("guest_done", 120000)
		ok("the_host_keeps_its_story", lua("c.save:flag(0x867) == 1 and c.save:var(0x92) == 7 and c.env.mem.read8(A.gPlayerPartyCount) >= 1"))
		ok("the_host_is_asked_nothing", question() == null)
	else:
		await heard("host_ready")
		ok("a_new_game", go_on_from(args.state))
		ok("asked_for_a_starter", await wait_for(func(): return question() != null, 20000), why())
		var d := question()
		if d != null:
			var texts: Array = d.buttons.map(func(b): return b.text)
			ok("three_to_choose_from", d.buttons.size() == 3 and d.buttons.all(func(b): return b.text != "" and b.icon != null), str(texts))
			await create_timer(1.0).timeout
			if OS.get_environment("SHOT") != "":
				root.get_texture().get_image().save_png(OS.get_environment("SHOT"))
			ChoiceDialog.back()
			await process_frame
			ok("no_way_around_it", question() == d and lua("c.env.mem.read8(A.gPlayerPartyCount) == 0"))
			await create_timer(1.0).timeout
			d.buttons[1].pressed.emit()
			ok("the_starter_arrives", await wait_for(func(): return lua("c.env.mem.read8(A.gPlayerPartyCount) == 1 and c.nc == nil"), 30000), st())
			ok("with_the_story", lua("c.save:flag(0x861) == 1 and c.save:flag(0x868) == 1 and c.save:item_count(4) == 10"))
			ok("asked_once", await wait_for(func(): return question() == null, 5000))
		say("guest_done")
	main.flow_ctl._quit_to_lobby()
	await process_frame
	finish()
