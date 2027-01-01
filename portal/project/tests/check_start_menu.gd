# SPDX-License-Identifier: GPL-3.0-or-later

## The start menu (start_menu.gd) in the real main scene: its pages, the way back, the three games, the language button, and what each
## button opens. portal/start-menu.test.mjs runs it with a scratch config and no ROM.
extends SceneTree

const StartMenu := preload("res://start_menu.gd")
const FarCode := preload("res://far_code.gd")
const Scene := preload("res://start_scene.gd")
const Lang := preload("res://lang.gd")

var failed := 0
var main: Control


func ok(what: String, cond: bool, detail := "") -> void:
	print("%s %s%s" % ["PASS" if cond else "FAIL", what, "" if cond or detail == "" else ": " + detail])
	if not cond:
		failed += 1


func button(id: String) -> Button:
	return main.lobby_ctl.menu.find_child(id, true, false) as Button


func frames(n := 3) -> void:
	for i in n:
		await process_frame


func press(id: String) -> void:
	button(id).pressed.emit()
	await frames()


func rows() -> Array:
	return main.lobby_ctl.menu.box.find_children("start_*", "Button", true, false).filter(func(b: Node) -> bool: return not b.is_queued_for_deletion()).map(func(b: Node) -> String: return str(b.name))


func escape() -> void:
	var e := InputEventKey.new()
	e.keycode = KEY_ESCAPE
	e.physical_keycode = KEY_ESCAPE
	e.pressed = true
	main._unhandled_input(e) if main.has_method("_unhandled_input") and not main.has_method("_input") else main._input(e)
	await frames()


func _initialize() -> void:
	StartMenu.force_headless = true
	main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child.call_deferred(main)
	await frames(5)
	var ctl = main.lobby_ctl
	var menu: StartMenu = ctl.menu
	ok("opens_first", is_instance_valid(menu) and menu.visible and not ctl._page.visible and ctl.menu_page == "home")
	ok("four_choices_and_the_language", rows() == ["start_alone", "start_together", "start_settings", "start_quit"] and button("start_language").visible, str(rows()))
	# a download of this fork has a fifth one, that names the version here and the newer one once it is known
	main.cfg.set_value("portal", "update_source", "online")
	main.cfg.set_value("portal", "update_url", "owner/repo")
	main.updater.version_override = "0.4.0"
	menu.show_page("home")
	await frames()
	ok("update_is_on_the_first_page", rows() == ["start_alone", "start_together", "start_settings", "start_update", "start_quit"], str(rows()))
	ok("update_names_the_version_here", menu._update.text == "You have version 0.4.0", menu._update.text)
	main.updater.pending = {"version": "0.4.1"}
	main.updater.changed.emit()
	ok("update_names_the_new_version", menu._update.text == "New version: 0.4.1", menu._update.text)
	await press("start_together")
	main.updater.changed.emit() # the answer may come on any page
	ok("update_is_only_on_the_first_page", not rows().has("start_update"))
	main.updater.pending = {}
	main.cfg.set_value("portal", "update_source", "off")
	menu.show_page("home")
	await frames()
	ok("no_rom_asks_for_it", menu.rom_of("BPE") == "" and not ctl._has_rom())

	await press("start_alone")
	ok("alone_asks_for_the_game", ctl.menu_page == "game" and rows().slice(0, 3) == ["start_emerald", "start_firered", "start_leafgreen"], str(rows()))
	button("start_firered").grab_focus()
	await frames()
	ok("the_landscape_follows_the_game_in_front", menu.scene.look == "firered")
	await escape()
	ok("escape_goes_back", ctl.menu_page == "home" and button("start_alone").has_focus())

	await press("start_together")
	ok("together_asks_how", ctl.menu_page == "together" and rows().has("start_create") and rows().has("start_join") and menu.code_edit == null, str(rows()))
	await press("start_join")
	ok("join_asks_where", ctl.menu_page == "where" and rows() == ["start_near", "start_far", "start_back"], str(rows()))
	await press("start_far")
	ok("far_asks_for_the_code_at_once", ctl.menu_page == "code")
	ok("the_code_has_its_own_page", menu.code_edit != null and menu.code_edit.has_focus() and menu.join_button.disabled)
	menu.code_edit.text = "abcde"
	menu.code_edit.caret_column = 5
	menu._code_edited()
	ok("the_code_is_shown_in_groups", menu.code_edit.text == "ABCD-E" and menu.code_edit.caret_column == 6 and menu.join_button.disabled, menu.code_edit.text)
	var code := FarCode.text_of(PackedByteArray([1, 2, 3, 4, 5, 6, 7]))
	var wrong := code.left(13) + ("A" if code[13] != "A" else "B")
	menu.code_edit.text = wrong
	menu._code_edited()
	ok("join_ready_with_a_whole_code", not menu.join_button.disabled, menu.code_edit.text)
	await press("start_enter")
	ok("a_mistyped_code_is_told", ctl.menu_page == "code" and menu.code_edit.text == wrong and main.far_ctl.link == null and menu._why != "")
	menu.code_edit.text = code
	menu._code_edited()
	await press("start_enter")
	ok("a_good_code_looks_for_the_room", ctl.menu_page == "line" and main.far_ctl.link != null and not main.far_ctl.hosting() and menu._line.text != "")
	await escape()
	ok("back_gives_the_line_up", ctl.menu_page == "code" and main.far_ctl.link == null)
	await escape()
	ok("back_marks_what_led_there", ctl.menu_page == "where" and button("start_far").has_focus())
	await press("start_back")
	ok("back_button_goes_back", ctl.menu_page == "together" and button("start_join").has_focus())
	await escape()

	await press("start_alone")
	await press("start_games_page")
	ok("other_games_is_the_lobby", ctl._page.visible and not menu.visible and ctl.menu_page == "")
	await escape()
	ok("escape_from_the_lobby_page", menu.visible and not ctl._page.visible and ctl.menu_page == "home")
	await escape()
	ok("escape_on_the_first_page_stays", menu.visible and ctl.menu_page == "home")

	button("start_settings").pressed.emit()
	await frames()
	ok("settings_cover_the_menu", not main.lobby.visible and not main.screens.is_empty())
	main.screens.back()
	await frames()
	ok("settings_give_it_back", main.lobby.visible and ctl.menu.visible)

	var was := Lang.code
	button("start_language").pressed.emit()
	await frames()
	ok("language_changes", was == "en" and Lang.code == "pt" and button("start_alone").text == "Um jogador", Lang.code)
	ok("language_is_kept", str(main.cfg.get_value("portal", "language", "")) == "pt")
	button("start_language").pressed.emit()
	await frames()
	ok("language_changes_back", Lang.code == "en" and button("start_alone").text == "Single player")

	for id in Scene.LOOKS:
		var img := Scene.land_image(id, Vector2i(320, 180), 134)
		var holes := 0
		for y in 180:
			for x in 320:
				if img.get_pixel(x, y).a < 1.0:
					holes += 1
		ok("land_is_whole_" + id, holes == 0, str(holes))
	ok("landscape_wears_the_game", ctl.menu.scene.look == "emerald")
	ok("only_the_apps_own_window", StartMenu.due(main))
	StartMenu.force_headless = false
	ok("headless_checks_start_at_the_lobby", not StartMenu.due(main))
	print("START done failed=%d" % failed)
	quit(1 if failed > 0 else 0)
