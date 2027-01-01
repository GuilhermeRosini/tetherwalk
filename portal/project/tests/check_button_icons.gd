# SPDX-License-Identifier: GPL-3.0-or-later

## The button icons of the game's texts (button_icons.gd), the left button as a second B, and the places taken by pressing
## (seat_router.gd). portal/button-icons.test.mjs runs it; no ROM.
extends SceneTree

const Gamepad := preload("res://gamepad.gd")
const ButtonIcons := preload("res://button_icons.gd")
const GameText := preload("res://game_text.gd")
const Lang := preload("res://lang.gd")
const Router := preload("res://seat_router.gd")

var failed := 0


class FakeCore extends RefCounted:
	var calls: Array = []
	func run_lua(code: String) -> bool:
		calls.append(code)
		return true


func ok(name: String, cond: bool, detail := "") -> void:
	print("%s %s%s" % ["PASS" if cond else "FAIL", name, "" if cond or detail == "" else ": " + detail])
	if not cond:
		failed += 1


func button(dev: int, index: int, down := true) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.device = dev
	e.button_index = index
	e.pressed = down
	return e


func key(code: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	return e


func _initialize() -> void:
	var g := Gamepad.new()
	g.add_device(0, "DualSense", "guid-ps", false, 0x054c)
	g.add_device(1, "Xbox Controller", "guid-x", false, 0x045e)
	g.handle(key(KEY_E))
	var l := ButtonIcons.labels_for(g)
	ok("icons_keyboard", l == {"a": "E", "b": "Q", "l": "Z", "r": "X", "start": "TAB", "select": "CAPS", "up": "W", "down": "S", "left": "A", "right": "D"}, str(l))
	g.handle(button(0, 0))
	l = ButtonIcons.labels_for(g)
	ok("icons_playstation", l.a == "@cross" and l.b == "@circle" and l.l == "L1" and l.start == "OPT", str(l))
	g.handle(button(0, 0, false))
	g.handle(button(1, 0))
	ok("icons_the_other_controller", ButtonIcons.labels_for(g).a == "A" and ButtonIcons.labels_for(g).l == "LB")
	g.handle(button(1, 0, false))
	g.maps["guid-ps"] = {"A": "b:3"}
	g.handle(button(0, 3))
	ok("icons_follow_the_assignment", ButtonIcons.labels_for(g).a == "@triangle")
	g.handle(button(0, 3, false))
	g.maps.clear()
	g.values.icons = "gba"
	ok("icons_gba_option", ButtonIcons.labels_for(g).is_empty())
	g.values.icons = "keyboard"
	ok("icons_keyboard_option", ButtonIcons.labels_for(g).a == "E")
	g.values.icons = "playstation"
	g.handle(key(KEY_E))
	ok("icons_playstation_option", ButtonIcons.labels_for(g).a == "@cross")
	g.values.icons = "auto"
	g.keys = {"Up": KEY_I, "Down": KEY_K, "Left": KEY_J, "Right": KEY_L}
	ok("icons_moved_directions_are_named", ButtonIcons.labels_for(g).up == "I")
	g.keys = {}

	# a change shows only when two looks agree, and once
	var icons := ButtonIcons.new()
	var core := FakeCore.new()
	icons.tick(g, core, 0)
	ok("icons_one_look_is_not_enough", core.calls.is_empty())
	icons.tick(g, core, 250)
	ok("icons_two_looks_change_them", core.calls.size() == 1 and core.calls[0].contains('"CAPS"'), str(core.calls))
	g.handle(button(0, 0)) # a brush of the controller between two looks
	icons.tick(g, core, 500)
	g.handle(key(KEY_E))
	icons.tick(g, core, 750)
	icons.tick(g, core, 1000)
	ok("icons_a_brush_changes_nothing", core.calls.size() == 1, str(core.calls.size()))
	var second := FakeCore.new()
	icons.tick(g, second, 1001)
	icons.tick(g, second, 1300)
	ok("icons_a_new_game_is_told", second.calls.size() == 1)
	g.release_all()

	# B on the right button and on the left one, until something else is put there
	g.handle(button(0, 2))
	ok("left_button_is_b_too", g.mask == 2, str(g.mask))
	g.maps["guid-ps"] = {"Select": "b:2"}
	g._recompute()
	ok("left_button_gives_way_to_an_assignment", g.mask == 4, str(g.mask))
	g.maps.clear()
	g.values.layout = "position"
	g._recompute()
	ok("left_button_is_nothing_in_the_nintendo_way", g.mask == 0, str(g.mask))
	g.free()

	# the first to press is player 1, keyboard or controller
	for first in ["keyboard", "controller"]:
		var r := Router.new()
		r.keyboard_seat = -1
		r.keyboard_claims = true
		r.claim(0)
		r.claim(1)
		var presses := [key(KEY_E), button(3, 0)]
		if first == "controller":
			presses.reverse()
		ok("join_%s_first_press_only_takes_the_place" % first, r.target(presses[0]) == Router.TARGET_NOBODY and r.target(presses[1]) == Router.TARGET_NOBODY)
		ok("join_%s_first_is_player_1" % first, r.target(presses[0].duplicate()) == 0 and r.target(presses[1].duplicate()) == 1, "%s %s" % [r.keyboard_seat, r.pad_seat])
	var texts := GameText.new()
	var first := FakeCore.new()
	Lang.set_code("pt")
	texts.tick(first)
	texts.tick(first)
	ok("the_game_hears_the_language_once", first.calls == ["if coop and coop.language then coop.language('pt') end"], str(first.calls))
	Lang.set_code("en")
	texts.tick(first)
	ok("and_again_when_it_changes", first.calls.size() == 2 and first.calls[1].contains("'en'"), str(first.calls))
	var other := FakeCore.new()
	texts.tick(other)
	ok("a_new_game_hears_it_too", other.calls.size() == 1, str(other.calls))
	print("ICONS done failed=%d" % failed)
	quit(1 if failed > 0 else 0)
