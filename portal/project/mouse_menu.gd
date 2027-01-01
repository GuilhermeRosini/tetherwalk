# SPDX-License-Identifier: GPL-3.0-or-later

## The mouse: the pointer of the whole app, drawn here, and what it does over the game's picture. Pointing at an option of a game's menu
## moves the cursor there, the left button takes it, the right one is B, the wheel goes up and down; lua/lib/mouse.lua presses the
## buttons. Nothing is sent while a panel or a question is over the game. The option is Gamepad's "mouse". One per seat: in a split
## screen the mouse plays the half it is over.
extends RefCounted

const Tokens := preload("res://theme_tokens.gd")

# K outline, W white, S shade
const GLOVE: Array[String] = [
	".....KKK...........",
	"....KWWWK..........",
	"....KWWWK..........",
	"....KWWWK..........",
	"....KWWWK..........",
	"....KWWWK..........",
	"....KWWWKKK........",
	"....KWWWKWWKKK.....",
	"....KWWWKWWKWWKKK..",
	".KK.KWWWKWWKWWKWWK.",
	"KWWKKWWWWWWWWWKWWK.",
	"KWWWKWWWWWWWWWWWWK.",
	".KWWWWWWWWWWWWWWWK.",
	"..KWWWWWKWWKWWKWWK.",
	"..KWWWWWKWWKWWKWSK.",
	"...KWWWWKWWKWWKWSK.",
	"...KWWWWWWWWWWWSK..",
	"....KWWWWWWWWWSSK..",
	".....KSSSSSSSSSK...",
	"....KKKKKKKKKKKKK..",
	"....KWWWWWWWWWWSK..",
	"....KWWWWWWWWWSSK..",
	".....KKKKKKKKKKK..."]
const ARROW: Array[String] = [
	"KKK................",
	"KWWKK..............",
	"KWWWWKK............",
	".KWWWWWKK..........",
	".KWWWWWWWKK........",
	"..KWWWWWWWWKK......",
	"..KWWWWWWWWWWKK....",
	"...KWWWWWWWWWWWKK..",
	"...KWWWWWWWWWWWWWK.",
	"....KWWWWWWWWWSSKK.",
	"....KWWWWWWWSKKK...",
	".....KWWWWWSK......",
	".....KWWWWSK.......",
	"......KWWWK........",
	"......KWWSK........",
	".......KWK.........",
	".......KSK.........",
	"........K.........."]
const TIP := {"glove": Vector2(6, 0), "arrow": Vector2(0, 0)}
const BUTTONS := {MOUSE_BUTTON_LEFT: "left", MOUSE_BUTTON_RIGHT: "right", MOUSE_BUTTON_WHEEL_UP: "up", MOUSE_BUTTON_WHEEL_DOWN: "down"}

static var _drawn := "" # the pointer the system shows now

var _queue: Array[String] = []
var _at := Vector2i(-1, -1)
var _moved := false


static func image_of(look: String, zoom: int) -> Image:
	var rows := GLOVE if look == "glove" else ARROW
	var img := Image.create(rows[0].length(), rows.size(), false, Image.FORMAT_RGBA8)
	for y in rows.size():
		for x in rows[y].length():
			if Tokens.POINTER.has(rows[y][x]):
				img.set_pixel(x, y, Color(Tokens.POINTER[rows[y][x]]))
	img.resize(img.get_width() * zoom, img.get_height() * zoom, Image.INTERPOLATE_NEAREST)
	return img


## Shows the chosen pointer, in whole pixels of a size that suits the window
static func show_pointer(look: String, height: float) -> void:
	var zoom := clampi(roundi(height / 540.0), 1, 4)
	var key := "%s %d" % [look, zoom]
	if key == _drawn or DisplayServer.get_name() == "headless":
		return
	_drawn = key
	var img: Image = null if look == "off" else image_of(look, zoom)
	for shape in [Input.CURSOR_ARROW, Input.CURSOR_POINTING_HAND]:
		Input.set_custom_mouse_cursor(img, shape, TIP.get(look, Vector2.ZERO) * zoom)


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
	var p := on_picture(event.position, size)
	if p.x < 0:
		return
	if event is InputEventMouseMotion:
		_moved = _moved or p != _at
	elif event is InputEventMouseButton and event.pressed and BUTTONS.has(event.button_index) and _queue.size() < 4:
		_queue.append("coop.mouse('%s',%d,%d)" % [BUTTONS[event.button_index], p.x, p.y])
	_at = p


## Every frame while a game runs. `taken`: a panel or a question has the input
func tick(look: String, core: Object, taken: bool) -> void:
	if look == "off" or taken:
		if not _queue.is_empty() or _moved or _at.x >= 0:
			_queue.clear()
			_moved = false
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
