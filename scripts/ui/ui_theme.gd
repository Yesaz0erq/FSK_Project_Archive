class_name UITheme
extends RefCounted
## The archivist's specimen cabinet: ink-lacquered panels bound in brass, with a
## stained-glass jewel in each bracket that takes the colour of the current
## district (the same glass as the lancet windows in the world). Every frame,
## button and gauge is pixel art drawn at the world's 2x texel size.

const BG := Color("0e1319f5")
const BG_SOFT := Color("1a222c")
const BORDER := Color("6a5238")
const BRASS := Color("f0cd8a")
const CREAM := Color("eee7d8")
const MUTED := Color("a9b4c2")
const JADE := Color("7be2cc")
const GOOD := Color("a8e08e")
const BAD := Color("f58d7c")
const INK := Color("07090d")
const BRASS_LIGHT := Color("e6c07c")
const BRASS_MID := Color("a27b46")
const BRASS_DARK := Color("5b4229")
## Screen pixels per art pixel; matches the default 2x world pixel scale.
const PIXEL := 2

static var serif: SystemFont
static var sans: SystemFont
static var accent: Color = JADE
static var _theme: Theme
static var _icons: Dictionary = {}
static var _frames: Dictionary = {}       # key -> {"style": StyleBoxTexture, "fill": Color}
static var _plates: Array[Dictionary] = [] # {"style", "kind", "state"}
static var _ornaments: Dictionary = {}

# Eleven-pixel silhouettes are enlarged on their native grid.
const GLYPHS := {
	"machine_frame": ["..+++++++..",".++.....++.",".+++++++++.",".+.+...+.+.",".+.+...+.+.",".+++++++++.",".++.....++.",".+++++++++.","..........."],
	"eternity": ["....+++....","...++..+...","..++..+.+..",".++..+...+.","++..+++..++",".+...+..++.","..+.+..++..","...+..++...","....+++...."],
	"silence": ["...++......","..++.......",".++.....+..",".++....+++.",".++.....+..",".+++.......","..+++....+.","...++++++..",".....++...."],
	"canister": ["...+++++...","....+.+....","...++.+....","..+....++..","..+++++++..","..++.++++..","..++.++++..","..+++++++..","...+++++..."],
	"forest": [".....+.....","....+++....","...+++++...","....+++....","..+++++++..","...+++++...",".+++++++++.","....++.....","....++....."],
	"desert": [".......++..",".......++..","...........","....+......","...+++.....","..+++++.++.","++++++..+++","+++....++++","+++++++++++"],
	"volcano": [".....+.....","....+.+....",".....+.....","....+++....","...++.++...","...+.+++...","..+++++++..",".+++++++++.","+++++++++++"],
	"snow": [".....+.....","....+++....","...+++++...","..++.++++..","..+...++++.",".+.....++.+","++++...++++","+++++.+++++","+++++++++++"],
	"tide": ["...........","....++++...","...++..++..","..+++......","..++++..+..",".+++++++++.","...........",".++..++..++","...++..++.."],
	"glossary": ["...........","++++.+++++.","+...++...+.", "+...++...+.", "+...++...+.", "+...++...+.", "++++.+++++.", "....++.....","..........."],
	"settings": ["...+...+...","..++...++..","...+++++...",".+++...+++.","+++.....+++",".+++...+++.","...+++++...","..++...++..","...+...+..."],
	"save": [".++++++++..",".++...+.++.",".++...+.++.",".+++++++++.",".++.....++.",".++.+++.++.",".++.+++.++.",".++.....++.","..+++++++.."],
	"load": ["....++.....","....++.....","..+.++.+...","...++++....","....++.....","...........",".+......+..",".+......+..",".++++++++.."],
	"menu": ["...........",".+++++++++.","...........","...........",".+++++++++.","...........","...........",".+++++++++.","..........."],
	"continue": ["...+.......","...++......","...+++.....","...++++....","...+++++...","...++++....","...+++.....","...++......","...+......."],
	"fast": ["...........",".+....+....",".++...++...",".+++..+++..",".++++.++++.",".+++..+++..",".++...++...",".+....+....","..........."],
	"pause": ["...........","..+++.+++..","..+++.+++..","..+++.+++..","..+++.+++..","..+++.+++..","..+++.+++..","..+++.+++..","..........."],
	"dismantle": ["...........",".++.....++.","..++...++..","...++.++...","....+++....","...++.++...","..++...++..",".++.....++.","..........."],
	"new": [".....+.....","....+++....","...+++++...","....+++....",".....+.....","...........","...+++++...",".++.....++.","...+++++..."],
	"larder": ["...........",".+++++++++.",".+.......+.",".+.++.++.+.",".+++++++++.",".+.......+.",".+.+++++.+.",".+++++++++.","..........."],
	"lens": ["...........","...++++....","..+....+...",".+......+..",".+......+..",".+......+..","..+....+...","...++++++..","........++."],
}

