# SPDX-License-Identifier: GPL-3.0-or-later

# A game between two homes from the start menu's buttons, on a REAL ROM: this runs once as the host and once as the guest, each its own app
# with its own saves (portal/far-play.test.mjs starts both, with a stand-in mailbox). They meet by the code alone, play, lose the line and get
# it back, leave, and meet again on the same save files.
# Args after "--": --role=host|guest --rom=PATH --ctl=DIR. Prints "FARPLAY role name=ok|FAIL detail" and "FARPLAY role done failed=N".
extends SceneTree

const StartMenu := preload("res://start_menu.gd")

var args := {}
var failed := 0
var main: Control


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			args[a.substr(2).get_slice("=", 0)] = a.substr(a.find("=") + 1)
	run.call_deferred()


func ok(what: String, cond: bool, detail := "") -> void:
	print("FARPLAY %s %s=%s%s" % [args.role, what, "ok" if cond else "FAIL", "" if cond else " " + detail])
	if not cond:
		failed += 1


func wait_for(cond: Callable, ms: int) -> bool:
	var end := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await process_frame
	return false


func say(what: String, text := "x") -> void:
	var f := FileAccess.open(str(args.ctl).path_join(what + ".tmp"), FileAccess.WRITE)
	f.store_string(text)
	f.close()
	DirAccess.rename_absolute(str(args.ctl).path_join(what + ".tmp"), str(args.ctl).path_join(what))


func heard(what: String, ms := 90000) -> String:
	var at := str(args.ctl).path_join(what)
	await wait_for(func(): return FileAccess.file_exists(at), ms)
	return FileAccess.get_file_as_string(at)


func press(id: String) -> void:
	var b := main.lobby_ctl.menu.find_child(id, true, false) as Button
	ok("button_" + id, b != null and not b.disabled)
	if b != null:
		b.pressed.emit()
	for i in 4:
		await process_frame


func together() -> bool:
	return main.status.get("in_room", false) == true and main.status.get("partner", false) == true


func st() -> String:
	var l = main.far_ctl.link
	return "core=%s page=%s line=%s said=%s status=%s" % [main.core != null, main.lobby_ctl.menu_page, l.state if l != null else "none", main.far_ctl.text(), str(main.status).left(300)]


# The pages of the menu up to the line; the host tells the code, the guest types it. `save`: the row of the save file, "" = nothing to choose
func meet(round_no: int, save: String) -> void:
	await press("start_together")
	await press("start_create" if args.role == "host" else "start_join")
	await press("start_far")
	if args.role == "host":
		await press("start_emerald")
		if save != "":
			await press(save)
		ok("the_code_is_on_screen_%d" % round_no, main.lobby_ctl.menu.find_child("start_line_code", true, false) != null and main.far_ctl.code().length() == 14, st())
		say("code%d" % round_no, main.far_ctl.code())
	else:
		main.lobby_ctl.menu.code_edit.text = await heard("code%d" % round_no)
		main.lobby_ctl.menu._code_edited()
		await press("start_enter")
		await past_the_questions()
	ok("game_began_%d" % round_no, await wait_for(func(): return main.core != null, 40000), st())
	ok("together_%d" % round_no, await wait_for(together, 60000), st())


# A first join asks where to keep the game and how to name it: the buttons that go on are pressed
func past_the_questions() -> void:
	await wait_for(func():
		if main.core != null:
			return true
		for n in root.find_children("*", "Button", true, false):
			if (n as Button).is_visible_in_tree() and not n.disabled and n.name == "ns_save":
				print("FARPLAY %s pressed %s" % [args.role, n.name])
				n.pressed.emit()
				return false
		return false, 20000)
	if main.core == null:
		for n in root.find_children("*", "", true, false):
			if (n is Button or n is Label or n is LineEdit) and n.is_visible_in_tree():
				print("FARPLAY %s on screen: %s %s" % [args.role, n.name, n.text])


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
	var other := "guest" if args.role == "host" else "host"
	await meet(1, "")
	if failed > 0:
		finish()
		return
	var sl: int = main.playing_slot
	ok("a_save_file_of_its_own", sl > 0)
	ok("the_room_page_has_this_code", main.flow_ctl._room_shown(null) == main.far_ctl.code(), main.flow_ctl._room_shown(null))
	say(args.role + "_in1")
	await heard(other + "_in1")

	# ---- the line is lost and comes back by itself, with the game running on ----
	var core: Variant = main.core
	if args.role == "guest":
		main.far_ctl.link._lose(Time.get_ticks_msec())
	ok("the_loss_is_noticed", await wait_for(func(): return not together(), 40000), st())
	ok("together_again_by_itself", await wait_for(together, 60000) and main.core == core, st())
	say(args.role + "_back")
	await heard(other + "_back")

	# ---- both leave, and meet again with a new code on the same save files ----
	main.flow_ctl._quit_to_lobby()
	await process_frame
	ok("the_line_ends_with_the_game", main.far_ctl.link == null and main.lobby_ctl.menu_page == "home")
	say(args.role + "_left")
	await heard(other + "_left")
	await meet(2, "")
	ok("the_same_save_file", main.playing_slot == sl, "%d, was %d" % [main.playing_slot, sl])
	say(args.role + "_in2")
	await heard(other + "_in2")
	main.flow_ctl._quit_to_lobby()
	await process_frame
	finish()


func finish() -> void:
	say(args.role + "_in1")
	print("FARPLAY %s done failed=%d" % [args.role, failed])
	main.queue_free()
	await process_frame
	quit(1 if failed > 0 else 0)
