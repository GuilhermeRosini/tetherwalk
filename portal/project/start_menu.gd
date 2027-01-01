# SPDX-License-Identifier: GPL-3.0-or-later

## The start menu: the first thing on screen, over the lobby's page (screens/lobby_screen.gd puts both in one control). One question a
## page, a few buttons one under another, and Back:
##   alone: which game, which save file (only with one saved), and it starts;
##   together: on this PC, create a room or join one, and where the other person is. In another house (screens/far_play.gd), creating asks
##   for the game and shows the code, and joining asks for the code: the game is the one it leads to.
## It only leads to what the lobby already does; "Other games and saves" is the lobby's own page, and Menu there returns here.
## The order follows the launcher of Mario Party Trinity Online (by GuilhermeRosini, GPL-3.0); the pictures are start_scene.gd's own.
extends Control

const Lang := preload("res://lang.gd")
const JoinGame := preload("res://join_game.gd")
const Scene := preload("res://start_scene.gd")
const SlotStore := preload("res://slot_store.gd")
const Tokens := preload("res://theme_tokens.gd")
const TwoPlayers := preload("res://two_players.gd")
const FarCode := preload("res://far_code.gd")
const CodeCover := preload("res://code_cover.gd")
const UI := preload("res://ui.gd")
const UiPrefs := preload("res://ui_prefs.gd")
const UITheme := preload("res://ui_theme.gd")

const HOME := "home"
const TOGETHER := "together" # on this PC, create, join
const WHERE := "where" # a room in the same house, or over the internet
const GAME := "game"
const SAVES := "saves"
const CODE := "code"
const LINE := "line" # between two homes: the host's code and the wait, or the guest's way in
const GAMES := [{"id": "emerald", "code": "BPE", "name": "Emerald"}, {"id": "firered", "code": "BPR", "name": "FireRed"}, {"id": "leafgreen", "code": "BPG", "name": "LeafGreen"}]
const WIDTH := 560
const VIEW_FOR_ONE := 800.0 # units of height the menu takes at its own size
# The row marker: a round charm, T the coloured top, D its shade, P the paper half, K the ink
const MARK := ["..KKKKK..", ".KTTTTTK.", "KTTTTTTDK", "KTTKKKTDK", "KKKKPKKKK", "KPPKKKPPK", "KPPPPPPPK", ".KPPPPPK.", "..KKKKK.."]

static var force_headless := false # the checks that look at the menu set this: every other headless check starts at the lobby's page

var shell # main.gd
var page := HOME
var trail: Array[String] = [] # the pages behind this one
var doing := "" # "alone", "two", "create" or "join": what the pages lead to
var far := false # the room is over the internet
var scene: Scene
var body: VBoxContainer
var _holder: Control
var box: VBoxContainer
var code_edit: LineEdit
var join_button: Button
var _language: Button
var _cover: RefCounted
var _update: Label # what the Update button says under its name
var _line: Label # the words of the line on the LINE page
var _why := "" # a word over the code field: why it is asked for


## The menu belongs to the app's own window: not to a half of the shared one, and not to a headless run unless it asks
static func due(main) -> bool:
	if main.seat != 0 or is_instance_valid(TwoPlayers.active):
		return false
	return DisplayServer.get_name() != "headless" or force_headless


func setup(main) -> void:
	shell = main
	name = "start_menu"


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scene = Scene.new()
	scene.look = look()
	add_child(scene)
	var pg := UI.page(WIDTH, 8)
	_holder = Control.new()
	_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_holder)
	_holder.add_child(pg[0])
	resized.connect(_grow)
	_grow()
	body = pg[1]
	body.add_theme_constant_override("separation", 12)
	body.get_parent().size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_title())
	box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var frame := PanelContainer.new()
	frame.name = "start_box"
	UITheme.bind(frame, func(f: PanelContainer): f.add_theme_stylebox_override("panel", _paper(10)))
	frame.add_child(box)
	body.add_child(frame)
	body.add_child(_foot())
	visibility_changed.connect(func():
		if is_visible_in_tree():
			_focus_first.call_deferred())
	if shell.updater != null:
		shell.updater.changed.connect(_update_changed)
	refresh()
	show_page(page)


