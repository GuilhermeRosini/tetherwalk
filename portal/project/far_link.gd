# SPDX-License-Identifier: GPL-3.0-or-later

## The line between two homes, with no server of ours and nothing opened on a router. The host's app is the room's relay (relay.gd), reached only
## through this line; the guest's app listens on 127.0.0.1 and carries each connection of its game to it, so the game and the protocol know nothing.
##   1. gather: one UDP socket asks two STUN servers which internet address it leaves the router with.
##   2. meet: the two swap those addresses as sealed notes (far_mailbox.gd), found by the room's code (far_code.gd).
##   3. punch: both send to every address of the other at once, so each router lets the other's answers in. A probe is signed with the code.
##   4. open: the same port becomes an ENet connection (order, repeats, splitting), each packet sealed with a key of this meeting only.
## When the line is lost both go back to 1 by themselves; the room waits in the relay meanwhile. Call poll every frame; nothing here blocks.
extends RefCounted

const FarCode := preload("res://far_code.gd")
const FarMailbox := preload("res://far_mailbox.gd")

const HOST := "h"
const GUEST := "g"
const STUN := ["stun.l.google.com:19302", "stun.cloudflare.com:3478", "stun1.l.google.com:19302"]
const STUN_ENV := "COOP_FAR_STUN" # other servers, comma separated ("off": none); the checks' stand-ins
const UPNP_ENV := "COOP_FAR_UPNP" # "0": the router is not asked
const COOKIE := 0x2112A442
const MAGIC := 0x31465754 # "TWF1"
const PROBE := 1
const ACK := 2
const GO := 3
const GO_OK := 4
const PROBE_SIZE := 29
const GATHER_MS := 3500
const KEEP_MS := 20000 # a waiting host asks STUN again this often: the router keeps the port open, and a new address is told
const PUNCH_MS := 150
const PUNCH_SLOW_MS := 1000
const BLOCKED_MS := 25000 # no way through for this long: said to the player (it keeps trying)
const NOBODY_MS := 15000 # a guest that found no note of a host
const GO_MS := 1500
const SWITCH_MS := 200 # the host's last "go" answers go out before the socket changes hands
const ENET_MS := 8000
const MAX_CANDIDATES := 10
const FAN := 200 # one router gives every destination another port, so nobody can name it: that side opens this many, and the other tries ports
const FAN_TRIES := 64 # at random, this many at a time: some tries meet one within seconds
const CHUNK := 16384
const WINDOW := 256 * 1024 # bytes of one connection on their way and not yet taken by the other side
const MAX_LINKS := 12
const CHANNELS := 1

const F_HELLO := 0
const F_OPEN := 1
const F_DATA := 2
const F_CLOSE := 3
const F_CREDIT := 4

signal opened(info: Dictionary) # what the other side said of itself; again after every reconnection
signal lost

var role := HOST
var code := ""
var info := {} # told to the other side on every connection
var relay_port := 0 # host: where the room's relay listens on this device
var local_port := 0 # guest: where this device's game finds it
var state := "off" # gather, meet, punch, open
var blocked := "" # "" or why there is no line yet: "nobody" (no host has this code), "blocked" (no way through), "offline", "busy"
var ever_open := false
var ping_ms := 0

var _master := PackedByteArray()
var _mail: FarMailbox = null
var _udp: PacketPeerUDP = null
var _port := 0
var _nonce := PackedByteArray()
var _mine: Array = [] # [address, port]
var _mapped := {} # STUN server -> "address port"
var _stun: Array = [] # {name, port, item, at, id}
var _since := 0 # of the state
var _asked := 0
var _posted := ""
var _theirs := PackedByteArray()
var _their_places: Array = []
var _later := {} # a note that came while the line was open
var _their_kind := false # the other side's router gives every destination another port
var _spent := {} # meetings that had their connection
var _next_probe := 0
var _fan: Array[PacketPeerUDP] = []
var _fan_at := 0
var _first_try := 0 # since when there has been no line
var _go: Array = []
var _go_at := 0
var _enet: ENetConnection = null
var _peer: ENetPacketPeer = null
var _sure := false # the other side proved it has the code on this connection
var _key_out := PackedByteArray()
var _key_in := PackedByteArray()
var _n_out := 0
var _n_in := 0
var _server: TCPServer = null
var _links := {} # id -> Link
var _next_id := 1
var _upnp: Thread = null
var _upnp_place: Array = []
var _rng := RandomNumberGenerator.new()


