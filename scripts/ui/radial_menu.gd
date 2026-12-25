extends Control
## Variable-sector screen-space radial menu; captures right-release before HUD controls consume it.
signal chosen(action: String)
signal dismissed
signal pause_time_requested

var time_control_at: Callable
const INNER: float = 38.0
const OUTER: float = 140.0
const ICON_BOX: float = 34.0

var active: bool = false
var center := Vector2.ZERO
var selected: int = -1
var options: Array = []
var _hover_label: Label
var _pressed_at := Vector2.ZERO
var _moved: bool = false
var _time_button_down := false
var _open_motion: Tween
var _dismiss_motion: Tween
var _aperture := 1.0
var _weights := PackedFloat32Array()

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_label = UITheme.label("", 14, UITheme.CREAM)
	_hover_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hover_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hover_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_label.add_theme_stylebox_override("normal", UITheme.frame(Color("0b0f15f6"), 13))
	_hover_label.hide()
	add_child(_hover_label)
	get_window().focus_exited.connect(cancel)
	hide()
	set_process(false)

func open_at(point: Vector2, entries: Array) -> void:
	if entries.is_empty(): return
	options = entries
	var bounds: Vector2 = get_viewport_rect().size
	center = point.clamp(Vector2.ONE * 150.0, bounds - Vector2.ONE * 150.0)
	_pressed_at = point
	_moved = false
	_time_button_down = false
	selected = -1
	active = true
	if _dismiss_motion: _dismiss_motion.kill()
	_weights.resize(options.size())
	_weights.fill(0.0)
	_aperture = 0.76
	if _open_motion: _open_motion.kill()
	_open_motion = create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	_open_motion.tween_method(_set_aperture, _aperture, 1.0, 0.16)
	show()
	UITheme.reveal(self, 0.12)
	_update_hover_label()
	queue_redraw()

func cancel() -> void:
	if not active: return
	_close()
	dismissed.emit()

func _close() -> void:
	active = false
	if _open_motion: _open_motion.kill()
	set_process(false)
	if has_meta(&"reveal"):
		var entering: Tween = get_meta(&"reveal")
		if entering: entering.kill()
	_dismiss_motion = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_dismiss_motion.tween_property(self, "modulate:a", 0.0, 0.11)
	_dismiss_motion.tween_callback(hide)
	selected = -1
	_update_hover_label()

func sector_angle(index: int) -> float:
	var count := maxi(1, options.size())
	return -PI * 0.5 + float(index) * (TAU / float(count))

func sector_direction(index: int) -> Vector2:
	return Vector2.from_angle(sector_angle(index))

func direction_at(point: Vector2) -> int:
	for i in options.size():
		if Geometry2D.is_point_in_polygon(point, sector_polygon(i)): return i
	return -1

func _input(event: InputEvent) -> void:
	if not active: return
	var over_time_control := event is InputEventMouse and time_control_at.is_valid() and bool(time_control_at.call(event.position))
	if event is InputEventMouseMotion:
		_update_selection(event.position)
		if _time_button_down or over_time_control: return
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_time_button_down = over_time_control
			if _time_button_down: return
		elif _time_button_down:
			_time_button_down = false
			return
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and not event.pressed:
		_update_selection(event.position)
		if selected >= 0 and selected < options.size() and bool(options[selected].enabled):
			var action := str(options[selected].action)
			_close()
			chosen.emit(action)
		else:
			cancel()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE: cancel()
		elif event.keycode == KEY_SPACE: pause_time_requested.emit()
	get_viewport().set_input_as_handled()

func _update_selection(point: Vector2) -> void:
	_moved = _moved or point.distance_to(_pressed_at) > 8.0
	var next := direction_at(point) if _moved else -1
	if selected == next: return
	selected = next
	set_process(true)
	_update_hover_label()
	queue_redraw()

func _update_hover_label() -> void:
	if _hover_label == null: return
	if not active or selected < 0 or selected >= options.size():
		_hover_label.hide()
		return
	var entry: Dictionary = options[selected]
	var enabled: bool = bool(entry.enabled)
	var text := str(entry.label)
	var hint := str(entry.get("hint", ""))
	if not enabled and hint != "":
		text += "\n" + hint
	_hover_label.text = text
	_hover_label.add_theme_color_override("font_color", _tint(entry).lightened(0.3) if enabled else UITheme.MUTED)
	_hover_label.reset_size()
	var label_size := _hover_label.get_combined_minimum_size()
	var bounds := get_viewport_rect().size
	var pos := Vector2(center.x - label_size.x * 0.5, center.y + OUTER + 12.0)
	if pos.y + label_size.y > bounds.y - 8.0:
		pos.y = center.y - OUTER - label_size.y - 12.0
	pos.x = clampf(pos.x, 8.0, maxf(8.0, bounds.x - label_size.x - 8.0))
	_hover_label.position = pos.round()
	_hover_label.show()

func _set_aperture(value: float) -> void:
	_aperture = value
	_update_hover_label()
	queue_redraw()

func _process(delta: float) -> void:
	var moving := false
	for i in range(options.size()):
		if i >= _weights.size(): break
		var target := 1.0 if selected == i else 0.0
		_weights[i] = move_toward(_weights[i], target, delta * 7.5)
		if not is_equal_approx(_weights[i], target): moving = true
	queue_redraw()
	set_process(moving)