# A tall view shows the menu one and a half, two or three times as large: it is the whole screen here, not a page among others
func _grow() -> void:
	var s := clampf(floorf(size.y / VIEW_FOR_ONE * 2.0) / 2.0, 1.0, 3.0)
	if size.x / s < WIDTH + 48:
		s = 1.0
	_holder.scale = Vector2(s, s)
	_holder.size = size / s


# ---- what it shows ---------------------------------------------------------------------------------------------------------------

## The look of the game picked: its landscape and its colours ("emerald" with none)
func look() -> String:
	var code := _code_of(shell.selected_rom)
	for g: Dictionary in GAMES:
		if code.begins_with(g.code):
			return g.id
	return "emerald"


func _code_of(sha1: String) -> String:
	if sha1 == "":
		return ""
	for h in shell.hacks.hacks:
		if h.sha1 == sha1:
			return str(h.code)
	return str(shell.library._record_of(sha1).get("code", ""))


# The ROM a game of the row plays with: the one picked when it is that game, else the newest of it in the library ("" with none)
func rom_of(code: String) -> String:
	if _code_of(shell.selected_rom).begins_with(code) and shell.lobby_ctl._has_rom():
		return shell.selected_rom
	for r: Dictionary in shell.library.list():
		if str(r.record.get("code", "")).begins_with(code) and not r.record.get("hack", false):
			return r.sha1
	return ""


## The library, the game picked or the crash line changed (lobby_screen.gd _refresh_play)
func refresh() -> void:
	if not is_node_ready():
		return
	scene.set_look(look())
	box.get_parent().add_theme_stylebox_override("panel", _paper(12))
	if page == GAME: # a ROM came or went
		var at := get_viewport().gui_get_focus_owner()
		var had := str(at.name) if at != null and box.is_ancestor_of(at) else ""
		show_page(GAME)
		_mark(had)
	_recolour(box)


## Goes one question on: Back returns to the page that was in front
func go_to(id: String) -> void:
	trail.append(page)
	show_page(id)


func show_page(id: String) -> void:
	page = id
	if id == HOME:
		trail.clear()
	if visible: # built hidden behind the lobby's own page
		shell.lobby_ctl.menu_page = id
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()
	code_edit = null
	_line = null
	_update = null
	_language.visible = id == HOME
	match id:
		TOGETHER:
			_heading(Lang.t("Multiplayer"))
			if TwoPlayers.offered():
				_row("start_two", Lang.t("Play on this PC"), _begin.bind("two", GAME))
			_row("start_create", Lang.t("Create a room"), _begin.bind("create", WHERE))
			_row("start_join", Lang.t("Join a room"), _begin.bind("join", WHERE))
		WHERE:
			_heading(Lang.t("Where is the other person?"))
			_row("start_near", Lang.t("In this house"), _near, Lang.t("On the same Wi-Fi"))
			_row("start_far", Lang.t("In another house"), _far, Lang.t("Over the internet, with a code"))
		GAME:
			_heading(Lang.t("Which game?"))
			for g: Dictionary in GAMES:
				var b := _row("start_" + g.id, g.name, _pick.bind(g), "" if rom_of(g.code) != "" else Lang.t("Add your ROM"))
				b.focus_entered.connect(func(): scene.set_look(g.id))
			_row("start_games_page", Lang.t("Other games and saves"), func(): shell.lobby_ctl.show_menu(""), "", 24)
		SAVES:
			_heading(Lang.t("Which save?"))
			for r: Dictionary in _saved(_kind()):
				var n := int(r.slot)
				_row("start_save_%d" % n, SlotStore.display_name(str(r.name), _game_name(), n), _play_in.bind(n), _when(r), 24)
			if _new_place(_kind()) > 0:
				_row("start_new", Lang.t("New game"), func(): _play_in(_new_place(_kind())), "", 24)
		CODE:
			_heading(Lang.t("Type the room code"))
			if _why != "":
				_words(_why)
			_code_line()
		LINE:
			_line_page()
		_:
			_row("start_alone", Lang.t("Single player"), _begin.bind("alone", GAME))
			_row("start_together", Lang.t("Multiplayer"), _begin.bind("", TOGETHER))
			_row("start_settings", Lang.t("Settings"), func(): shell.play_ctl._open_settings())
			if shell.updater != null and shell.updater.own():
				_update_row()
			_row("start_quit", Lang.t("Quit"), func(): get_tree().quit())
	if id != HOME:
		_row("start_back", Lang.t("Back"), back, "", 24)
	_recolour(box)
	if id == GAME:
		_mark("start_" + look())
	_focus_first.call_deferred()