class Link:
	var tcp: StreamPeerTCP
	var out := PackedByteArray() # waits for the local connection
	var credit := WINDOW
	var taken := 0 # since the last credit told
	var ending := false # the other side closed it: what is left is still given to the local one


## A new room, with its code
func host(port: int, about: Dictionary) -> void:
	var secret := FarCode.new_secret()
	relay_port = port
	_begin(HOST, secret, about)


## False for a code that cannot be one
func join(text: String, about: Dictionary) -> bool:
	var secret := FarCode.read(text)
	if secret.is_empty():
		return false
	_server = TCPServer.new()
	if _server.listen(0, "127.0.0.1") != OK:
		return false
	local_port = _server.get_local_port()
	_begin(GUEST, secret, about)
	return true


func _begin(as_role: String, secret: PackedByteArray, about: Dictionary) -> void:
	role = as_role
	info = about
	code = FarCode.text_of(secret)
	_master = FarCode.master(secret)
	_mail = FarMailbox.new(_master)
	_mail.note.connect(_on_note)
	_rng.randomize()
	_gather(Time.get_ticks_msec())
	_first_try = Time.get_ticks_msec()
	if OS.get_environment(UPNP_ENV) != "0":
		_upnp = Thread.new()
		_upnp.start(_ask_router.bind(_port))


func close() -> void:
	state = "off"
	_drop_links()
	if _peer != null and _enet != null:
		_peer.peer_disconnect_now()
		_enet.flush()
	_end_enet()
	if _udp != null:
		_udp.close()
		_udp = null
	if _mail != null:
		_mail.close()
	if _server != null:
		_server.stop()


## Closed, and nothing of it runs any more. The router may take seconds to answer: asked again later, or waited for
func gone(wait := false) -> bool:
	if _upnp != null and (wait or not _upnp.is_alive()):
		_upnp.wait_to_finish()
		_upnp = null
	return _upnp == null


func is_open() -> bool:
	return state == "open" and _sure


func poll(now := Time.get_ticks_msec()) -> void:
	if state == "off":
		return
	_mail.poll(now)
	if _upnp != null and not _upnp.is_alive():
		var at: Variant = _upnp.wait_to_finish()
		_upnp = null
		if at is Array and not at.is_empty():
			_upnp_place = at
			if state != "open":
				_tell_places()
	_take_local()
	if state == "open":
		_serve(now)
	elif _udp != null:
		_hear(now)
		if _udp != null:
			match state:
				"gather": _gathering(now)
				"meet": _meeting(now)
				"punch": _punching(now)
	_judge(now)


func _judge(now: int) -> void:
	if is_open():
		blocked = ""
		_first_try = now
		return
	var waited := now - _first_try
	if _mail.trouble != "" and _theirs.is_empty():
		blocked = "busy" if _mail.trouble == "busy" else "offline"
	elif role == GUEST and _theirs.is_empty() and waited > NOBODY_MS:
		blocked = "nobody"
	elif not _theirs.is_empty() and waited > BLOCKED_MS:
		blocked = "blocked"
	elif waited < NOBODY_MS or role == HOST and _theirs.is_empty():
		blocked = ""


# ---- 1. which address this device has on the internet ------------------------------------------------------------------------------

func _gather(now: int) -> void:
	_end_enet()
	if _udp != null:
		_udp.close()
	_udp = PacketPeerUDP.new()
	if _port == 0 or _udp.bind(_port) != OK: # the same port as before keeps the router's way open
		_udp.bind(0)
	_port = _udp.get_local_port()
	_nonce = Crypto.new().generate_random_bytes(8)
	_mapped = {}
	_theirs = PackedByteArray()
	_their_places = []
	_fan.clear()
	_go = []
	_posted = ""
	_ask_stun(now)
	_to("gather", now)
	if not _later.is_empty():
		var d := _later
		_later = {}
		_on_note(d)


func _to(next: String, now: int) -> void:
	state = next
	_since = now