func sector_polygon(index: int) -> PackedVector2Array:
	var count := maxi(1, options.size())
	var step_angle := TAU / float(count)
	var angle := -PI * 0.5 + float(index) * step_angle
	var half_span := step_angle * (0.48 if count > 1 else 0.5)
	var first := angle - half_span
	var last := angle + half_span
	var weight := _weights[index] if index < _weights.size() else 0.0
	var radius := OUTER * _aperture + weight * 5.0
	var steps := 10 if count <= 2 else 7
	var points := PackedVector2Array()
	for s in range(steps):
		points.append(center + Vector2.from_angle(lerpf(first, last, float(s) / float(steps - 1))) * radius)
	for s in range(steps - 1, -1, -1):
		points.append(center + Vector2.from_angle(lerpf(first, last, float(s) / float(steps - 1))) * INNER)
	return points

## Each sector is a pane of glass in the colour of what it spends or makes.
func _tint(entry: Dictionary) -> Color:
	var action := str(entry.get("action", ""))
	match action:
		"plant_life": return Data.item_color("life")
		"plant_ember": return Data.item_color("ember")
		"inject_eternity": return Data.item_color("eternity")
		"inject_silence": return Data.item_color("silence")
		"place_frame": return Data.item_color("machine_frame")
		"dismantle", "dismantle_frame", "uproot": return UITheme.BAD
		"clear": return Color("b7c47a")
		"toggle": return UITheme.JADE
	return UITheme.BRASS

func _draw() -> void:
	if not active or options.is_empty(): return
	var count := options.size()
	var step_angle := TAU / float(count)
	var arc_half := minf(0.16, step_angle * 0.28)
	draw_circle(center, OUTER * _aperture + 16.0, Color(0.02, 0.03, 0.05, 0.42))
	for i in range(count):
		var angle := -PI * 0.5 + float(i) * step_angle
		var enabled: bool = bool(options[i].enabled)
		var weight := _weights[i] if i < _weights.size() else 0.0
		var radius := OUTER * _aperture + weight * 5.0
		var tint := _tint(options[i]) if enabled else UITheme.MUTED
		var points := sector_polygon(i)
		var ink := Color("0d121cf4") if enabled else Color("10141bec")
		var glass := Color(tint.darkened(0.58), 0.96)
		draw_colored_polygon(points, ink.lerp(glass, 0.18 + 0.82 * weight if enabled else 0.0))
		# Lead came along the sector edge, brass where it faces the cursor.
		points.append(points[0])
		draw_polyline(points, UITheme.INK, 3.0)
		var rim := UITheme.BRASS_DARK.lerp(tint.lightened(0.2) if enabled else UITheme.MUTED, 0.25 + 0.75 * weight)
		draw_polyline(points, rim, 1.0)
		draw_arc(center, radius - 6, angle - arc_half - weight * 0.12, angle + arc_half + weight * 0.12, 8, Color(tint, 0.35 + 0.65 * weight), 3.0)
		var cursor := center + Vector2.from_angle(angle) * (INNER + 11)
		draw_rect(Rect2(cursor.round() - Vector2(3, 3), Vector2(6, 6)), UITheme.INK)
		draw_rect(Rect2(cursor.round() - Vector2(2, 2), Vector2(4, 4)), rim)
		var icon: Variant = options[i].get("icon")
		if not icon is Texture2D: continue
		var dist := 89.0 * _aperture + weight * 2.5
		var icon_center := center + Vector2.from_angle(angle) * dist
		var tex_size := (icon as Texture2D).get_size()
		var scale := minf(ICON_BOX / maxf(1.0, tex_size.x), ICON_BOX / maxf(1.0, tex_size.y)) * (1.0 + 0.12 * weight)
		var draw_size := tex_size * scale
		if enabled and weight > 0.05:
			draw_circle(icon_center, ICON_BOX * 0.62, Color(tint, 0.16 * weight))
		draw_texture_rect(icon, Rect2(icon_center - draw_size * 0.5, draw_size), false, Color.WHITE if enabled else Color("97a7b78c"))
	# Brass bezel with a tick at every sector and a jewelled hub.
	var outer := OUTER * _aperture + 9.0
	draw_arc(center, outer, 0.0, TAU, 64, UITheme.INK, 5.0)
	draw_arc(center, outer, 0.0, TAU, 64, UITheme.BRASS_MID, 2.0)
	for i in range(count * 3):
		var a := -PI * 0.5 + float(i) * step_angle / 3.0
		var major := i % 3 == 0
		var tick := center + Vector2.from_angle(a) * outer
		var s := 4.0 if major else 2.0
		draw_rect(Rect2(tick.round() - Vector2(s, s) * 0.5, Vector2(s, s)), UITheme.BRASS_LIGHT if major else UITheme.BRASS_DARK)
	draw_circle(center, INNER - 2, UITheme.INK)
	draw_circle(center, INNER - 5, Color("0b1018"))
	draw_arc(center, INNER - 4, 0.0, TAU, 24, UITheme.BRASS_MID, 2.0)
	var hub := UITheme.accent
	if selected >= 0 and selected < count and bool(options[selected].enabled): hub = _tint(options[selected])
	var r := 9.0
	draw_colored_polygon(PackedVector2Array([center + Vector2(0, -r - 2), center + Vector2(r + 2, 0), center + Vector2(0, r + 2), center + Vector2(-r - 2, 0)]), UITheme.INK)
	draw_colored_polygon(PackedVector2Array([center + Vector2(0, -r), center + Vector2(r, 0), center + Vector2(0, r), center + Vector2(-r, 0)]), hub.darkened(0.25))
	draw_colored_polygon(PackedVector2Array([center + Vector2(0, -r), center + Vector2(r, 0), center, center + Vector2(-r, 0)]), hub)
	draw_rect(Rect2(center + Vector2(-2, -6), Vector2(3, 3)), hub.lightened(0.6))
