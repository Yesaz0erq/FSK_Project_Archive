extends Control
## Brass tide tube. Water creeps in from the left as the next tide gathers and
## its surface rolls in stepped 8 fps frames; during a wave it surges and
## the eleven board rows light up as notches along the rim.

const U := 2.0
var ratio := 0.0
var surge := false
var rows_done := 0
var water := Color("4fc8dc")
var _shown := 0.0
var _clock := 0.0
var _frame := -1

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if custom_minimum_size == Vector2.ZERO:
		custom_minimum_size = Vector2(176, 20)

func _process(delta: float) -> void:
	var previous := _shown
	_shown = lerpf(_shown, ratio, 1.0 - exp(-delta * 6.0))
	if absf(_shown - ratio) < 0.002: _shown = ratio
	_clock += delta
	var frame := int(_clock * 8.0)
	if frame != _frame or absf(previous - _shown) > 0.0005:
		_frame = frame
		queue_redraw()

func _px(x: int, y: int, w: int, h: int, c: Color) -> void:
	draw_rect(Rect2(Vector2(x, y) * U, Vector2(w, h) * U), c)

func _draw() -> void:
	var cols := int(size.x / U)
	var rows := int(size.y / U)
	if cols < 12 or rows < 6: return
	# Case: ink outline, brass band lit from above, ink reveal, glass.
	_px(0, 0, cols, rows, UITheme.INK)
	_px(1, 1, cols - 2, rows - 2, UITheme.BRASS_DARK)
	_px(1, 1, cols - 2, 1, UITheme.BRASS_LIGHT)
	_px(2, 2, cols - 4, rows - 4, UITheme.INK)
	var ix := 3
	var iy := 3
	var iw := cols - 6
	var ih := rows - 6
	_px(ix, iy, iw, ih, Color("0a1118"))
	var tint := water.lightened(0.18) if surge else water
	var filled := int(roundf(iw * clampf(_shown, 0.0, 1.0)))
	for c in filled:
		# A rolling surface two art pixels deep; the leading column foams.
		var wave := sin(float(c) * 0.62 - float(_frame) * 0.8) + 0.5 * sin(float(c) * 1.7 + float(_frame) * 0.45)
		var top := clampi(int(roundf(1.0 - wave * 0.7)), 0, 2)
		if surge: top = maxi(0, top - 1)
		var depth := ih - top
		_px(ix + c, iy + top, 1, depth, tint.darkened(0.35))
		_px(ix + c, iy + top, 1, 1, tint.lightened(0.35) if (c + _frame) % 7 != 0 else Color.WHITE)
		if depth > 2: _px(ix + c, iy + top + 1, 1, 1, tint)
	if filled > 0 and filled < iw:
		_px(ix + filled - 1, iy, 1, ih, Color(1, 1, 1, 0.55 + 0.25 * sin(_frame)))
	# Eleven rows of the board as notches; finished rows glow during a wave.
	for i in range(1, 11):
		var x := ix + int(roundf(iw * i / 11.0))
		var lit := surge and i <= rows_done
		_px(x, 1, 1, 2, UITheme.accent.lightened(0.3) if lit else UITheme.INK)
	if surge:
		for s in 3:
			var sx := ix + posmod(_frame * 3 + s * 17, maxi(1, filled))
			_px(sx, iy, 1, 1, Color.WHITE)