func _mark(id: String) -> void:
	var b := box.find_child(id, true, false) as Button if id != "" else null
	if b != null and b.is_visible_in_tree():
		b.grab_focus()


## One page up. False on the first page: the app is left from there
func back() -> bool:
	if page == HOME:
		return false
	var from := page
	if from == LINE:
		shell.far_ctl.leave()
	var to: String = trail.pop_back() if not trail.is_empty() else HOME
	scene.set_look(look())
	show_page(to)
	var led := {TOGETHER: "start_together", WHERE: "start_" + doing, CODE: "start_far", SAVES: "start_" + look()}
	if from == GAME:
		led[GAME] = "start_far" if to == WHERE and far else "start_near" if to == WHERE else "start_" + doing
	_mark(led.get(from, ""))
	return true


# ---- what it does ----------------------------------------------------------------------------------------------------------------

func _begin(what: String, next: String) -> void:
	doing = what
	far = false
	go_to(next)


func _near() -> void:
	far = false
	if doing == "join":
		shell.games_ctl._join_with_code() # it finds the room on this network, and the game by it
	else:
		go_to(GAME)


func _far() -> void:
	far = true
	_why = ""
	go_to(CODE if doing == "join" else GAME)


# The game is chosen: on to its save files, the code, or straight into it
func _pick(g: Dictionary) -> void:
	var sha1 := rom_of(g.code)
	if sha1 == "":
		shell.roms_ctl._browse()
		return
	if sha1 != shell.selected_rom:
		shell.games_ctl._select_game_of({"sha1": sha1})
	match doing:
		"two":
			shell.open_two_players.call_deferred() # it moves this whole screen: not under the button's own press
		_:
			if _saved(_kind()).is_empty() and _new_place(_kind()) > 0:
				_play_in(_new_place(_kind())) # nothing to choose yet
			else:
				go_to(SAVES)


func _kind() -> String:
	return SlotStore.KIND_ALONE if doing == "alone" else SlotStore.KIND_TOGETHER


func _places() -> Array:
	return shell.roms_ctl._slot_store().list(shell.selected_rom, shell.cfg)


# The save files of a kind with something in them, the last played first
func _saved(kind: String) -> Array:
	var out := _places().filter(func(r: Dictionary) -> bool: return r.configured and str(r.kind) == kind and _kept(r))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.played) > int(b.played))
	return out


func _kept(r: Dictionary) -> bool:
	return r.saved or shell.play_ctl._has_checkpoints(shell.selected_rom, int(r.slot))


# Where a new game of a kind goes: one started and never saved is taken again, else a free place (0 = all six are in use)
func _new_place(kind: String) -> int:
	for r: Dictionary in _places():
		if r.configured and str(r.kind) == kind and not _kept(r):
			return int(r.slot)
	return shell.roms_ctl._slot_store().free_slot(shell.selected_rom, kind, shell.cfg)


