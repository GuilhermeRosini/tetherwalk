# SPDX-License-Identifier: GPL-3.0-or-later

## The landscape behind the start menu (start_menu.gd): one per game, and two travellers held together by the tether. Every pixel
## comes from a rule or from the small drawings below: nothing is taken from the games.
##
## The land is one small image at the view's own shape, made when the view or the game changes and stretched with nearest filtering;
## the clouds, the glints, the sparks and the grass move over it about ten times a second (not at all with Reduce motion or a still
## background).
extends Control

const Motion := preload("res://motion.gd")
const UiPrefs := preload("res://ui_prefs.gd")

const ROWS := 180 # art pixels of a view's height, at least
const TICK := 0.1
const BAYER: Array[int] = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]

# sky: from the top to the horizon; far, mid and near: the hills, each with its lit edge; grass: dark, mid and light; spark: what drifts
const LOOKS := {
	"emerald": {
		"sky": ["2f7fb5", "4fa6cc", "7cc9dc", "b4e6e4", "e2f6e6"], "cloud": ["ffffff", "c9e9ee"],
		"far": ["5fa9a8", "79bfb7"], "mid": ["2f8a63", "49a877"], "water": ["2a7fb0", "3f97c2", "9fe0ea"],
		"grass": ["1c6b45", "2a8a55", "52b46c"], "path": ["d8c48a", "c2aa6e"], "spark": "ffffff", "kind": "sea",
	},
	"firered": {
		"sky": ["3b2452", "7a3158", "bf4a4c", "ec7c43", "f9bd63"], "cloud": ["f4a679", "c96a5f"],
		"far": ["5c2f4f", "7c3e55"], "mid": ["7a3b3a", "9c4f3f"], "water": ["f08a3c", "f7b04e", "ffe79a"],
		"grass": ["6a3f22", "92592a", "c98a3c"], "path": ["e0b27a", "c4935f"], "spark": "ffcf5a", "kind": "volcano",
	},
	"leafgreen": {
		"sky": ["58a9c9", "86c9d3", "b2e2cf", "d9f0c4", "f4f7cf"], "cloud": ["ffffff", "dcefdc"],
		"far": ["7cb58a", "93c797"], "mid": ["3f8a4a", "5aa557"], "water": ["3f8a4a", "5aa557", "9fd070"],
		"grass": ["2f6f2c", "4b9136", "86bd4a"], "path": ["d9cb90", "c0ae70"], "spark": "a6da5c", "kind": "forest",
	},
}

# The two travellers, seen from behind: k outline, h cap, H its light, s skin, j jacket, J its light, b bag, B its light, t trousers
const TRAVELLER := [
	"....kkkkkk....",
	"...khhhhhhk...",
	"..khHHHHhhhk..",
	"..khHHhhhhhk..",
	"..khhhhhhhhk..",
	"..kkhhhhhhkk..",
	"..kskkkkkksk..",
	"...kksssskk...",
	"..kjjbbbbjjk..",
	".kjjbBBBBbjjk.",
	".kjjbBBBBbjjk.",
	".kjjbbbbbbjjk.",
	".kskbBBBBbksk.",
	"..kkbbbbbbkk..",
	"...kttttttk...",
	"...kttkkttk...",
	"...ktk..ktk...",
	"...kkk..kkk...",
]
const COATS := [
	{"k": "202633", "h": "d8433f", "H": "f47a66", "s": "f2bf94", "j": "2f6fc0", "b": "f0c24a", "B": "ffe08a", "t": "39435c"},
	{"k": "202633", "h": "2f9e6a", "H": "66cf95", "s": "c98d62", "j": "e9ecf2", "b": "c85a8e", "B": "ec8cb4", "t": "4a3f63"},
]
const TETHER := ["ffd45a", "fff2b8"]
const TUFT := ["..l.....l.", ".ml..l..lm", ".mml.lm.mm", "dmmlmlmlmm", "ddmmmmmmdd", ".dddddddd."]
const TUFT_BENT := ["...l.....l", "..ml..l.lm", ".mml.lm.mm", "dmmlmlmlmm", "ddmmmmmmdd", ".dddddddd."]

