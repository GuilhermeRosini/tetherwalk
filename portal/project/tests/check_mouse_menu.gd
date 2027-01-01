# SPDX-License-Identifier: GPL-3.0-or-later

## The mouse over the game's picture (mouse_menu.gd): places, clicks, panels, the two pointers. portal/mouse-menu.test.mjs runs it; no ROM.
extends SceneTree

const MouseMenu := preload("res://mouse_menu.gd")

class FakeCore extends RefCounted:
	var calls: Array[String] = []
	func run_lua(code: String) -> void:
		calls.append(code)

var failed := 0


func ok(name: String, good: bool, detail := "") -> void:
	print("%s %s%s" % ["PASS" if good else "FAIL", name, "" if detail == "" else "  -> " + detail])
	failed += 0 if good else 1


func move(x: float, y: float) -> InputEventMouseMotion:
	var e := InputEventMouseMotion.new()
	e.position = Vector2(x, y)
	return e


func click(b: int, x: float, y: float) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = b as MouseButton
	e.pressed = true
	e.position = Vector2(x, y)
	return e


func _init() -> void:
	var size := Vector2(1000, 640) # the picture is 960x640, 20 in from each side
	ok("corner", MouseMenu.on_picture(Vector2(20, 0), size) == Vector2i(0, 0))
	ok("far_corner", MouseMenu.on_picture(Vector2(979, 639), size) == Vector2i(239, 159))
	ok("beside_the_picture", MouseMenu.on_picture(Vector2(10, 300), size).x == -1)
	ok("no_size_yet", MouseMenu.on_picture(Vector2(0, 0), Vector2.ZERO).x == -1)

	var m := MouseMenu.new()
	var core := FakeCore.new()
	m.tick("glove", core, false)
	ok("still_mouse_says_nothing", core.calls.is_empty())
	for x in [100, 200, 420]:
		m.take(move(x, 200), size)
	m.tick("glove", core, false)
	ok("many_moves_are_one", core.calls.size() == 1 and core.calls[0].count("coop.mouse('move',100,50)") == 1, str(core.calls))
	m.take(click(MOUSE_BUTTON_LEFT, 420, 200), size)
	m.take(click(MOUSE_BUTTON_RIGHT, 420, 200), size)
	m.take(click(MOUSE_BUTTON_WHEEL_DOWN, 420, 200), size)
	m.tick("glove", core, false)
	ok("the_buttons", core.calls[1].contains("'left',100,50") and core.calls[1].contains("'right'") and core.calls[1].contains("'down'"), core.calls[1])
	var up := click(MOUSE_BUTTON_LEFT, 5, 200)
	up.pressed = false
	m.take(up, size)
	m.take(up, size)
	m.tick("glove", core, false)
	ok("let_go_beside_the_picture", core.calls.size() == 3 and core.calls[2].count("'let'") == 1, str(core.calls))
	core.calls.pop_back()
	m.take(click(MOUSE_BUTTON_LEFT, 5, 200), size)
	var finger := click(MOUSE_BUTTON_LEFT, 420, 200)
	finger.device = InputEvent.DEVICE_ID_EMULATION
	m.take(finger, size)
	m.tick("glove", core, false)
	ok("beside_and_a_finger_do_nothing", core.calls.size() == 2, str(core.calls.size()))
	m.take(click(MOUSE_BUTTON_LEFT, 420, 200), size)
	m.tick("glove", core, true)
	m.tick("glove", core, true)
	ok("a_panel_takes_the_click", core.calls.size() == 3 and core.calls[2].contains("'off'"), str(core.calls.size()))
	m.take(click(MOUSE_BUTTON_LEFT, 420, 200), size)
	m.tick("off", core, false)
	ok("switched_off", not core.calls[-1].contains("left"))

	for look in ["glove", "arrow"]:
		var rows: Array = MouseMenu.GLOVE if look == "glove" else MouseMenu.ARROW
		ok(look + "_rows_are_even", rows.all(func(r: String) -> bool: return r.length() == rows[0].length()))
		var img := MouseMenu.image_of(look, 2)
		ok(look + "_tip_is_drawn", img.get_pixelv(Vector2i(MouseMenu.TIP[look] * 2)).a == 1.0 and img.get_width() == rows[0].length() * 2)
	ok("both_are_the_same_size", MouseMenu.image_of("glove", 1).get_used_rect().size == MouseMenu.image_of("arrow", 1).get_used_rect().size)
	var b := Button.new()
	MouseMenu.point_at(b)
	ok("a_button_shows_the_hand", b.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND)
	b.disabled = true
	MouseMenu.point_at(b)
	ok("a_disabled_one_the_arrow", b.mouse_default_cursor_shape == Control.CURSOR_ARROW)
	MouseMenu.point_at(null)
	var line := LineEdit.new()
	var shape := line.mouse_default_cursor_shape
	MouseMenu.point_at(line)
	ok("a_text_field_keeps_its_own", line.mouse_default_cursor_shape == shape)
	m.over(b, true)
	ok("an_option_of_the_game_shows_the_hand", b.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND)
	b.free()
	line.free()
	print("MOUSE done failed=%d" % failed)
	quit(1 if failed else 0)