static func icon(id: String, tint: Color = JADE) -> Texture2D:
	var key := id + tint.to_html()
	if _icons.has(key): return _icons[key]
	var pattern: Array = GLYPHS[id]
	var surface := Image.create_empty(22, 18, false, Image.FORMAT_RGBA8)
	for y in pattern.size():
		for x in pattern[y].length():
			if pattern[y][x] == "+":
				# Treat the top of each raised glyph as a lit bevel.
				var top: bool = y == 0 or x >= pattern[y - 1].length() or pattern[y - 1][x] == "."
				var paint := tint.lightened(0.28) if top else tint
				if y > 5: paint = paint.darkened(0.16)
				surface.fill_rect(Rect2i(x * 2, y * 2, 2, 2), paint)
	_icons[key] = ImageTexture.create_from_image(surface)
	return _icons[key]

static func fonts() -> void:
	if serif != null: return
	serif = SystemFont.new()
	serif.font_names = PackedStringArray(["Source Han Serif SC", "SimSun", "Songti SC", "Noto Serif CJK SC", "Georgia", "serif"])
	serif.font_weight = 650
	serif.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	sans = SystemFont.new()
	sans.font_names = PackedStringArray(["Microsoft YaHei", "Noto Sans CJK SC", "Segoe UI", "DejaVu Sans", "sans-serif"])

# ================================================================ pixel art
static func _upscale(img: Image) -> ImageTexture:
	img.resize(img.get_width() * PIXEL, img.get_height() * PIXEL, Image.INTERPOLATE_NEAREST)
	return ImageTexture.create_from_image(img)

## Brass-bound lacquer panel: ink outline, bevelled brass band, ink reveal,
## then the lacquer. Each corner carries an L bracket and a glass jewel.
static func _frame_image(fill: Color, jewel: Color) -> Image:
	var n := 20
	var img := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var dx := mini(x, n - 1 - x)
			var dy := mini(y, n - 1 - y)
			var e := mini(dx, dy)
			if dx + dy < 2: continue
			var top := y < n / 2
			var left := x < n / 2
			var c := fill
			if e == 0 or dx + dy == 2:
				c = INK
			elif e == 1:
				if dy == 1: c = BRASS_LIGHT if top else BRASS_DARK
				else: c = BRASS_MID if left else BRASS_DARK.lerp(BRASS_MID, 0.45)
			elif e == 2:
				c = INK
			elif e == 3:
				c = Color(fill.lightened(0.10), fill.a) if top else Color(fill.darkened(0.16), fill.a)
			if e >= 3 and dx < 7 and dy < 7:
				if (dx == 3 and dy <= 6) or (dy == 3 and dx <= 6):
					c = BRASS_LIGHT if top else BRASS_MID
				elif (dx == 4 and dy >= 4 and dy <= 5) or (dy == 4 and dx >= 4 and dx <= 5):
					c = BRASS_DARK
			var gem := absi(dx - 6) + absi(dy - 6)
			if e >= 3:
				if gem == 0: c = jewel.lightened(0.55)
				elif gem == 1: c = jewel if (dx < 6 or dy < 6) else jewel.darkened(0.35)
				elif gem == 2 and dx <= 7 and dy <= 7: c = BRASS_DARK
			img.set_pixel(x, y, c)
	return img

