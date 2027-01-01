# SPDX-License-Identifier: GPL-3.0-or-later

## The mouse: the pointer of the whole app, drawn here, and what it does over the game's picture. Pointing at an option of a game's menu
## moves the cursor there, the left button takes it (held where there is no menu: A held, a message runs fast), the right one is B, the wheel goes up and down; lua/lib/mouse.lua presses the
## buttons. The pointer is an arrow, and a hand over what a click takes. Nothing is sent while a panel or a question is over the game. The option is Gamepad's "mouse". One per seat: in a split
## screen the mouse plays the half it is over.
extends RefCounted

const Tokens := preload("res://theme_tokens.gd")

# K outline, W white, S shade
const GLOVE: Array[String] = [
	"....KK........",
	"...KWWK.......",
	"...KWWK.......",
	"...KWWK.......",
	"...KWWKKK.....",
	"...KWWKWWKKK..",
	"KK.KWWKWWKWWK.",
	"KWKKWWWWWKWWKK",
	"KWWKWWWWWWWWWK",
	".KWWWWWWWWWWWK",
	"..KWWWKWWKWWSK",
	"..KWWWKWWKWWSK",
	"...KWWWWWWWSK.",
	"....KSSSSSSK..",
	"...KKKKKKKKKK.",
	"...KWWWWWWWSK.",
	"...KKKKKKKKKK."]
const ARROW: Array[String] = [
	"KK............",
	"KWKK..........",
	"KWWWKK........",
	"KWWWWWKK......",
	".KWWWWWWKK....",
	".KWWWWWWWWKK..",
	".KWWWWWWWWWWKK",
	"..KWWWWWWWWWWK",
	"..KWWWWWWWSSKK",
	"..KWWWWWWSKK..",
	"...KWWWWWSK...",
	"...KWWWWSK....",
	"...KWWWWSK....",
	"....KWWSK.....",
	"....KWWSK.....",
	"....KWSK......",
	".....KK......."]
const TIP := {"glove": Vector2(4, 0), "arrow": Vector2(0, 0)}
const BUTTONS := {MOUSE_BUTTON_LEFT: "left", MOUSE_BUTTON_RIGHT: "right", MOUSE_BUTTON_WHEEL_UP: "up", MOUSE_BUTTON_WHEEL_DOWN: "down"}

static var _drawn := "" # the pointer the system shows now

var _queue: Array[String] = []
var _at := Vector2i(-1, -1)
var _moved := false
var _down := false # the left button, pressed over the picture and not up yet


static func image_of(look: String, zoom: int) -> Image:
	var rows := GLOVE if look == "glove" else ARROW
	var img := Image.create(rows[0].length(), rows.size(), false, Image.FORMAT_RGBA8)
	for y in rows.size():
		for x in rows[y].length():
			if Tokens.POINTER.has(rows[y][x]):
				img.set_pixel(x, y, Color(Tokens.POINTER[rows[y][x]]))
	img.resize(img.get_width() * zoom, img.get_height() * zoom, Image.INTERPOLATE_NEAREST)
	return img


## Shows the chosen pointer, in whole pixels of a size that suits the window: the arrow, and with "glove" the hand over what can be clicked
static func show_pointer(look: String, height: float) -> void:
	var zoom := clampi(roundi(height / 540.0), 1, 4)
	var key := "%s %d" % [look, zoom]
	if key == _drawn or DisplayServer.get_name() == "headless":
		return
	_drawn = key
	for shape in [Input.CURSOR_ARROW, Input.CURSOR_POINTING_HAND]:
		var drawn := "glove" if look == "glove" and shape == Input.CURSOR_POINTING_HAND else "arrow"
		Input.set_custom_mouse_cursor(null if look == "off" else image_of(drawn, zoom), shape, TIP[drawn] * zoom if look != "off" else Vector2.ZERO)


## What can be clicked shows the hand: the button, slider or list under the mouse. The game's picture says it itself (over)
static func point_at(c: Control) -> void:
	if c == null or c.mouse_default_cursor_shape not in [Control.CURSOR_ARROW, Control.CURSOR_POINTING_HAND]:
		return
	if c is BaseButton:
		c.mouse_default_cursor_shape = Control.CURSOR_ARROW if c.disabled else Control.CURSOR_POINTING_HAND
	elif c is Slider or c is TabBar or c is ItemList:
		c.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


## The hand over an option of the game's menus (the client's line "@@coop-mouse"), the arrow over the rest of the picture
func over(picture: Control, option: bool) -> void:
	if picture != null:
		picture.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if option else Control.CURSOR_ARROW


## A place on the control that shows the game, as the game's own 240x160; (-1, -1) beside the picture
static func on_picture(at: Vector2, size: Vector2) -> Vector2i:
	var k := minf(size.x / 240.0, size.y / 160.0)
	if k <= 0.0:
		return Vector2i(-1, -1)
	var p := (at - (size - Vector2(240, 160) * k) / 2.0) / k
	return Vector2i(p.floor()) if Rect2(0, 0, 240, 160).has_point(p) else Vector2i(-1, -1)


## An event of the control that shows the game (its gui_input)
func take(event: InputEvent, size: Vector2) -> void:
	if not event is InputEventMouse or event.device == InputEvent.DEVICE_ID_EMULATION: # a finger has the touch keys
		return
	if _let_go(event):
		return
	var p := on_picture(event.position, size)
	if p.x < 0:
		return
	if event is InputEventMouseMotion:
		_moved = _moved or p != _at
	elif event is InputEventMouseButton and event.pressed and BUTTONS.has(event.button_index) and _queue.size() < 4:
		_queue.append("coop.mouse('%s',%d,%d)" % [BUTTONS[event.button_index], p.x, p.y])
		_down = _down or event.button_index == MOUSE_BUTTON_LEFT
	_at = p


## The left button is up again, wherever the pointer is: no more A held
func _let_go(event: InputEvent) -> bool:
	if not _down or not (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed):
		return false
	_down = false
	_queue.append("coop.mouse('let')")
	return true


## Every frame while a game runs. `taken`: a panel or a question has the input
func tick(look: String, core: Object, taken: bool) -> void:
	if look == "off" or taken:
		if not _queue.is_empty() or _moved or _at.x >= 0:
			_queue.clear()
			_moved = false
			_down = false
			_at = Vector2i(-1, -1)
			core.run_lua("if coop and coop.mouse then coop.mouse('off') end")
		return
	if _moved:
		_queue.push_front("coop.mouse('move',%d,%d)" % [_at.x, _at.y])
		_moved = false
	if _queue.is_empty():
		return
	core.run_lua("if coop and coop.mouse then %s end" % " ".join(_queue))
	_queue.clear()