var look := "emerald"
var _land: ImageTexture
var _clouds: Array = [] # [texture, x, y, speed]
var _people: Array = []
var _tufts: Array = []
var _sparks: Array = [] # [x, y, phase]
var _art := Vector2i.ZERO
var _ground := 0 # the first row of the near ground
var _t := 0.0
var _wait := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	clip_contents = true
	resized.connect(_rebuild)
	_rebuild()


func set_look(id: String) -> void:
	if not LOOKS.has(id):
		id = "emerald"
	if id != look:
		look = id
		_rebuild()


func moves() -> bool:
	return Motion.enabled() and UiPrefs.background() == "animated"


func _process(delta: float) -> void:
	if not is_visible_in_tree() or not moves() or not get_window().has_focus():
		return
	_wait += delta
	if _wait >= TICK:
		_t += minf(_wait, 0.5)
		_wait = 0.0
		queue_redraw()


# How many view units one art pixel takes
func art_scale() -> float:
	return maxf(1.0, floorf(size.y / ROWS))


func _rebuild() -> void:
	if size.x < 2.0 or size.y < 2.0:
		return
	_art = Vector2i((size / art_scale()).ceil())
	_ground = _art.y - maxi(44, int(_art.y * 0.26))
	_land = ImageTexture.create_from_image(land_image(look, _art, _ground))
	var l: Dictionary = LOOKS[look]
	_clouds.clear()
	for i in maxi(3, int(_art.x / 80.0)):
		_clouds.append([ImageTexture.create_from_image(cloud_image(i * 7 + 3, l.cloud)), _noise(i * 31) * (_art.x + 60), 8 + _noise(i * 17 + 5) * _art.y * 0.28, 1.2 + _noise(i) * 2.0])
	_people = COATS.map(func(c): return ImageTexture.create_from_image(sprite(TRAVELLER, c)))
	var g := {"d": l.grass[0], "m": l.grass[1], "l": l.grass[2]}
	_tufts = [ImageTexture.create_from_image(sprite(TUFT, g)), ImageTexture.create_from_image(sprite(TUFT_BENT, g))]
	_sparks.clear()
	for i in 26:
		_sparks.append([_noise(i * 13 + 1), _noise(i * 29 + 2), _noise(i * 7 + 3)])
	queue_redraw()


func _draw() -> void:
	if _land == null:
		return
	var s := art_scale()
	var foot := size.y - _art.y * s # the art is a little taller than the view: it stands on the view's foot
	draw_set_transform(Vector2(0, foot), 0.0, Vector2(s, s))
	draw_texture(_land, Vector2.ZERO)
	var l: Dictionary = LOOKS[look]
	for c: Array in _clouds:
		var w: float = c[0].get_width()
		draw_texture(c[0], Vector2(floorf(fposmod(c[1] + _t * c[3], _art.x + w) - w), floorf(c[2])))
	_draw_sparks(l)
	_draw_people()
	# the tall grass at the foot, two rows, each tuft bending in its turn
	for row in 2:
		var y := _art.y - 13 + row * 7
		for i in int(_art.x / 9.0) + 2:
			var bent := int(_t * 1.5 + i * 0.35 + row) % 5 == 0
			draw_texture(_tufts[1 if bent else 0], Vector2(i * 9 - 4 - row * 4, y))


func _draw_sparks(l: Dictionary) -> void:
	var col := Color(l.spark)
	var horizon := _ground - 26
	for p: Array in _sparks:
		match l.kind:
			"sea": # glints on the water
				if fposmod(_t * 0.5 + p[2], 1.0) < 0.35:
					draw_rect(Rect2(floorf(p[0] * _art.x), horizon + 3 + floorf(p[1] * 17), 3, 1), Color(l.water[2]))
			"volcano": # embers going up
				var up := fposmod(p[1] + _t * 0.05, 1.0)
				draw_rect(Rect2(floorf(p[0] * _art.x + sin(_t + p[2] * 6.0) * 3.0), floorf(_ground - up * _ground * 0.8), 1, 1), Color(col, 1.0 - up * 0.7))
			_: # leaves coming down across the wind
				var down := fposmod(p[1] + _t * 0.04, 1.0)
				draw_rect(Rect2(floorf(fposmod(p[0] * _art.x + _t * 7.0 + p[2] * 30.0, _art.x)), floorf(down * _ground), 2, 1), col)


