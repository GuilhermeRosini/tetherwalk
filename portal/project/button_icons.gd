# SPDX-License-Identifier: GPL-3.0-or-later

## What the game's own texts show for each GBA button: the key of the keyboard, the button of this player's controller, or the game's
## pictures. "Automatic" follows the device used last; the option is Gamepad's "icons" and the pictures are drawn by lua/lib/keyicons.lua.
## One per seat, so each half of a split screen shows its own player's device.
extends RefCounted

const Gamepad := preload("res://gamepad.gd")
const Portal := preload("res://portal.gd")

const LOOK_MS := 250 # how often the device used last is looked at; it changes the pictures only when two looks agree (a brush of the other device does not)
const SONY := {"b:0": "@cross", "b:1": "@circle", "b:2": "@square", "b:3": "@triangle", "b:4": "SHARE", "b:5": "PS", "b:6": "OPT", "b:7": "L3", "b:8": "R3",
	"b:9": "L1", "b:10": "R1", "a:4:+": "L2", "a:5:+": "R2", "b:20": "PAD"}
const XBOX := {"b:0": "A", "b:1": "B", "b:2": "X", "b:3": "Y", "b:4": "VIEW", "b:6": "MENU", "b:7": "LS", "b:8": "RS", "b:9": "LB", "b:10": "RB", "a:4:+": "LT", "a:5:+": "RT"}
const NINTENDO := {"b:0": "B", "b:1": "A", "b:2": "Y", "b:3": "X", "b:4": "-", "b:6": "+", "b:9": "L", "b:10": "R", "a:4:+": "ZL", "a:5:+": "ZR"}
const FAMILIES := {"sony": SONY, "xbox": XBOX, "nintendo": NINTENDO}
const KEY_NAMES := {KEY_ENTER: "ENTER", KEY_KP_ENTER: "ENTER", KEY_BACKSPACE: "BKSP", KEY_SPACE: "SPACE", KEY_SHIFT: "SHIFT", KEY_CTRL: "CTRL", KEY_ALT: "ALT", KEY_TAB: "TAB",
	KEY_UP: "@up", KEY_DOWN: "@down", KEY_LEFT: "@left", KEY_RIGHT: "@right", KEY_COMMA: ",", KEY_PERIOD: ".", KEY_SEMICOLON: ";", KEY_SLASH: "/", KEY_MINUS: "-",
	KEY_EQUAL: "=", KEY_BRACKETLEFT: "[", KEY_BRACKETRIGHT: "]", KEY_APOSTROPHE: "'", KEY_INSERT: "INS", KEY_DELETE: "DEL", KEY_HOME: "HOME", KEY_END: "END",
	KEY_PAGEUP: "PGUP", KEY_PAGEDOWN: "PGDN", KEY_CAPSLOCK: "CAPS"}

var _next_ms := 0
var _last_look := "" # what the look before this one gave
var _sent := ""      # the call the core has
var _core_id := 0    # a new core starts with the game's own pictures


## The short name of a physical key as the pictures can show it, "" when they cannot (the game's picture stays)
static func key_name(code: int) -> String:
	if KEY_NAMES.has(code) and code != KEY_COMMA and code != KEY_SEMICOLON: # these two are often another sign on another layout
		return KEY_NAMES[code]
	var logical := Gamepad.logical_of(code)
	if KEY_NAMES.has(logical):
		return KEY_NAMES[logical]
	var shown := OS.get_keycode_string(logical if logical != KEY_NONE else code).to_upper()
	if shown.begins_with("KP ") and shown.length() == 4:
		return "N" + shown.right(1)
	return shown if RegEx.create_from_string("^[A-Z0-9]{1,3}$").search(shown) != null else str(KEY_NAMES.get(code, ""))


static func keyboard_labels(gp: Gamepad) -> Dictionary:
	var out := {}
	for a in Gamepad.GBA:
		var n := key_name(gp.key_code(a))
		if n != "":
			out[a.to_lower()] = n
	for a in ["up", "down", "left", "right"]:
		if out.get(a, "") != "@" + a:
			return out
	for a in ["up", "down", "left", "right"]: # the arrow keys: the game's own arrows say it
		out.erase(a)
	return out


## The directions are never renamed: the left stick and the pad's own cross give them
static func pad_labels(map: Dictionary, family: String) -> Dictionary:
	var out := {}
	var names: Dictionary = FAMILIES.get(family, {})
	for a in ["A", "B", "L", "R", "Start", "Select"]:
		if names.has(map[a]):
			out[a.to_lower()] = names[map[a]]
	return out


## The labels to show now ({}: the game's own pictures)
static func labels_for(gp: Gamepad) -> Dictionary:
	match gp.values.icons:
		"gba":
			return {}
		"keyboard":
			return keyboard_labels(gp)
		"playstation":
			return pad_labels(gp.bindings_for(gp.active_guid()) if gp.attached() else Gamepad.default_map(gp.values.layout), "sony")
	var used := gp.last_used
	if used >= 0 and not gp.devices.has(used):
		used = Gamepad.USED_NONE
	if used == Gamepad.USED_NONE: # nothing pressed yet: the controller that is there, else the keyboard of a computer
		used = gp.active_device() if gp.present() else (Gamepad.USED_TOUCH if OS.has_feature("mobile") or not gp.keyboard_owner else Gamepad.USED_KEYBOARD)
	if used == Gamepad.USED_TOUCH:
		return {}
	if used == Gamepad.USED_KEYBOARD:
		return keyboard_labels(gp)
	return pad_labels(gp.bindings_for(gp.devices[used].guid), gp.devices[used].get("family", ""))


static func lua_call(labels: Dictionary) -> String:
	return "if coop and coop.key_icons then coop.key_icons(%s) end" % Portal.to_lua(labels)


## Every frame while a game runs
func tick(gp: Gamepad, core: Object, now_ms: int) -> void:
	if core.get_instance_id() != _core_id:
		_core_id = core.get_instance_id()
		_sent = lua_call({})
		_last_look = ""
		_next_ms = 0
	if now_ms < _next_ms:
		return
	_next_ms = now_ms + LOOK_MS
	var look := lua_call(labels_for(gp))
	if look == _last_look and look != _sent:
		_sent = look
		core.run_lua(look)
	_last_look = look