func _ask_stun(now: int) -> void:
	_asked = now
	_stun = []
	var names := OS.get_environment(STUN_ENV)
	for s: String in (names.split(",") if names != "" else PackedStringArray(STUN)):
		if s != "off":
			var at := s.get_slice(":", 0)
			var plain := at.is_valid_ip_address()
			_stun.append({"name": s, "port": s.get_slice(":", 1).to_int(), "at": 0, "id": Crypto.new().generate_random_bytes(12),
				"item": IP.RESOLVER_INVALID_ID if plain else IP.resolve_hostname_queue_item(at, IP.TYPE_IPV4), "ip": at if plain else ""})


func _poll_stun(now: int) -> void:
	for s: Dictionary in _stun:
		if s.ip == "" and s.item != IP.RESOLVER_INVALID_ID:
			match IP.get_resolve_item_status(s.item):
				IP.RESOLVER_STATUS_DONE:
					s.ip = IP.get_resolve_item_address(s.item)
					IP.erase_resolve_item(s.item)
					s.item = IP.RESOLVER_INVALID_ID
				IP.RESOLVER_STATUS_ERROR:
					IP.erase_resolve_item(s.item)
					s.item = IP.RESOLVER_INVALID_ID
		if s.ip != "" and not s.has("done") and now - int(s.at) > 400 and now - _asked < GATHER_MS:
			s.at = now
			var p := PackedByteArray([0, 1, 0, 0, 0x21, 0x12, 0xA4, 0x42])
			p.append_array(s.id)
			_send(p, s.ip, s.port)


# The address in a STUN answer (RFC 8489, XOR-MAPPED-ADDRESS), "" when it is none
static func stun_address(p: PackedByteArray, id: PackedByteArray) -> Array:
	if p.size() < 20 or p[0] != 1 or p[1] != 1 or p.slice(8, 20) != id:
		return []
	var at := 20
	while at + 4 <= p.size():
		var type := p[at] << 8 | p[at + 1]
		var n := p[at + 2] << 8 | p[at + 3]
		if type == 0x20 and n >= 8 and at + 4 + n <= p.size() and p[at + 5] == 1:
			var port := (p[at + 6] << 8 | p[at + 7]) ^ 0x2112
			return ["%d.%d.%d.%d" % [p[at + 8] ^ 0x21, p[at + 9] ^ 0x12, p[at + 10] ^ 0xA4, p[at + 11] ^ 0x42], port]
		at += 4 + n + (4 - n % 4) % 4
	return []


func _gathering(now: int) -> void:
	_poll_stun(now)
	if _mapped.size() >= 2 or _mapped.size() == _stun.size() or now - _asked > GATHER_MS:
		_to("meet", now)
		_tell_places()


# Every address this device may be reached at, the nearest first: its own on this network (both may be in one home), one the internet sees
# by itself (IPv6), and what STUN and the router say
func _places() -> Array:
	var out: Array = []
	var add := func(ip: String, port: int) -> void:
		if port > 0 and not out.has([ip, port]) and out.size() < MAX_CANDIDATES:
			out.append([ip, port])
	var six: Array = []
	for ip: String in IP.get_local_addresses():
		if is_private(ip):
			add.call(ip, _port)
		elif ":" in ip and ip.substr(0, 1) in ["2", "3"] and six.size() < 3:
			six.append(ip)
	out.resize(mini(out.size(), 4)) # the same array: `add` holds it
	for ip: String in six:
		add.call(ip, _port)
	for s: String in _mapped:
		add.call(_mapped[s][0], _mapped[s][1])
	if not _upnp_place.is_empty():
		add.call(_upnp_place[0], _upnp_place[1])
	return out


static func is_private(ip: String) -> bool:
	if ":" in ip or ip.begins_with("127."):
		return false
	var p := ip.split(".")
	if p.size() != 4:
		return false
	return p[0] == "10" or p[0] == "192" and p[1] == "168" or p[0] == "172" and p[1].to_int() in range(16, 32) or p[0] == "100" and p[1].to_int() in range(64, 128)


func _tell_places() -> void:
	_mine = _places()
	var data := {"v": 1, "r": role, "n": _nonce.hex_encode(), "c": _mine, "s": _many_ports()}
	var text := JSON.stringify(data)
	if text != _posted:
		_posted = text
		_mail.post(data)