# Side by side on the path, off the middle where the menu stands, a slack line between their hands
func _draw_people() -> void:
	var at := _people_at()
	var a := Vector2(at.x, at.y - (1 if int(_t * 2.0) % 4 == 0 else 0))
	var b := Vector2(at.x + 32, at.y + 2 - (1 if int(_t * 2.0 + 2.0) % 4 == 0 else 0))
	for p: Vector2 in [a, b]:
		draw_rect(Rect2(p.x + 2, at.y + 17 + (2 if p == b else 0), 10, 2), Color(0, 0, 0, 0.25))
	draw_texture(_people[0], a)
	draw_texture(_people[1], b)
	var from := a + Vector2(12, 12)
	var to := b + Vector2(1, 12)
	var n := int(to.x - from.x)
	for i in n + 1:
		var k := float(i) / n
		var y := lerpf(from.y, to.y, k) + 5.0 * 4.0 * k * (1.0 - k)
		var lit := posmod(i - int(_t * 8.0), 12) < 2
		draw_rect(Rect2(from.x + i, floorf(y), 1, 1), Color(TETHER[1 if lit else 0]))


func _people_at() -> Vector2i:
	return Vector2i(maxi(6, int(_art.x * 0.14) - 23), _ground + 5)


# ---- the drawings ----------------------------------------------------------------------------------------------------------------

static func _noise(n: int) -> float:
	var h := (n * 374761393 + 668265263) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	return float((h ^ (h >> 16)) & 0xffff) / 65536.0


static func sprite(rows: Array, colours: Dictionary) -> Image:
	var img := Image.create_empty(str(rows[0]).length(), rows.size(), false, Image.FORMAT_RGBA8)
	for y in rows.size():
		for x in str(rows[y]).length():
			if colours.has(rows[y][x]):
				img.set_pixel(x, y, Color(colours[rows[y][x]]))
	return img


# A flat-footed cloud of a few round puffs, its foot in shade
static func cloud_image(seed_n: int, colours: Array) -> Image:
	var w := 34 + int(_noise(seed_n) * 22)
	var img := Image.create_empty(w, 14, false, Image.FORMAT_RGBA8)
	for i in 5:
		var r := 3.5 + _noise(seed_n + i * 5) * 4.0
		var cx := 7.0 + (w - 14.0) * i / 4.0
		for y in 12:
			for x in w:
				if Vector2(x - cx, (y - 11) * 1.1).length() <= r + 2.0:
					img.set_pixel(x, y, Color(colours[1 if y > 8 else 0]))
	return img


# The height of a range of hills at a column, in art pixels: three slow waves
static func _hill(x: int, from: int, high: float, wide: float) -> float:
	return high * (0.55 + 0.25 * sin(x / wide + from) + 0.14 * sin(x / (wide * 0.43) + from * 2.3) + 0.06 * sin(x / (wide * 0.17) + from * 0.7))


static func land_image(id: String, art: Vector2i, ground: int) -> Image:
	var l: Dictionary = LOOKS[id]
	var img := Image.create_empty(art.x, art.y, false, Image.FORMAT_RGBA8)
	var sky: Array = l.sky.map(func(c): return Color(c))
	var horizon := ground - 26
	var span := float(horizon) / (sky.size() - 1)
	for y in horizon: # the sky: flat bands, the step between two of them dithered
		var at := y / span
		var band := int(at)
		for x in art.x:
			var up := (at - band) * 16.0 > BAYER[(y % 4) * 4 + x % 4] + 0.5
			img.set_pixel(x, y, sky[mini(band + (1 if up else 0), sky.size() - 1)])
	img.fill_rect(Rect2i(0, horizon, art.x, ground - horizon), sky[-1]) # the haze between low hills
	match l.kind:
		"sea":
			_range(img, l.far, horizon, 20.0, 31.0, 3, 0, art.x)
			for y in range(horizon, ground):
				for x in art.x:
					img.set_pixel(x, y, Color(l.water[1 if (y - horizon) % 5 == 0 and (x + y * 7) % 11 < 6 else 0]))
			_range(img, l.mid, ground, 34.0, 47.0, 8, int(art.x * 0.62), art.x) # a headland at the right
			_range(img, l.mid, ground, 22.0, 39.0, 2, 0, int(art.x * 0.2))
		"volcano":
			_range(img, l.far, ground, 44.0, 37.0, 1, 0, art.x)
			_volcano(img, l, int(art.x * 0.78), ground)
			_range(img, l.mid, ground, 22.0, 29.0, 6, 0, art.x)
		_:
			_range(img, l.far, ground, 58.0, 41.0, 2, 0, art.x)
			_trees(img, l.far, ground - 18, 15, 5)
			_range(img, l.mid, ground, 26.0, 33.0, 5, 0, art.x)
			_trees(img, l.mid, ground - 4, 24, 9)
	_ground_image(img, l, ground)
	return img