## A raised enamel plate in a brass rim. The pressed plate is lit from inside
## with the district glass colour; the hovered plate glows at its edge.
static func _plate_image(kind: String, state: String) -> Image:
	var n := 12
	var plate := Color("1b232d") if kind != "primary" else Color("1f4744")
	var rim_lit := BRASS_MID
	var rim_shade := BRASS_DARK
	var glow := Color.TRANSPARENT
	match state:
		"hover":
			plate = plate.lightened(0.07).lerp(accent, 0.10)
			rim_lit = BRASS_LIGHT
			rim_shade = BRASS_MID
			glow = accent.darkened(0.30)
		"pressed", "hover_pressed":
			plate = accent.darkened(0.64)
			rim_lit = accent.darkened(0.12)
			rim_shade = accent.darkened(0.45)
		"disabled":
			plate = Color("12161c")
			rim_lit = Color("3a3b40")
			rim_shade = Color("26282d")
	var pressed := state in ["pressed", "hover_pressed"]
	var img := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var dx := mini(x, n - 1 - x)
			var dy := mini(y, n - 1 - y)
			var e := mini(dx, dy)
			if dx + dy < 1: continue
			var top := y < n / 2
			var c := plate
			if e == 0:
				c = INK
			elif e == 1:
				c = rim_lit if (top or (dx == 1 and x < n / 2)) else rim_shade
				if dy == 1 and not top: c = rim_shade.darkened(0.2)
			elif e == 2:
				if glow.a > 0.0: c = glow
				elif pressed: c = plate.darkened(0.35) if top else plate.lightened(0.10)
				else: c = plate.lightened(0.10) if top else plate.darkened(0.20)
			img.set_pixel(x, y, c)
	return img

static func frame(fill: Color = BG, margin: int = 14) -> StyleBoxTexture:
	var key := "%s/%d" % [fill.to_html(), margin]
	if _frames.has(key): return _frames[key].style
	var style := StyleBoxTexture.new()
	style.texture = _upscale(_frame_image(fill, accent))
	for side in [SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM, SIDE_LEFT]:
		style.set_texture_margin(side, 8.0 * PIXEL)
		style.set_content_margin(side, margin)
	_frames[key] = {"style": style, "fill": fill}
	return style

static func plate(kind: String = "normal", state: String = "normal", margin_x: int = 10, margin_y: int = 6) -> StyleBoxTexture:
	for entry: Dictionary in _plates:
		var existing: StyleBoxTexture = entry.style
		if entry.kind == kind and entry.state == state and existing.content_margin_left == margin_x and existing.content_margin_top == margin_y:
			return existing
	var style := StyleBoxTexture.new()
	style.texture = _upscale(_plate_image(kind, state))
	for side in [SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM, SIDE_LEFT]:
		style.set_texture_margin(side, 4.0 * PIXEL)
	style.content_margin_left = margin_x
	style.content_margin_right = margin_x
	style.content_margin_top = margin_y
	style.content_margin_bottom = margin_y
	_plates.append({"style": style, "kind": kind, "state": state})
	return style

## Apply one plate family to every state of a button.
static func style_button(b: Button, kind: String = "normal", margin_x: int = 10, margin_y: int = 6) -> void:
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		b.add_theme_stylebox_override(state, plate(kind, state, margin_x, margin_y))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

## Retint every jewel and lit plate to the glass of the current district.
static func set_accent(color: Color) -> void:
	if color.is_equal_approx(accent): return
	accent = color
	for key: String in _frames:
		var entry: Dictionary = _frames[key]
		(entry.style as StyleBoxTexture).texture = _upscale(_frame_image(entry.fill, accent))
	for entry: Dictionary in _plates:
		(entry.style as StyleBoxTexture).texture = _upscale(_plate_image(entry.kind, entry.state))

static func box(bg: Color, border: Color = BORDER, radius: int = 6, bw: int = 1, margin: int = 12) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(mini(radius, 2))
	s.corner_detail = 1
	s.anti_aliasing = false
	s.set_content_margin_all(margin)
	s.shadow_color = Color("02050a99")
	s.shadow_size = 0
	s.shadow_offset = Vector2(0, 2)
	return s

static func _inset(focus: bool) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color("080b10")
	s.border_color = BRASS_LIGHT if focus else BRASS_DARK
	s.set_border_width_all(2)
	s.border_width_top = 4
	s.anti_aliasing = false
	s.set_content_margin_all(7)
	return s