# Each STUN server saw another port: the router gives every destination its own
func _many_ports() -> bool:
	var ports := {}
	for s: String in _mapped:
		ports[_mapped[s][1]] = true
	return ports.size() > 1


# On a thread of its own: a router that offers it opens the port by itself
func _ask_router(port: int) -> Array:
	var u := UPNP.new()
	if u.discover(2000, 2, "InternetGatewayDevice") != UPNP.UPNP_RESULT_SUCCESS or u.get_gateway() == null or not u.get_gateway().is_valid_gateway():
		return []
	if u.add_port_mapping(port, port, "Tetherwalk", "UDP", 7200) != UPNP.UPNP_RESULT_SUCCESS:
		return []
	var ip := u.query_external_address()
	return [ip, port] if ip.is_valid_ip_address() and not is_private(ip) else []


# ---- 2. the other side's note --------------------------------------------------------------------------------------------------------

func _on_note(d: Dictionary) -> void:
	if str(d.get("r", "")) == role or not str(d.get("r", "")) in [HOST, GUEST]:
		return
	if state == "open": # it lost the line first: read once this side has noticed too
		_later = d
		return
	var n := str(d.get("n", ""))
	var places: Variant = d.get("c")
	if n.length() != 16 or not n.is_valid_hex_number() or not places is Array or _spent.has(n):
		return
	var good: Array = []
	for p: Variant in places:
		if p is Array and p.size() == 2 and str(p[0]).is_valid_ip_address() and (p[1] is float or p[1] is int) and int(p[1]) > 0 and int(p[1]) < 65536 and good.size() < MAX_CANDIDATES:
			good.append([str(p[0]), int(p[1])])
	if n.hex_decode() != _theirs:
		_go = []
	_theirs = n.hex_decode()
	_their_places = good
	_their_kind = is_same(d.get("s"), true)


func _meeting(now: int) -> void:
	_poll_stun(now)
	if not _theirs.is_empty():
		_to("punch", now)
		_first_try = now if not ever_open else _first_try
	elif now - _asked > KEEP_MS:
		_ask_stun(now)


# ---- 3. the way through both routers -------------------------------------------------------------------------------------------------

func _signed(kind: int, from: String, a: PackedByteArray, b: PackedByteArray) -> PackedByteArray:
	return FarCode.key_of(_master, "punch" + from + str(kind), a + b).slice(0, 16)


func _say(kind: int, ip: String, port: int) -> void:
	var p := PackedByteArray()
	p.resize(5)
	p.encode_u32(0, MAGIC)
	p[4] = kind
	p.append_array(_nonce)
	p.append_array(_signed(kind, role, _nonce, _theirs))
	_send(p, ip, port)


func _send(p: PackedByteArray, ip: String, port: int) -> void:
	if _udp.set_dest_address(ip, port) == OK:
		_udp.put_packet(p)


func _punching(now: int) -> void:
	_poll_stun(now)
	if not _go.is_empty():
		if role == HOST:
			if now - _go_at > SWITCH_MS:
				_open_line(now)
		elif now - _go_at > GO_MS: # the answer may be lost: the host is there, its probe's answer came
			_open_line(now)
		elif now >= _next_probe:
			_next_probe = now + 100
			_say(GO, _go[0], _go[1])
		return
	if now < _next_probe:
		return
	_next_probe = now + (PUNCH_MS if now - _since < BLOCKED_MS else PUNCH_SLOW_MS)
	for p: Array in _their_places:
		_say(PROBE, p[0], p[1])
	if _many_ports() != _their_kind and now - _since > 600: # the plain way first
		_spread()
	if now - _asked > KEEP_MS:
		_ask_stun(now)


# The far side of a router is a public IPv4 address
func _far_places() -> Array:
	return _their_places.filter(func(p: Array) -> bool: return not ":" in p[0] and not is_private(p[0]))


func _spread() -> void:
	var far := _far_places()
	if far.is_empty():
		return
	if _their_kind:
		for i in FAN_TRIES:
			_say(PROBE, far[0][0], _rng.randi_range(1024, 65535))
		return
	for i in 25: # opened and kept open a few at a time
		if _fan.size() < FAN:
			var u := PacketPeerUDP.new()
			if u.bind(0) != OK:
				return
			_fan.append(u)
			_fan_at = _fan.size() - 1
		else:
			_fan_at = (_fan_at + 1) % FAN
		var plain := _udp
		_udp = _fan[_fan_at]
		_say(PROBE, far[0][0], far[0][1])
		_udp = plain