func _play_in(slot: int) -> void:
	shell.slot_pick = slot
	if doing == "alone":
		shell.play_ctl._play_alone()
	elif far:
		host_far(slot)
	else: # a saved game waits for its own partner; a new one shows its code
		shell.play_ctl._open_local(not shell.games_ctl._picked_together_slot())


## A room over the internet for a save file. One that was joined stays the other person's to open: both saves keep who is who
func host_far(slot: int) -> void:
	shell.slot_pick = 0
	var rec: Dictionary = shell.roms_ctl._slot_store().get_slot(shell.selected_rom, slot, shell.cfg)
	if str(rec.get("role", "")) == JoinGame.ROLE_GUEST:
		var who := str(rec.get("partner", ""))
		doing = "join"
		_why = Lang.t("In this game the room is created by %s. Ask for the code.") % who if who != "" else Lang.t("In this game the other person creates the room. Ask them for the code.")
		go_to(CODE)
	elif shell.far_ctl.host(slot):
		go_to(LINE)


func _join_code() -> void:
	if join_button.disabled:
		return
	if shell.far_ctl.join(code_edit.text):
		_why = ""
		go_to(LINE)
	else:
		_why = Lang.t("This code has a typing mistake. Check it with the other person.")
		var typed := code_edit.text
		show_page(CODE)
		code_edit.text = typed
		_code_edited()


## The join was given up on its own screen (screens/far_play.gd)
func far_ended() -> void:
	if page == LINE:
		back()


func _switch_language() -> void:
	var to := "en" if Lang.code == "pt" else "pt"
	Lang.save_to(shell.cfg, to)
	Lang.set_code(to)
	shell.roms_ctl._save_cfg()
	shell.lobby_ctl._rebuild_lobby()
	shell.lobby_ctl.focus_menu("start_language")


func _game_name() -> String:
	for g: Dictionary in GAMES:
		if g.id == look():
			return g.name
	return ""


func _when(r: Dictionary) -> String:
	var when := UiPrefs.format_date(int(r.time)) if r.saved else ""
	var who := str(r.partner)
	return " · ".join([who, when].filter(func(t: String) -> bool: return t != ""))


# ---- the pieces ------------------------------------------------------------------------------------------------------------------

func _tone(key: String) -> Color:
	return Color(Tokens.START[look()][key])


func _flat_tone(key: String) -> Color:
	return Color(Tokens.START[key])


func _title() -> Control:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	var head := UI.label("Tetherwalk Online", "TitleLabel", false)
	var sub := UI.label(Lang.t("The Pokémon story, for two"), "", false)
	sub.add_theme_font_override("font", UITheme.pixel_font())
	for l: Label in [head, sub]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.custom_minimum_size.x = 0.0
		l.add_theme_color_override("font_color", _flat_tone("paper"))
		_shade(l, 3 if l == head else 2)
		col.add_child(l)
	head.clip_text = true
	var font := UITheme.pixel_font()
	var fit := func(): # the largest whole multiple of the pixel font that holds the name
		for px: int in [48, 40, 32, 24, 16]:
			if px == 16 or font.get_string_size(head.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= col.size.x:
				if head.get_meta("px", 0) != px:
					head.set_meta("px", px)
					UITheme.sized(head, px)
				return
	col.resized.connect(fit)
	UITheme.sized(sub, 16)
	return col


# A hard shade under light text over the landscape (the pixel font has no outline)
func _shade(l: Label, by: int) -> void:
	l.add_theme_color_override("font_shadow_color", _flat_tone("shade"))
	l.add_theme_constant_override("shadow_offset_x", by)
	l.add_theme_constant_override("shadow_offset_y", by)


# The paper box: a dark line, the game's rim and its light edge inside, as the games' own text boxes are built
func _paper(pad: int, fill := "") -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = _flat_tone("paper") if fill == "" else _tone(fill)
	sb.border_color = _tone("rim")
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(8)
	sb.corner_detail = 2
	sb.anti_aliasing = false
	sb.shadow_color = Color(_flat_tone("shade"), 0.45)
	sb.shadow_size = 3
	sb.set_content_margin_all(pad + 4)
	return sb


func _ring(fill: Color, edge: Color, width: int, foot := 6) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = edge
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(4)
	sb.corner_detail = 1
	sb.anti_aliasing = false
	sb.content_margin_left = 44
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = foot
	return sb


func _ink(c: Control, keys: Array, tone := "ink") -> void:
	for k: String in keys:
		c.add_theme_color_override(k, _flat_tone(tone))


const BUTTON_INKS := ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]


