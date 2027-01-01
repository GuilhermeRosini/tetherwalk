# SPDX-License-Identifier: GPL-3.0-or-later

## The mailbox two devices find each other through: short sealed notes on a public ntfy server (https://ntfy.sh). Its name and the seal come from
## the room's code (far_code.gd), so the server holds unreadable bytes under a meaningless name, for 12 hours at most; it sees each device's internet
## address, as any website does. Nothing of the game goes through it. The scheme is the one of Mario Party Trinity Online.
## Reading is one long request that gives the notes already there and then each new one; a note is one POST. Call poll often; nothing blocks.
extends RefCounted

const FarCode := preload("res://far_code.gd")

const SERVER := "https://ntfy.sh"
const ENV := "COOP_FAR_MAILBOX" # another ntfy server; http:// is taken too (a stand-in, in the checks)
const MAX_NOTE := 2800 # bytes of a note before it is sealed
const MAX_LINE := 16384
const QUIET_MS := 75000 # ntfy says something every 45 s: a longer silence is a dead line
const CONNECT_MS := 12000
const AGAIN_MS := [1000, 2000, 4000, 8000, 15000]

signal note(data: Dictionary)

var trouble := "" # why it does not work at the moment, "" when it does: "unreachable", "busy" (the server asks for a pause)

var _key: PackedByteArray
var _topic := ""
var _host := ""
var _port := -1
var _tls := false
var _reader := HTTPClient.new()
var _reading := false # the request of this connection was made
var _buf := PackedByteArray()
var _since := "all"
var _heard := 0
var _next := 0 # when the reader tries again
var _fails := 0
var _outbox: Array[PackedByteArray] = []
var _writer: HTTPClient = null
var _w_sent := false
var _w_since := 0
var _w_next := 0
var _w_fails := 0


func _init(master: PackedByteArray, server := "") -> void:
	_key = FarCode.key_of(master, "mailbox")
	_topic = FarCode.topic(master)
	var url := server if server != "" else OS.get_environment(ENV) if OS.get_environment(ENV) != "" else SERVER
	_tls = url.begins_with("https://")
	var rest := url.get_slice("://", 1).trim_suffix("/")
	_host = rest.get_slice(":", 0)
	_port = rest.get_slice(":", 1).to_int() if ":" in rest else -1


## Sends a note when the line allows it. Only the newest matters: one that still waits is replaced
func post(data: Dictionary) -> void:
	var text := JSON.stringify(data).to_utf8_buffer()
	if text.size() > MAX_NOTE:
		return
	_outbox = [Marshalls.raw_to_base64(FarCode.seal(_key, PackedByteArray(), text)).to_utf8_buffer()]


func sending() -> bool:
	return not _outbox.is_empty() or _writer != null


func poll(now: int) -> void:
	_read(now)
	_write(now)


func close() -> void:
	_reader.close()
	_reading = false
	if _writer != null:
		_writer.close()
		_writer = null
	_outbox.clear()


func _connect(c: HTTPClient) -> bool:
	return c.connect_to_host(_host, _port, TLSOptions.client() if _tls else null) == OK


func _read(now: int) -> void:
	if now < _next:
		return
	_reader.poll()
	match _reader.get_status():
		HTTPClient.STATUS_DISCONNECTED:
			_reading = false
			_buf.clear()
			_heard = now
			if not _connect(_reader):
				_read_again(now, "unreachable")
		HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_REQUESTING:
			if now - _heard > CONNECT_MS:
				_read_again(now, "unreachable")
		HTTPClient.STATUS_CONNECTED:
			if _reading: # an answer without a body, or its end: ask again
				_read_again(now, "" if _reader.get_response_code() == 200 else "busy")
				return
			_reading = true
			_heard = now
			if _reader.request(HTTPClient.METHOD_GET, "/%s/json?since=%s" % [_topic, _since], ["User-Agent: Tetherwalk"]) != OK:
				_read_again(now, "unreachable")
		HTTPClient.STATUS_BODY:
			if _reader.get_response_code() != 200:
				_read_again(now, "busy")
				return
			while _reader.get_status() == HTTPClient.STATUS_BODY:
				var chunk := _reader.read_response_body_chunk()
				if chunk.is_empty():
					break
				_heard = now
				_fails = 0
				trouble = ""
				_buf.append_array(chunk)
			_lines()
			if now - _heard > QUIET_MS or _buf.size() > MAX_LINE:
				_read_again(now, "unreachable")
		_:
			_read_again(now, "unreachable")


func _read_again(now: int, why: String) -> void:
	_reader.close()
	_reading = false
	_buf.clear()
	if why != "":
		trouble = why
	_next = now + AGAIN_MS[mini(_fails, AGAIN_MS.size() - 1)]
	_fails += 1


func _lines() -> void:
	while true:
		var nl := _buf.find(10)
		if nl < 0:
			return
		var line := _buf.slice(0, nl).get_string_from_utf8()
		_buf = _buf.slice(nl + 1)
		var j := JSON.new()
		if j.parse(line) != OK or not j.data is Dictionary or str(j.data.get("event", "")) != "message":
			continue
		var id := str(j.data.get("id", ""))
		if id.is_valid_identifier() or id.is_valid_int() or id.length() == 12:
			_since = id.uri_encode()
		var box := Marshalls.base64_to_raw(str(j.data.get("message", ""))) if str(j.data.get("message", "")).length() % 4 == 0 else PackedByteArray()
		var text: Variant = FarCode.open(_key, PackedByteArray(), box) # a note of somebody without the code is dropped
		if text == null:
			continue
		var d: Variant = JSON.parse_string((text as PackedByteArray).get_string_from_utf8())
		if d is Dictionary:
			note.emit(d)


func _write(now: int) -> void:
	if _writer == null:
		if _outbox.is_empty() or now < _w_next:
			return
		_writer = HTTPClient.new()
		_w_sent = false
		_w_since = now
		if not _connect(_writer):
			_write_failed(now, "unreachable")
		return
	_writer.poll()
	match _writer.get_status():
		HTTPClient.STATUS_CONNECTED, HTTPClient.STATUS_BODY:
			if not _w_sent:
				_w_sent = true
				if _writer.request_raw(HTTPClient.METHOD_POST, "/" + _topic, ["User-Agent: Tetherwalk", "Content-Type: text/plain"], _sending()) != OK:
					_write_failed(now, "unreachable")
			elif _writer.has_response() or _writer.get_status() == HTTPClient.STATUS_CONNECTED:
				if _writer.get_response_code() == 200:
					if not _outbox.is_empty() and _outbox[0] == _now_sent:
						_outbox.clear()
					_w_fails = 0
					_writer.close()
					_writer = null
				else:
					_write_failed(now, "busy")
			elif now - _w_since > CONNECT_MS:
				_write_failed(now, "unreachable")
		HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_REQUESTING:
			if now - _w_since > CONNECT_MS:
				_write_failed(now, "unreachable")
		_:
			_write_failed(now, "unreachable")


var _now_sent := PackedByteArray()

func _sending() -> PackedByteArray:
	_now_sent = _outbox[0] if not _outbox.is_empty() else PackedByteArray()
	return _now_sent


func _write_failed(now: int, why: String) -> void:
	trouble = why
	_writer.close()
	_writer = null
	_w_next = now + AGAIN_MS[mini(_w_fails, AGAIN_MS.size() - 1)]
	_w_fails += 1