# A probe of the other side came in by one of the fan's ports: that one is the way
func _hear_fan() -> void:
	for u: PacketPeerUDP in _fan:
		if u.get_available_packet_count() > 0:
			_udp.close()
			_udp = u
			_port = u.get_local_port()
			_fan.clear()
			return


func _hear(now: int) -> void:
	if not _fan.is_empty():
		_hear_fan()
	for i in 64:
		if _udp == null or _udp.get_available_packet_count() == 0:
			return
		var p := _udp.get_packet()
		var ip := _udp.get_packet_ip()
		var port := _udp.get_packet_port()
		if p.size() == PROBE_SIZE and p.decode_u32(0) == MAGIC:
			if not _theirs.is_empty() and p.slice(5, 13) == _theirs and p.slice(13) == _signed(p[4], HOST if role == GUEST else GUEST, _theirs, _nonce):
				_heard(p[4], ip, port, now)
			continue
		for s: Dictionary in _stun:
			var at := stun_address(p, s.id)
			if not at.is_empty():
				s["done"] = true
				var new: bool = _mapped.get(s.name) != at
				_mapped[s.name] = at
				if new and state != "gather":
					_tell_places()


func _heard(kind: int, ip: String, port: int, now: int) -> void:
	if state != "punch":
		if state != "meet":
			return
		_to("punch", now)
	match kind:
		PROBE:
			_say(ACK, ip, port)
			if role == GUEST and _go.is_empty(): # it may be the only address that works
				_say(PROBE, ip, port)
		ACK:
			if role == GUEST and _go.is_empty():
				_go = [ip, port]
				_go_at = now
				_say(GO, ip, port)
		GO:
			if role == HOST:
				if _go.is_empty():
					_go = [ip, port]
					_go_at = now
				_say(GO_OK, ip, port)
		GO_OK:
			if role == GUEST and not _go.is_empty():
				_go_at = mini(_go_at, now - GO_MS + SWITCH_MS + 100) # a moment for the host to change over


# ---- 4. the connection ---------------------------------------------------------------------------------------------------------------

func _open_line(now: int) -> void:
	_udp.close()
	_udp = null
	_enet = ENetConnection.new()
	if _enet.create_host_bound("*", _port, 2 if role == HOST else 1, CHANNELS) != OK:
		_enet = null
		_gather(now)
		return
	var h := _nonce if role == HOST else _theirs
	var g := _theirs if role == HOST else _nonce
	_key_out = FarCode.key_of(_master, "line" + role, h + g)
	_key_in = FarCode.key_of(_master, "line" + (HOST if role == GUEST else GUEST), h + g)
	_n_out = 0
	_n_in = 0
	_sure = false
	_peer = null
	if role == GUEST:
		_peer = _enet.connect_to_host(_go[0], _go[1], CHANNELS)
	_to("open", now)


func _end_enet() -> void:
	if _enet != null:
		_enet.destroy()
	_enet = null
	_peer = null
	_sure = false


func _context(n: int) -> PackedByteArray:
	var c := PackedByteArray()
	c.resize(8)
	c.encode_u64(0, n)
	return c


func _frame(type: int, id: int, data := PackedByteArray()) -> void:
	if _peer == null:
		return
	var p := PackedByteArray([type, id & 255, id >> 8])
	p.append_array(data)
	_peer.send(0, FarCode.seal(_key_out, _context(_n_out), p), ENetPacketPeer.FLAG_RELIABLE)
	_n_out += 1


func _serve(now: int) -> void:
	for i in 256:
		var ev: Array = _enet.service(0)
		match ev[0]:
			ENetConnection.EVENT_CONNECT:
				if role == HOST and _peer != null: # only one: a second is somebody else
					(ev[1] as ENetPacketPeer).reset()
					continue
				_peer = ev[1]
				_peer.set_timeout(32, 5000, 9000)
				_frame(F_HELLO, 0, JSON.stringify(info).to_utf8_buffer())
			ENetConnection.EVENT_DISCONNECT:
				if ev[1] == _peer:
					_lose(now)
					return
			ENetConnection.EVENT_RECEIVE:
				var from: ENetPacketPeer = ev[1]
				var p := from.get_packet()
				if from == _peer and not _take(p, now):
					_lose(now)
					return
			ENetConnection.EVENT_ERROR:
				_lose(now)
				return
			_:
				break
	if not _sure:
		if now - _since > ENET_MS:
			_lose(now)
		return
	ping_ms = int(_peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))
	for id: int in _links.keys():
		_move(id, _links[id])


