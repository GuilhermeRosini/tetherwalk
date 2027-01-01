# SPDX-License-Identifier: GPL-3.0-or-later

## The code of a game between two homes, and what both devices make of it: plain functions, no scene (tests/check_far.gd).
## A code is 12 characters in three groups of four, like K7PM-4XQ2-HT9C: 56 random bits (the secret) and a 4-bit check, so that most typing
## mistakes are told at once, from an alphabet without 0, O, 1 and I. From the secret come the name of the mailbox the two devices find each
## other through (far_mailbox.gd) and the keys that seal everything they say. The scheme and the format are those of Mario Party Trinity Online
## and of drwienerful's room codes (GPL-3.0-or-later), written anew here.
extends RefCounted

const ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const LENGTH := 12
const SECRET := 7 # bytes
const STRETCH := 20000 # rounds from the secret to the master key: guessing codes from the mailbox's name costs that much more
const IV := 16
const MAC := 16


static func new_secret() -> PackedByteArray:
	return Crypto.new().generate_random_bytes(SECRET)


static func text_of(secret: PackedByteArray) -> String:
	var bits := secret.duplicate()
	bits.append(_check(secret) << 4)
	var out := ""
	for i in LENGTH:
		var at := i * 5
		var two := bits[at >> 3] << 8 | (bits[(at >> 3) + 1] if (at >> 3) + 1 < bits.size() else 0)
		out += ALPHABET[two >> (11 - (at & 7)) & 31]
		if i % 4 == 3 and i + 1 < LENGTH:
			out += "-"
	return out


## The characters of a typed or pasted code: capitals, without dashes and spaces. Others are left out
static func filter(raw: String) -> String:
	var out := ""
	for c in raw.to_upper():
		if c in ALPHABET:
			out += c
	return out.left(LENGTH)


## The secret of a code, empty for one that is not whole or was mistyped
static func read(raw: String) -> PackedByteArray:
	var t := filter(raw)
	if t.length() != LENGTH:
		return PackedByteArray()
	var bits := PackedByteArray()
	bits.resize(SECRET + 1)
	for i in LENGTH:
		var v := ALPHABET.find(t[i])
		for b in 5:
			if v >> (4 - b) & 1:
				var at := i * 5 + b
				bits[at >> 3] |= 0x80 >> (at & 7)
	var secret := bits.slice(0, SECRET)
	return secret if bits[SECRET] >> 4 == _check(secret) else PackedByteArray()


static func _check(secret: PackedByteArray) -> int:
	return _sha("tetherwalk far code".to_utf8_buffer() + secret)[0] >> 4


static func _sha(data: PackedByteArray) -> PackedByteArray:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(data)
	return h.finish()


static func hmac(key: PackedByteArray, data: PackedByteArray) -> PackedByteArray:
	return Crypto.new().hmac_digest(HashingContext.HASH_SHA256, key, data)


## The master key of a room. Takes some tens of milliseconds: once per room
static func master(secret: PackedByteArray) -> PackedByteArray:
	var k := _sha("tetherwalk far 1".to_utf8_buffer() + secret)
	for i in STRETCH:
		k = _sha(k + secret)
	return k


static func key_of(master_key: PackedByteArray, what: String, more := PackedByteArray()) -> PackedByteArray:
	return hmac(master_key, what.to_utf8_buffer() + more)


## The mailbox's name: it says nothing to who does not have the code
static func topic(master_key: PackedByteArray) -> String:
	return "tw" + key_of(master_key, "topic").hex_encode().left(40)


## Encrypts and signs: IV, AES-256-CBC, HMAC-SHA256 cut to 16 bytes over the context too (who says it, and its number), so that nothing can be
## said again in another place.
static func seal(key: PackedByteArray, context: PackedByteArray, data: PackedByteArray, iv := PackedByteArray()) -> PackedByteArray:
	if iv.is_empty():
		iv = Crypto.new().generate_random_bytes(IV)
	var pad := 16 - data.size() % 16
	var plain := data.duplicate()
	for i in pad:
		plain.append(pad)
	var aes := AESContext.new()
	aes.start(AESContext.MODE_CBC_ENCRYPT, _enc(key), iv)
	var out := iv + aes.update(plain)
	aes.finish()
	return out + hmac(_mac(key), context + out).slice(0, MAC)


## The data, or null when it was not sealed with this key and context
static func open(key: PackedByteArray, context: PackedByteArray, box: PackedByteArray) -> Variant:
	var n := box.size() - MAC
	if n < IV + 16 or n % 16 != 0:
		return null
	var body := box.slice(0, n)
	if not Crypto.new().constant_time_compare(hmac(_mac(key), context + body).slice(0, MAC), box.slice(n)):
		return null
	var aes := AESContext.new()
	aes.start(AESContext.MODE_CBC_DECRYPT, _enc(key), body.slice(0, IV))
	var plain := aes.update(body.slice(IV))
	aes.finish()
	var pad := plain[plain.size() - 1]
	return plain.slice(0, plain.size() - pad) if pad >= 1 and pad <= 16 else null


static func _enc(key: PackedByteArray) -> PackedByteArray:
	return hmac(key, "enc".to_utf8_buffer())


static func _mac(key: PackedByteArray) -> PackedByteArray:
	return hmac(key, "mac".to_utf8_buffer())
