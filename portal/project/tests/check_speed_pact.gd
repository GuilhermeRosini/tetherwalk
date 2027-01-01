# SPDX-License-Identifier: GPL-3.0-or-later

## The fast-forward two players agree on (speed_pact.gd): two pacts that hear each other a moment late. portal/speed-pact.test.mjs runs it; no ROM.
extends SceneTree

const SpeedPact := preload("res://speed_pact.gd")

var failed := 0
var pacts := [SpeedPact.new(), SpeedPact.new()]
var own := [1, 1]
var heard := [1, 1] # what each one last heard of the other
var said := ["", ""]
var now := 0


func ok(name: String, good: bool, detail := "") -> void:
	print("%s %s%s" % ["PASS" if good else "FAIL", name, "" if detail == "" else "  -> " + detail])
	failed += 0 if good else 1


func run(ms: int) -> void:
	for t in range(0, ms, 50):
		now += 50
		for i in 2:
			var r: Dictionary = pacts[i].step(own[i], heard[i], heard[i], now)
			own[i] = r.own
			if r.say != "":
				said[i] += r.say + " "
		if now % 200 == 0:
			heard = [own[1], own[0]]


func press(i: int) -> void:
	own[i] = pacts[i].press(own[i], heard[i])


func told() -> String:
	var out := "%s|%s" % [said[0].strip_edges(), said[1].strip_edges()]
	said = ["", ""]
	return out


func _init() -> void:
	own = [4, 1]
	run(1000)
	ok("a_room_starts_at_the_normal_speed", own == [1, 1] and told() == "|", str(own))
	own[0] = 2
	run(300)
	ok("a_passing_wish_is_not_told", told() == "|")
	own[0] = 3 # chosen in the settings
	run(2000)
	var t := told()
	ok("one_asks_and_the_other_hears_it_once", own == [3, 1] and t == "|ask", "%s %s" % [own, t])
	press(1)
	ok("the_same_key_accepts_that_speed", own == [3, 3])
	run(1000)
	t = told()
	ok("both_hear_that_it_runs", pacts[0].agreed and pacts[1].agreed and t == "on|on", t)
	press(1)
	run(2000)
	t = told()
	ok("either_ends_it_for_both", own == [1, 1] and t == "off|off" and not pacts[0].agreed and not pacts[1].agreed, "%s %s" % [own, t])
	press(0)
	press(1)
	run(1000)
	ok("both_at_once_is_an_agreement", own == [2, 2] and pacts[0].agreed and pacts[1].agreed)
	told()
	own[0] = 1
	run(1000)
	ok("the_settings_end_it_too", own == [1, 1] and told() == "off|off")
	press(0)
	run(1000)
	own[0] = 1
	run(1000)
	ok("a_wish_taken_back_starts_nothing", own == [1, 1] and told() == "|ask")
	var alone := SpeedPact.new()
	ok("alone_nobody_is_asked", alone.step(4, 0, 0, 0).own == 4 and alone.press(4, 0) == 1 and alone.press(1, 0) == 2)
	var three := SpeedPact.new()
	three.step(1, 1, 1, 0)
	ok("a_trio_waits_for_the_third", three.step(2, 1, 2, 50).say == "" and not three.agreed and three.step(2, 2, 2, 100).say == "on")
	print("PACT done failed=%d" % failed)
	quit(1 if failed else 0)
