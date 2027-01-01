# SPDX-License-Identifier: GPL-3.0-or-later

## One side of portal/far-homes.sh: FAR_ROLE=h writes its code to FAR_CODE_FILE and answers what it gets; FAR_ROLE=g reads it, sends and checks.
extends SceneTree

const FarLink := preload("res://far_link.gd")

var link := FarLink.new()
var relay := TCPServer.new()
var inside: Array = []
var sock: StreamPeerTCP = null
var data := Crypto.new().generate_random_bytes(200000)
var at := 0
var got := PackedByteArray()
var t0 := Time.get_ticks_msec()
var was := ""
var file := OS.get_environment("FAR_CODE_FILE")


func _initialize() -> void:
	if OS.get_environment("FAR_ROLE") == "h":
		relay.listen(0, "127.0.0.1")
		link.host(relay.get_local_port(), {"name": "host"})
		FileAccess.open(file, FileAccess.WRITE).store_string(link.code)
	else:
		link.join(FileAccess.get_file_as_string(file), {"name": "guest"})
	link.opened.connect(func(_i: Dictionary):
		print("HOMES %s open after %d ms, ping %d" % [link.role, Time.get_ticks_msec() - t0, link.ping_ms])
		if link.role == FarLink.GUEST:
			at = 0
			got.clear()
			sock = StreamPeerTCP.new()
			sock.connect_to_host("127.0.0.1", link.local_port))
	link.lost.connect(func():
		t0 = Time.get_ticks_msec()
		print("HOMES %s lost" % link.role))


func _process(_d: float) -> bool:
	link.poll()
	if link.state + link.blocked != was:
		was = link.state + link.blocked
		print("HOMES %s %s %s" % [link.role, link.state, link.blocked])
	while relay.is_listening() and relay.is_connection_available():
		inside.append(relay.take_connection())
	for c: StreamPeerTCP in inside:
		c.poll()
		if c.get_status() == StreamPeerTCP.STATUS_CONNECTED and c.get_available_bytes() > 0:
			c.put_data(c.get_data(mini(c.get_available_bytes(), 16000))[1])
	if sock != null:
		sock.poll()
		if sock.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			if at < data.size():
				at += sock.put_partial_data(data.slice(at, at + 16000))[1]
			if sock.get_available_bytes() > 0:
				got.append_array(sock.get_data(sock.get_available_bytes())[1])
			if got.size() >= data.size():
				print("HOMES g %s %d KB in %d ms, ping %d" % ["whole" if got == data else "DAMAGED", data.size() / 1000, Time.get_ticks_msec() - t0, link.ping_ms])
				sock.disconnect_from_host()
				sock = null
	if Time.get_ticks_msec() > int(OS.get_environment("FAR_SECONDS")) * 1000:
		link.close()
		return true
	return false
