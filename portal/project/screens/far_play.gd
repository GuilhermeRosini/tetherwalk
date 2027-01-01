# SPDX-License-Identifier: GPL-3.0-or-later

# A game between two homes, over far_link.gd: the host's room is a Local game's, in this app's own relay, and the guest joins it as one,
# at an address on its own device that the line carries to the host. So the line lives here, on main.gd's side, from the code on screen to
# the end of the game: it has to be polled all along, and comes back by itself. The start menu (start_menu.gd) shows what it says.
# A RefCounted controller owned by main.gd (the `*_ctl` members): `shell` is the main Control.

extends RefCounted

const CrashLog := preload("res://crash_log.gd")
const FarLink := preload("res://far_link.gd")
const JoinGame := preload("res://join_game.gd")
const Lang := preload("res://lang.gd")
const Portal := preload("res://portal.gd")

signal changed # the line's words (text) are others

var shell # main.gd: owns this controller
var link: FarLink = null
var slot := 0 # host: the save file the game starts with
var room := "" # host: the relay's own code of the room
var started := false # the game, or the join that leads to it, was opened: a later "opened" is only the line coming back
var _said := ""
var _old: Array[FarLink] = [] # closed, with the router's answer still to come


func _init(main) -> void:
	shell = main


## Opens the room of a save file and its code. Without a free port the notice says so, and nothing is opened
func host(n: int) -> bool:
	leave()
	if shell.play_ctl.start_relay() != "":
		shell.play_ctl._port_busy(func(): shell.lobby_ctl.menu.host_far(n))
		return false
	var pair: String = JoinGame.host_pair(shell.roms_ctl._slot_store(), shell.cfg, shell.selected_rom, n, shell.play_ctl._has_checkpoints(shell.selected_rom, n))
	room = shell.play_ctl.hold_room(pair, JoinGame.host_label(shell.roms_ctl._slot_store(), shell.cfg, shell.selected_rom, n))
	if room == "":
		return false
	slot = n
	CrashLog.note("far game", "host")
	_open(FarLink.new())
	link.host(Portal.own_port, _about())
	return true


## False for a code that cannot be one
func join(code: String) -> bool:
	leave()
	var l := FarLink.new()
	if not l.join(code, {"v": 1}):
		return false
	CrashLog.note("far game", "join")
	_open(l)
	return true


func _open(l: FarLink) -> void:
	link = l
	started = false
	_said = ""
	l.opened.connect(_on_opened)
	l.lost.connect(func(): CrashLog.note("far game", "the line was lost"))


# What the guest is told of the game: what this device's beacon tells a joiner on the same network
func _about() -> Dictionary:
	var a: Dictionary = shell.play_ctl._hosted_answer(room)
	a["room"] = shell.relay.door(room)
	a["v"] = 1
	return a


func hosting() -> bool:
	return link != null and link.role == FarLink.HOST


## The code of the line, "" without one
func code() -> String:
	return link.code if link != null else ""


## The line and, for a host whose game never began, its room are given up
func leave() -> void:
	if link == null:
		return
	CrashLog.note("far game", "closed")
	var was := link
	link = null
	was.close()
	_old.append(was)
	if was.role == FarLink.HOST and not started:
		shell.play_ctl.let_room_go(room)
	room = ""
	slot = 0


func poll() -> void:
	_old = _old.filter(func(l: FarLink) -> bool: return not l.gone())
	if link == null:
		return
	if hosting() and not link.is_open() and shell.relay != null and shell.relay.has_room(room):
		link.info = _about() # the room's door may have changed since (a player was removed)
	link.poll()
	if link != null and text() != _said:
		_said = text()
		changed.emit()


## The app ends: the router's answer is waited for, a thread cannot outlive it
func end() -> void:
	leave()
	for l: FarLink in _old:
		l.gone(true)
	_old.clear()


func _on_opened(about: Dictionary) -> void:
	CrashLog.note("far game", "the line is open")
	if started or shell.core != null:
		return
	started = true
	if hosting():
		_start.call_deferred()
	else:
		var found := JoinGame.found("127.0.0.1:%d" % link.local_port, Portal.filter_room(str(about.get("room", ""))), str(about.get("key", "")), str(about.get("pair", "")),
			str(about.get("name", "")), str(about.get("game", "")), "", str(about.get("gname", "")), str(about.get("find", "")), is_same(about.get("own"), true))
		shell.games_ctl.join_found.call_deferred(found, _given_up)


# The friend is here: the host's game begins by itself, and theirs follows
func _start() -> void:
	if link == null or shell.core != null:
		return
	shell.slot_pick = slot
	shell.local_info = {}
	shell.play_ctl._play(room, "127.0.0.1:%d" % Portal.own_port, true)


func _given_up() -> void:
	leave()
	if is_instance_valid(shell.lobby_ctl.menu):
		shell.lobby_ctl.menu.far_ended()


## Where it stands, in words
func text() -> String:
	if link == null:
		return ""
	match link.blocked:
		"offline":
			return Lang.t("No internet connection. Trying again by itself...")
		"busy":
			return Lang.t("The service that connects you two is busy. Trying again by itself...")
		"nobody":
			return Lang.t("No room with this code is open now. Check the code with the other person. Still looking...")
		"blocked":
			return Lang.t("Your two networks do not let each other in. If one of you can, use another connection, such as a phone's hotspot. Still trying...")
	if link.is_open():
		return Lang.t("Connected. Starting the game...")
	if link.state == "punch" or link.state == "open":
		return Lang.t("Found the other person. Connecting...")
	return Lang.t("Waiting for the other person...") if hosting() else Lang.t("Looking for the room...")