static func _range(img: Image, colours: Array, foot: int, high: float, wide: float, from: int, x0: int, x1: int) -> void:
	for x in range(x0, x1):
		var h := _hill(x, from, high, wide)
		if x0 > 0:
			h *= clampf((x - x0) / 26.0, 0.0, 1.0) # a headland rises from the water
		elif x1 < img.get_width():
			h *= clampf((x1 - x) / 26.0, 0.0, 1.0)
		var top := foot - int(h)
		for y in range(maxi(top, 0), foot):
			var lit := y - top < 2 or (y - top < 7 and (x + y) % 4 == 0)
			img.set_pixel(x, y, Color(colours[1 if lit else 0]))


static func _volcano(img: Image, l: Dictionary, cx: int, foot: int) -> void:
	var high := mini(92, foot - 12)
	for i in high:
		var y := foot - high + i
		var half := 9 + int(pow(float(i) / high, 1.35) * 78.0)
		for x in range(maxi(cx - half, 0), mini(cx + half, img.get_width())):
			var c: String = l.far[1] if x < cx - half * 0.45 or (x < cx and (x + y) % 3 == 0) else l.far[0]
			if i < 3:
				c = l.water[2]
			elif absi(x - cx - int(sin(i * 0.21) * 4.0)) <= 1 + i / 30 and i < high * 0.62: # the lava's way down
				c = l.water[0 if (i + x) % 3 else 1]
			img.set_pixel(x, y, Color(c))


# A row of fir trees standing on `foot`, each of three steps
static func _trees(img: Image, colours: Array, foot: int, high: int, from: int) -> void:
	var x := -4
	var n := from
	while x < img.get_width() + 8:
		var h := high - int(_noise(n) * high * 0.4)
		for i in h:
			var step := i % maxi(3, h / 3)
			var half := 1 + int(i * 0.28) + int(step * 0.45)
			for k in range(-half, half + 1):
				var at := Vector2i(x + k, foot - h + i)
				if at.x >= 0 and at.x < img.get_width() and at.y >= 0 and at.y < img.get_height():
					img.set_pixelv(at, Color(colours[1 if k < -half * 0.3 else 0]))
		for i in range(foot, mini(foot + 24, img.get_height())): # down to the ground, whatever is there
			if x >= 0 and x < img.get_width():
				img.set_pixel(x, i, Color(colours[0]))
		x += 7 + int(_noise(n + 90) * 6)
		n += 1


static func _ground_image(img: Image, l: Dictionary, ground: int) -> void:
	var high := img.get_height() - ground
	for y in range(ground, img.get_height()):
		var k := y - ground
		for x in img.get_width():
			var c: String = l.grass[1]
			if k == 0:
				c = l.grass[2]
			elif (x * 5 + y * 3) % 23 == 0 or (x * 7 + y * 11) % 31 == 0:
				c = l.grass[2]
			elif k > high - 9 or (x * 3 + y * 13) % 29 == 0:
				c = l.grass[0]
			var edge := 2.0 * sin(x / 9.0) # the path the two walk on
			if k > 14 + edge and k < 28 + edge:
				c = l.path[1] if k < 16 + edge or (x * 3 + y * 7) % 19 == 0 else l.path[0]
			img.set_pixel(x, y, Color(c))