# ================================================================ ornaments
static func _ornament(id: String, tint: Color) -> Texture2D:
	var key := id + tint.to_html()
	if _ornaments.has(key): return _ornaments[key]
	var img: Image
	match id:
		"diamond":
			img = Image.create_empty(7, 7, false, Image.FORMAT_RGBA8)
			for y in 7:
				for x in 7:
					var d := absi(x - 3) + absi(y - 3)
					if d == 3: img.set_pixel(x, y, INK)
					elif d == 2: img.set_pixel(x, y, BRASS_LIGHT if y < 3 else BRASS_DARK)
					elif d == 1: img.set_pixel(x, y, tint if y <= 3 else tint.darkened(0.3))
					elif d == 0: img.set_pixel(x, y, tint.lightened(0.6))
		"rule":
			img = Image.create_empty(48, 3, false, Image.FORMAT_RGBA8)
			for x in 48:
				var fade := 1.0 - float(x) / 47.0
				img.set_pixel(x, 0, Color(INK, 0.6 * fade))
				img.set_pixel(x, 1, Color(tint, fade))
				img.set_pixel(x, 2, Color(BRASS_DARK, fade))
		"key":
			img = Image.create_empty(8, 9, false, Image.FORMAT_RGBA8)
			for y in 9:
				for x in 8:
					var edge := x == 0 or x == 7 or y == 0 or y == 8
					if (x == 0 or x == 7) and (y == 0 or y == 8): continue
					var c := Color("232b35")
					if edge: c = INK
					elif y >= 6: c = Color("10151b")
					elif y == 1: c = Color("3b4654")
					img.set_pixel(x, y, c)
	_ornaments[key] = _upscale(img)
	return _ornaments[key]

## A faceted glass jewel set in brass.
static func jewel(tint: Color = Color.TRANSPARENT) -> TextureRect:
	var gem := TextureRect.new()
	gem.texture = _ornament("diamond", accent if tint.a == 0.0 else tint)
	gem.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	gem.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return gem

## A brass rule fading away from its anchored end.
static func rule(tint: Color = BRASS_MID, width: float = 24.0, mirrored: bool = false) -> TextureRect:
	var line := TextureRect.new()
	line.texture = _ornament("rule", tint)
	line.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	line.stretch_mode = TextureRect.STRETCH_SCALE
	line.custom_minimum_size = Vector2(width, 6)
	line.flip_h = mirrored
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line

## A gold-leaf specimen label: jewel, serif caption, fading brass rule.
static func header(text: String, size: int = 16, color: Color = BRASS, gem: Color = Color.TRANSPARENT) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(jewel(gem))
	var caption := label(text, size, color, true)
	caption.name = "Text"
	row.add_child(caption)
	var line := rule()
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(line)
	return row

## A small enamel tag for states such as "Stabilized" or "Growing".
static func chip(text: String, color: Color, size: int = 13) -> PanelContainer:
	var p := PanelContainer.new()
	var s := StyleBoxFlat.new()
	s.bg_color = Color(color.darkened(0.74), 0.92)
	s.border_color = color.darkened(0.25)
	s.set_border_width_all(2)
	s.border_width_left = 4
	s.anti_aliasing = false
	s.content_margin_left = 8
	s.content_margin_right = 7
	s.content_margin_top = 1
	s.content_margin_bottom = 2
	p.add_theme_stylebox_override("panel", s)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	p.add_child(label(text, size, color.lightened(0.18)))
	return p

## Pixel diamonds: filled for each point of value, hollow up to the maximum.
static func pips(value: int, maximum: int, color: Color) -> TextureRect:
	var count := maxi(maximum, 1)
	var img := Image.create_empty(count * 6 + 1, 7, false, Image.FORMAT_RGBA8)
	for i in count:
		for y in 7:
			for x in 7:
				var d := absi(x - 3) + absi(y - 3)
				var px := i * 6 + x
				if d == 3: img.set_pixel(px, y, INK)
				elif d <= 2:
					if i < value: img.set_pixel(px, y, color.lightened(0.45) if d == 0 else (color if y <= 3 else color.darkened(0.3)))
					elif d == 2: img.set_pixel(px, y, Color("3a3f48"))
					else: img.set_pixel(px, y, Color("12161c"))
	var t := TextureRect.new()
	t.texture = _upscale(img)
	t.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t