# A row of the box. The mouse over it takes the focus, so there is one marker whatever the player uses
func _row(id: String, text: String, go: Callable, what := "", px := 32) -> Button:
	var b := UI.button(text, go)
	b.name = id
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_override("font", UITheme.pixel_font())
	UITheme.sized(b, px)
	b.custom_minimum_size.y = 56 if px > 24 else 48
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_ink(b, BUTTON_INKS)
	_follow(b)
	b.draw.connect(func(): if b.has_focus(): _draw_mark(b, Vector2(12, floorf(b.size.y / 2.0) - 9), 2.0))
	if what != "": # one short line under the name says what it is for
		b.set_meta("what", true)
		b.custom_minimum_size.y = 74 if px > 24 else 62
		var l := UI.label(what, "", false)
		_ink(l, ["font_color"], "ink_dim")
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.clip_text = true
		b.add_child(l)
		l.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		l.offset_left = 44
		l.offset_right = -12
		l.offset_top = -28
		l.offset_bottom = -6
		b.accessibility_description = what
	box.add_child(b)
	return b


func _follow(b: Button) -> void:
	b.mouse_entered.connect(func(): if not b.disabled: b.grab_focus())


func _recolour(root: Node) -> void:
	for b in root.find_children("*", "Button", true, false):
		if not String(b.name).begins_with("start_"):
			continue
		var foot := 28 if b.has_meta("what") else 6
		var clear := _ring(Color(_tone("row"), 0.0), _tone("rim"), 0, foot)
		for s in ["normal", "disabled"]:
			b.add_theme_stylebox_override(s, clear)
		for s in ["hover", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(s, _ring(_tone("row"), _tone("rim"), 0, foot))
		b.add_theme_stylebox_override("focus", _ring(Color(_tone("row"), 0.0), _tone("rim"), 2, foot))
		b.queue_redraw()


func _draw_mark(on: Control, at: Vector2, s: float) -> void:
	var ink := {"K": _flat_tone("ink"), "P": _flat_tone("paper"), "T": _tone("mark"), "D": _tone("mark_dark")}
	for y in MARK.size():
		for x in MARK[y].length():
			if ink.has(MARK[y][x]):
				on.draw_rect(Rect2(at + Vector2(x, y) * s, Vector2(s, s)), ink[MARK[y][x]])


func _heading(text: String) -> void:
	var l := UI.label(text, "HeadingLabel")
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ink(l, ["font_color"])
	box.add_child(l)


func _words(text: String) -> Label:
	var l := UI.label(text)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ink(l, ["font_color"])
	box.add_child(UI.margin(l, 8))
	return l


# The host reads the code out or copies it; the game opens by itself when the other person arrives, for both
func _line_page() -> void:
	var line = shell.far_ctl
	if line.hosting():
		_heading(Lang.t("Send this code to the other person"))
		var code: String = line.code()
		var l := UI.label("", "CodeLabel", false)
		l.name = "start_line_code"
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_ink(l, ["font_color"])
		UITheme.sized(l, 36)
		_cover = CodeCover.new()
		_cover.text(l, func(c: RefCounted) -> String: return c.mask(code))
		box.add_child(UI.margin(l, 8))
		var show_code: Button = _cover.button()
		show_code.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		box.add_child(show_code)
		UI.copies(_row("start_copy", Lang.t("Copy code"), func(): pass), func() -> String: return code)
		_words(Lang.t("They choose Multiplayer, Join a room, In another house, and type it. The game starts by itself for both."))
	else:
		_heading(Lang.t("Joining the room"))
	_line = _words(line.text())
	_line.name = "start_line_words"
	UITheme.sized(_line, 20)
	UI.live(_line)
	if not line.changed.is_connected(_line_changed):
		line.changed.connect(_line_changed)


func _line_changed() -> void:
	if is_instance_valid(_line) and page == LINE:
		_line.text = shell.far_ctl.text()


# This fork's download updates itself (update_flow.gd): the button names the version here, or the newer one the launch found
func _update_row() -> void:
	var b := _row("start_update", Lang.t("Update"), func(): shell.updater.manual(), shell.updater.line())
	for c in b.get_children():
		if c is Label:
			_update = c
	_update_changed()


func _update_changed() -> void:
	if not is_instance_valid(_update) or page != HOME:
		return
	_update.text = shell.updater.line()
	_ink(_update, ["font_color"], "ink" if not shell.updater.pending.is_empty() else "ink_dim")
	(_update.get_parent() as Control).accessibility_description = _update.text


func _code_line() -> void:
	code_edit = UI.edit(Lang.t("Room code"))
	code_edit.name = "start_code"
	UI.speak(code_edit, Lang.t("Room code"))
	code_edit.custom_minimum_size = Vector2(0, 56)
	code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.sized(code_edit, 24)
	_ink(code_edit, ["font_color", "caret_color"])
	_ink(code_edit, ["font_placeholder_color"], "ink_dim")
	for st: Array in [["normal", 2], ["focus", 4]]:
		var sb := _ring(_tone("row"), _tone("rim"), st[1])
		sb.content_margin_left = 12
		code_edit.add_theme_stylebox_override(st[0], sb)
	code_edit.text_changed.connect(func(_t): _code_edited())
	code_edit.text_submitted.connect(func(_t): _join_code())
	var line := HBoxContainer.new()
	line.add_child(code_edit)
	_cover = CodeCover.new()
	_cover.secret(code_edit)
	_cover.watch(code_edit)
	line.add_child(_cover.button())
	box.add_child(UI.margin(line, 8))
	join_button = _row("start_enter", Lang.t("Join"), _join_code)
	join_button.disabled = true
	join_button.add_theme_color_override("font_disabled_color", Color(_flat_tone("ink_dim"), 0.5))


func _code_edited() -> void:
	var raw := code_edit.text
	var f := FarCode.filter(raw)
	var shown := "-".join(Array(range(0, f.length(), 4)).map(func(i: int) -> String: return f.substr(i, 4))) # in groups, as the host reads it out
	if shown != raw:
		var at := FarCode.filter(raw.left(code_edit.caret_column)).length()
		code_edit.text = shown
		code_edit.caret_column = mini(at + maxi(at - 1, 0) / 4, shown.length())
	join_button.disabled = f.length() < FarCode.LENGTH


func _foot() -> Control:
	_language = UI.button("%s: %s" % [Lang.t("Language"), Lang.NAMES[Lang.code]], _switch_language, "ghost")
	_language.name = "start_language"
	_language.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	for s in ["normal", "hover", "pressed", "hover_pressed"]:
		_language.add_theme_stylebox_override(s, _paper(4))
	_ink(_language, BUTTON_INKS)
	_follow(_language)
	return _language


func _focus_first() -> void:
	if not is_visible_in_tree():
		return
	var f := get_viewport().gui_get_focus_owner()
	if f != null and is_ancestor_of(f) and f.is_visible_in_tree():
		return
	if code_edit != null:
		code_edit.grab_focus()
		return
	for b in box.find_children("start_*", "Button", true, false):
		if not b.is_queued_for_deletion():
			b.grab_focus()
			return
