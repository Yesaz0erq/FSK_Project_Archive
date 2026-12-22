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
	_hover_label.add_theme_stylebox_override("normal", UITheme.box(Color("0b0f17f4"), UITheme.BORDER, 4, 1, 6))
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
	_hover_label.add_theme_color_override("font_color", UITheme.BRASS if enabled else UITheme.MUTED)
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

func _draw() -> void:
	if not active or options.is_empty(): return
	var count := options.size()
	var step_angle := TAU / float(count)
	var arc_half := minf(0.16, step_angle * 0.28)
	for i in range(count):
		var angle := -PI * 0.5 + float(i) * step_angle
		var enabled: bool = bool(options[i].enabled)
		var weight := _weights[i] if i < _weights.size() else 0.0
		var radius := OUTER * _aperture + weight * 5.0
		var points := sector_polygon(i)
		var ink := Color("0d121cf6") if enabled else Color("11151eed")
		var lit := Color("203c3c") if enabled else Color("232731")
		draw_colored_polygon(points, ink.lerp(lit, weight))
		points.append(points[0])
		var rim := UITheme.BORDER.lerp(UITheme.BRASS if enabled else UITheme.MUTED, weight)
		draw_polyline(points, rim, 1.0, true)
		draw_arc(center, radius - 5, angle - arc_half - weight * 0.10, angle + arc_half + weight * 0.10, 6, rim, 3.0)
		var cursor := center + Vector2.from_angle(angle) * (INNER + 11)
		draw_rect(Rect2(cursor.round() - Vector2(2, 2), Vector2(4, 4)), rim)
		var icon: Variant = options[i].get("icon")
		if not icon is Texture2D: continue
		var dist := 89.0 * _aperture + weight * 2.5
		var icon_center := center + Vector2.from_angle(angle) * dist
		var tex_size := (icon as Texture2D).get_size()
		var scale := minf(ICON_BOX / maxf(1.0, tex_size.x), ICON_BOX / maxf(1.0, tex_size.y))
		var draw_size := tex_size * scale
		draw_texture_rect(icon, Rect2(icon_center - draw_size * 0.5, draw_size), false, Color.WHITE if enabled else Color("97a7b7a6"))
	draw_circle(center, INNER - 3, Color("090c14f2"))
	draw_arc(center, INNER - 4, 0.0, TAU, 12, UITheme.BORDER, 1.5)