## A square ink-outlined colour swatch for legends and terrain.
static func swatch(color: Color, art_size: int = 6) -> Texture2D:
	var key := "swatch%s%d" % [color.to_html(), art_size]
	if _ornaments.has(key): return _ornaments[key]
	var img := Image.create_empty(art_size, art_size, false, Image.FORMAT_RGBA8)
	img.fill(INK)
	img.fill_rect(Rect2i(1, 1, art_size - 2, art_size - 2), color.darkened(0.15))
	img.fill_rect(Rect2i(1, 1, art_size - 2, 1), color.lightened(0.3))
	_ornaments[key] = _upscale(img)
	return _ornaments[key]

## An octagonal brass well with a coloured glass floor, for item icons.
static func well(color: Color) -> Texture2D:
	var key := "well" + color.to_html()
	if _ornaments.has(key): return _ornaments[key]
	var n := 13
	var img := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var dx := mini(x, n - 1 - x)
			var dy := mini(y, n - 1 - y)
			if dx + dy < 3: continue
			var e := mini(dx, dy)
			var ring := e == 0 or dx + dy == 3
			var c: Color
			if ring: c = INK
			elif e == 1 or dx + dy == 4: c = BRASS_LIGHT if y < n / 2 else BRASS_DARK
			else:
				var depth := float(y) / float(n - 1)
				c = Color("0b1016").lerp(color.darkened(0.45), smoothstep(0.35, 1.0, depth) * 0.85)
				if y == 2 and x > 3 and x < 7: c = color.lightened(0.2).darkened(0.35)
			img.set_pixel(x, y, c)
	_ornaments[key] = _upscale(img)
	return _ornaments[key]

## A key cap label for control hints.
static func keycap(text: String) -> Label:
	var l := label(text, 13, CREAM)
	var s := StyleBoxTexture.new()
	s.texture = _ornament("key", Color.WHITE)
	for side in [SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM, SIDE_LEFT]:
		s.set_texture_margin(side, 6.0)
	s.content_margin_left = 7
	s.content_margin_right = 7
	s.content_margin_top = 0
	s.content_margin_bottom = 5
	l.add_theme_stylebox_override("normal", s)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

