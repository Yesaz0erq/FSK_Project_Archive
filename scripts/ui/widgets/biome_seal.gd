extends Button
## District seal: a lancet of the district's stained glass beside its name.
## The glass of the current district is lit from behind; the others are dim
## until the cursor brushes them.

const U := 2.0
var biome_id := ""
var title := ""
var hotkey := ""
var count := 0:
	set(value):
		if count != value:
			count = value
			queue_redraw()
var glass := Color.WHITE
var _glow := 0.0
var _clock := 0.0
var _frame := 0

func setup(id: String, index: int) -> void:
	biome_id = id
	glass = Data.palette(id, "accent")
	title = Data.biome_name(id)
	hotkey = "F%d" % (index + 1)
	text = ""
	toggle_mode = true
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(118, 52)
	tooltip_text = "%s · %s" % [title, str(Data.biomes[id].get("subtitle", ""))]
	UITheme.style_button(self)

func _process(delta: float) -> void:
	var target := 1.0 if button_pressed else (0.5 if is_hovered() else 0.0)
	var before := _glow
	_glow = move_toward(_glow, target, delta * 4.0)
	_clock += delta
	var frame := int(_clock * 6.0)
	if not is_equal_approx(before, _glow) or (button_pressed and frame != _frame):
		_frame = frame
		queue_redraw()

func _px(origin: Vector2, x: int, y: int, w: int, h: int, c: Color) -> void:
	draw_rect(Rect2(origin + Vector2(x, y) * U, Vector2(w, h) * U), c)

func _draw() -> void:
	var w := 11
	var h := 20
	var origin := Vector2(10, floorf((size.y - h * U) * 0.5))
	var dim := glass.darkened(0.62).lerp(Color("1a2028"), 0.35)
	var lit := glass.lerp(Color.WHITE, 0.12)
	var pane := dim.lerp(lit, _glow * 0.9)
	for y in h:
		# Two arcs meet in a point over a straight-sided window.
		var half := 5
		if y < 6:
			var t := float(6 - y) / 6.0
			half = int(roundf(5.0 * sqrt(maxf(0.0, 1.0 - t * t)) - t * 1.2))
		var x0 := 5 - half
		var x1 := 5 + half
		for x in range(x0, x1 + 1):
			var c := pane
			if x == x0 or x == x1 or y == h - 1:
				c = UITheme.BRASS_LIGHT if x == x0 else UITheme.BRASS_MID
			elif x == 5 or y == 11 or (y > 11 and absi(x - 5) == y - 11):
				c = UITheme.INK
			else:
				var shade := float(y) / h * 0.25 + (0.12 if (x + y) % 5 == 0 else 0.0)
				c = pane.darkened(shade)
				if y < 4 and x == 4: c = pane.lightened(0.35 * _glow + 0.08)
			_px(origin, x, y, 1, 1, c)
	# Light spilling from the lit window onto the plate, flickering softly.
	if _glow > 0.05:
		var shimmer := 0.7 + 0.3 * sin(float(_frame) * 1.3)
		_px(origin, 1, h, 9, 1, Color(glass, 0.35 * _glow * shimmer))
	var font := get_theme_font("font")
	var x_text := origin.x + w * U + 10.0
	var name_color := _name_color(_glow)
	draw_string(font, Vector2(x_text, size.y * 0.5 - 3.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, name_color)
	var detail := ("%s · 机器 %d" if Settings.language == "zh_CN" else "%s · ×%d") % [hotkey, count]
	draw_string(font, Vector2(x_text, size.y * 0.5 + 15.0), detail, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UITheme.MUTED.lerp(glass, _glow * 0.6))

func _name_color(t: float) -> Color:
	return UITheme.MUTED.lerp(UITheme.CREAM, 0.5 + 0.5 * t).lerp(glass.lightened(0.45), t * 0.35)