func _lose(now: int) -> void:
	var was := _sure
	_drop_links()
	if was:
		_first_try = now
	_gather(now)
	if was:
		lost.emit()


# One sealed frame of the other side. False: it is not from who has the code, and the line goes
func _take(box: PackedByteArray, now: int) -> bool:
	var p: Variant = FarCode.open(_key_in, _context(_n_in), box)
	if p == null or p.size() < 3:
		return false
	_n_in += 1
	var id: int = p[1] | p[2] << 8
	var data: PackedByteArray = p.slice(3)
	if p[0] == F_HELLO:
		if _sure:
			return false
		var d: Variant = JSON.parse_string(data.get_string_from_utf8())
		_sure = true
		ever_open = true
		_spent[_theirs.hex_encode()] = true
		opened.emit(d if d is Dictionary else {})
		return state == "open"
	if not _sure:
		return false
	match p[0]:
		F_OPEN:
			if role == HOST and not _links.has(id) and _links.size() < MAX_LINKS:
				var l := Link.new()
				l.tcp = StreamPeerTCP.new()
				if l.tcp.connect_to_host("127.0.0.1", relay_port) == OK:
					_links[id] = l
					return true
			_frame(F_CLOSE, id)
		F_DATA:
			if _links.has(id):
				var l: Link = _links[id]
				l.out.append_array(data)
				if l.out.size() > WINDOW + CHUNK: # it does not keep to the credit
					_cut(id, true)
		F_CLOSE:
			if _links.has(id):
				_links[id].ending = true
		F_CREDIT:
			if _links.has(id) and data.size() == 4:
				_links[id].credit = mini(_links[id].credit + data.decode_u32(0), WINDOW)
	return true


# ---- the game's own connections ------------------------------------------------------------------------------------------------------

func _take_local() -> void:
	if _server == null:
		return
	while _server.is_connection_available():
		var tcp := _server.take_connection()
		if not is_open() or _links.size() >= MAX_LINKS: # the game tries again by itself
			tcp.disconnect_from_host()
			continue
		tcp.set_no_delay(true)
		var l := Link.new()
		l.tcp = tcp
		while _links.has(_next_id):
			_next_id = _next_id % 65000 + 1
		_links[_next_id] = l
		_frame(F_OPEN, _next_id)
		_next_id = _next_id % 65000 + 1


func _write(l: Link) -> void:
	while not l.out.is_empty():
		var r := l.tcp.put_partial_data(l.out.slice(0, CHUNK))
		if r[0] != OK or r[1] <= 0:
			return
		l.out = l.out.slice(r[1])
		l.taken += r[1]


func _move(id: int, l: Link) -> void:
	l.tcp.poll()
	var st := l.tcp.get_status()
	if st == StreamPeerTCP.STATUS_CONNECTING:
		return
	if st != StreamPeerTCP.STATUS_CONNECTED:
		_cut(id, true)
		return
	_write(l)
	if l.ending:
		if l.out.is_empty():
			_cut(id, false)
		return
	if l.taken >= WINDOW / 4:
		var c := PackedByteArray()
		c.resize(4)
		c.encode_u32(0, l.taken)
		_frame(F_CREDIT, id, c)
		l.taken = 0
	while l.credit > 0:
		var n := mini(mini(l.tcp.get_available_bytes(), CHUNK), l.credit)
		if n <= 0:
			return
		var r := l.tcp.get_data(n)
		if r[0] != OK:
			return
		l.credit -= n
		_frame(F_DATA, id, r[1])


func _cut(id: int, tell: bool) -> void:
	var l: Link = _links[id]
	_links.erase(id)
	l.tcp.disconnect_from_host()
	if tell:
		_frame(F_CLOSE, id)


func _drop_links() -> void:
	for id: int in _links:
		_links[id].tcp.disconnect_from_host()
	_links.clear()
