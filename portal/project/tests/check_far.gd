# SPDX-License-Identifier: GPL-3.0-or-later

## The line between two homes: the code, the sealed notes, the way through and the tunnel (far_code.gd, far_mailbox.gd, far_link.gd).
## portal/far.test.mjs gives it a mailbox and two STUN servers of its own; nothing leaves this computer.
extends SceneTree

const FarCode := preload("res://far_code.gd")
const FarLink := preload("res://far_link.gd")

var failed := 0


func ok(label: String, good: bool, seen := "") -> void:
	if not good:
		failed += 1
	print("FAR %s=%s %s" % [label, "ok" if good else "FAIL", "" if good else seen])


func _initialize() -> void:
	codes()
	await lines()
	print("FAR done failed=%d" % failed)
	quit(1 if failed else 0)


func codes() -> void:
	var wrong := 0
	var typos := 0
	for i in 300:
		var secret := FarCode.new_secret()
		var text := FarCode.text_of(secret)
		if FarCode.read(" " + text.to_lower().replace("-", " ")) != secret:
			wrong += 1
		var at := i % 12 + i % 12 / 4
		if FarCode.read(text.substr(0, at) + ("A" if text[at] != "A" else "B") + text.substr(at + 1)) == secret:
			typos += 1
	ok("a_code_reads_back", wrong == 0, str(wrong))
	ok("a_typo_is_another_code_or_none", typos == 0, str(typos))
	ok("half_a_code_is_none", FarCode.read("K7PM-4XQ2").is_empty() and FarCode.read("").is_empty())
	var key := FarCode.master(FarCode.new_secret())
	var box := FarCode.seal(key, PackedByteArray([1]), "hello".to_utf8_buffer())
	ok("a_seal_opens", FarCode.open(key, PackedByteArray([1]), box) == "hello".to_utf8_buffer())
	ok("another_key_or_place_does_not", FarCode.open(FarCode.key_of(key, "x"), PackedByteArray([1]), box) == null and FarCode.open(key, PackedByteArray([2]), box) == null)
	box[20] ^= 1
	ok("a_changed_one_does_not", FarCode.open(key, PackedByteArray([1]), box) == null and FarCode.open(key, PackedByteArray(), PackedByteArray([1, 2])) == null)
	ok("home_addresses", FarLink.is_private("192.168.1.4") and FarLink.is_private("100.70.1.1") and not FarLink.is_private("8.8.8.8") and not FarLink.is_private("127.0.0.1"))


# Runs both sides until `done` or the time is up
func until(both: Array, seconds: float, done: Callable) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		for l: FarLink in both:
			l.poll()
		echo()
		if done.call():
			return true
		await process_frame
	return false


var relay := TCPServer.new()
var inside: Array = []

# Stands for the relay: says everything back
func echo() -> void:
	while relay.is_connection_available():
		inside.append(relay.take_connection())
	for c: StreamPeerTCP in inside:
		c.poll()
		if c.get_status() == StreamPeerTCP.STATUS_CONNECTED and c.get_available_bytes() > 0:
			c.put_data(c.get_data(mini(c.get_available_bytes(), 30000))[1])


func say(both: Array, port: int, data: PackedByteArray, seconds := 15.0) -> PackedByteArray:
	var c := StreamPeerTCP.new()
	c.connect_to_host("127.0.0.1", port)
	var got := [PackedByteArray()]
	var at := [0]
	await until(both, seconds, func() -> bool:
		c.poll()
		if c.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			if at[0] < data.size():
				at[0] += c.put_partial_data(data.slice(at[0], at[0] + 20000))[1]
			if c.get_available_bytes() > 0:
				got[0].append_array(c.get_data(c.get_available_bytes())[1])
		return got[0].size() >= data.size() or c.get_status() == StreamPeerTCP.STATUS_NONE)
	c.disconnect_from_host()
	return got[0]


func lines() -> void:
	relay.listen(0, "127.0.0.1")
	var h := FarLink.new()
	h.host(relay.get_local_port(), {"name": "Ana"})
	var heard := {}
	h.opened.connect(func(i: Dictionary): heard["h"] = i)
	await until([h], 3.0, func() -> bool: return h.state == "meet" and not h._mail.sending())
	ok("the_host_waits_with_a_code", h.state == "meet" and h.code.length() == 14 and h.blocked == "", "%s %s" % [h.state, h._mail.trouble])
	ok("stun_told_the_address", h._mapped.size() == 2, str(h._mapped))
	var seen: Array = h._mapped.values()[0]
	ok("and_the_note_names_it", h._mine.has([seen[0], seen[1]]), str(h._mine))

	var bad := FarLink.new()
	ok("a_wrong_code_is_refused_at_once", not bad.join("AAAA-AAAA-AAAB", {}))
	var g := FarLink.new()
	ok("a_code_is_taken", g.join(h.code, {"name": "Bruno"}))
	g.opened.connect(func(i: Dictionary): heard["g"] = i)
	var t := Time.get_ticks_msec()
	await until([h, g], 20.0, func() -> bool: return h.is_open() and g.is_open())
	ok("the_line_opens", h.is_open() and g.is_open(), "%s/%s %s/%s" % [h.state, g.state, h.blocked, g.blocked])
	print("FAR opened in %d ms" % (Time.get_ticks_msec() - t))
	ok("each_hears_who_it_is", heard.get("h", {}).get("name") == "Bruno" and heard.get("g", {}).get("name") == "Ana", str(heard))

	var small := "{\"t\":\"ping\"}\n".to_utf8_buffer()
	ok("a_line_goes_and_comes", await say([h, g], g.local_port, small) == small)
	var big := Crypto.new().generate_random_bytes(1500000)
	t = Time.get_ticks_msec()
	ok("a_lot_goes_and_comes_whole", await say([h, g], g.local_port, big, 30.0) == big)
	print("FAR 1.5 MB both ways in %d ms" % (Time.get_ticks_msec() - t))
	await until([h, g], 1.0, func() -> bool: return h._links.is_empty() and g._links.is_empty())
	ok("closed_connections_are_let_go", h._links.is_empty() and g._links.is_empty(), "%d %d" % [h._links.size(), g._links.size()])

	# the line drops: both find each other again, with the same code
	var told := [0]
	g.lost.connect(func(): told[0] += 1)
	h._lose(Time.get_ticks_msec())
	t = Time.get_ticks_msec()
	await until([h, g], 40.0, func() -> bool: return told[0] == 1 and h.is_open() and g.is_open())
	ok("a_lost_line_comes_back", told[0] == 1 and h.is_open() and g.is_open(), "%d %s %s" % [told[0], h.state, g.state])
	print("FAR back in %d ms" % (Time.get_ticks_msec() - t))
	ok("and_carries_again", await say([h, g], g.local_port, small) == small)

	# somebody else with the code, while the two are together
	var third := FarLink.new()
	third.join(h.code, {"name": "Caio"})
	await until([h, g, third], 4.0, func() -> bool: return third.is_open())
	ok("a_third_does_not_get_in", not third.is_open() and h.is_open() and g.is_open())
	for l: FarLink in [third, g, h]:
		l.close()

	var alone := FarLink.new()
	alone.join(FarCode.text_of(FarCode.new_secret()), {})
	alone._first_try -= FarLink.NOBODY_MS
	await until([alone], 2.0, func() -> bool: return alone.blocked != "")
	ok("nobody_has_that_code", alone.blocked == "nobody", alone.blocked)
	alone.close()