# ================================================================ theme
static func build() -> Theme:
	if _theme != null: return _theme
	fonts()
	var t := Theme.new()
	t.default_font = sans
	t.default_font_size = 15
	var panel := frame()
	for type in ["PanelContainer", "Panel", "AcceptDialog", "PopupMenu", "PopupPanel"]:
		t.set_stylebox("panel", type, panel)
	t.set_color("font_color", "Label", CREAM)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		t.set_stylebox(state, "Button", plate("normal", state))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", CREAM)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color("fff6dc"))
	t.set_color("font_hover_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color("6f7a86"))
	t.set_color("icon_disabled_color", "Button", Color(1, 1, 1, 0.4))
	t.set_constant("h_separation", "Button", 6)
	t.set_stylebox("panel", "TabContainer", panel)
	t.set_stylebox("tab_selected", "TabContainer", plate("normal", "pressed", 12, 5))
	t.set_stylebox("tab_unselected", "TabContainer", plate("normal", "normal", 12, 5))
	t.set_stylebox("tab_hovered", "TabContainer", plate("normal", "hover", 12, 5))
	t.set_color("font_selected_color", "TabContainer", BRASS)
	t.set_color("font_unselected_color", "TabContainer", MUTED)
	t.set_color("font_hovered_color", "TabContainer", CREAM)
	t.set_stylebox("normal", "LineEdit", _inset(false))
	t.set_stylebox("focus", "LineEdit", _inset(true))
	t.set_color("font_color", "LineEdit", CREAM)
	t.set_color("caret_color", "LineEdit", BRASS)
	t.set_stylebox("panel", "TooltipPanel", frame(Color("0b0f15fc"), 10))
	t.set_color("font_color", "TooltipLabel", CREAM)
	t.set_font_size("font_size", "TooltipLabel", 14)
	for type: String in ["HSeparator", "VSeparator"]:
		var line := StyleBoxLine.new()
		line.color = Color("4a3a28")
		line.thickness = 2
		line.vertical = type == "VSeparator"
		t.set_stylebox("separator", type, line)
		t.set_constant("separation", type, 8)
	for type: String in ["VScrollBar", "HScrollBar"]:
		var track := StyleBoxFlat.new()
		track.bg_color = Color("080b10")
		track.border_color = Color("1d222a")
		track.set_border_width_all(1)
		track.set_content_margin_all(3)
		t.set_stylebox("scroll", type, track)
		for grab: Array in [["grabber", BRASS_MID], ["grabber_highlight", BRASS_LIGHT], ["grabber_pressed", accent]]:
			var g := StyleBoxFlat.new()
			g.bg_color = grab[1]
			g.border_color = INK
			g.set_border_width_all(1)
			t.set_stylebox(grab[0], type, g)
	var groove := StyleBoxFlat.new()
	groove.bg_color = Color("080b10")
	groove.border_color = BRASS_DARK
	groove.set_border_width_all(2)
	groove.set_content_margin_all(3)
	t.set_stylebox("slider", "HSlider", groove)
	var filled := StyleBoxFlat.new()
	filled.bg_color = accent.darkened(0.25)
	filled.set_content_margin_all(3)
	t.set_stylebox("grabber_area", "HSlider", filled)
	t.set_stylebox("grabber_area_highlight", "HSlider", filled)
	_theme = t
	return t

static func label(text: String, size: int = 15, color: Color = CREAM, use_serif: bool = false) -> Label:
	fonts()
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", maxi(size, 13))
	l.add_theme_color_override("font_color", color)
	if use_serif: l.add_theme_font_override("font", serif)
	return l

static func reveal(control: Control, duration: float = 0.25, delay: float = 0.0) -> void:
	var previous: Tween = control.get_meta(&"reveal", null) if control.has_meta(&"reveal") else null
	if previous: previous.kill()
	var tw := control.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	control.set_meta(&"reveal", tw)
	control.modulate.a = 0.0
	tw.tween_property(control, "modulate:a", 1.0, duration).set_delay(delay)

static func button_motion(button: Button) -> void:
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var adjust := func(target: Color, duration: float) -> void:
		var previous: Tween = button.get_meta(&"light", null) if button.has_meta(&"light") else null
		if previous: previous.kill()
		var tw := button.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		button.set_meta(&"light", tw)
		tw.tween_property(button, "self_modulate", target, duration)
	button.mouse_entered.connect(func() -> void: adjust.call(Color(1.10, 1.10, 1.06), 0.12))
	button.mouse_exited.connect(func() -> void: adjust.call(Color.WHITE, 0.18))
	button.button_down.connect(func() -> void: adjust.call(Color(0.86, 0.94, 0.94), 0.05))
	button.button_up.connect(func() -> void: adjust.call(Color.WHITE, 0.13))

## A pixel gauge: ink case, dark groove, lit fill with a highlight row and
## a notch every tenth. "Fill" keeps its name for callers that tween it.
static func bar(value: float, color: Color, width: float = 150.0, height: float = 10.0, marker: float = -1.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(width, height)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var case_rect := ColorRect.new()
	case_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	case_rect.color = INK
	case_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.add_child(case_rect)
	var groove := ColorRect.new()
	groove.mouse_filter = Control.MOUSE_FILTER_IGNORE
	groove.color = Color("141b24")
	groove.position = Vector2(1, 1)
	groove.size = Vector2(width - 2, height - 2)
	c.add_child(groove)
	var fill := ColorRect.new()
	fill.name = "Fill"
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.color = color.darkened(0.08)
	fill.position = Vector2(1, 1)
	fill.size = Vector2(maxf(0.0, (width - 2) * clampf(value, 0.0, 1.0)), height - 2)
	fill.clip_contents = true
	c.add_child(fill)
	var shine := ColorRect.new()
	shine.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shine.color = Color(color.lightened(0.5), 0.75)
	shine.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	shine.offset_bottom = 2
	fill.add_child(shine)
	for i in range(1, 10):
		var notch := ColorRect.new()
		notch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		notch.color = Color(INK, 0.55)
		notch.position = Vector2(roundf(1.0 + (width - 2.0) * i / 10.0), height - 4.0)
		notch.size = Vector2(2, 3)
		c.add_child(notch)
	if marker >= 0.0:
		var mk := ColorRect.new()
		mk.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mk.color = Color(1, 1, 1, 0.8)
		mk.position = Vector2((width - 2) * clampf(marker, 0.0, 1.0), -2)
		mk.size = Vector2(2, height + 4)
		c.add_child(mk)
	return c
