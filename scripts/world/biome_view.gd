extends Node3D
## An inhabited 3D landscape around the 11×11 playable plot grid.
## Simulation data lives in Land / Sim; this node only presents it and reports input.

signal hovered(cell: Vector2i)
signal clicked(cell: Vector2i, button: int)
signal context_requested(cell: Vector2i, point: Vector2)

const TILE: float = 1.6
const GRID: int = Land.GRID
const BoardOverlay := preload("res://scripts/world/board_overlay.gd")
const WAVE_SECONDS := 1.12
const PAN_LIMIT := Vector3(9.6, 0, 9.6)
const OBLIQUE := 33.0
const OVERHEAD := 78.0
const VOLUMES := {
	"propagator": preload("res://assets/models/flora/propagator.scn"),
	"collector": preload("res://assets/models/flora/collector.scn"),
	"extractor": preload("res://assets/models/flora/extractor.scn"),
}
const Workshop := preload("res://scripts/world/machine_sprites.gd")
const Flora := preload("res://scripts/world/flora_model.gd")
const MACHINE_BADGE_HEIGHT := 3.04
const WORK_CYCLES_PER_SECOND := 0.75
const ENTRY_DEPTH := 0.44
const PLAY_ZOOM := 24.5
const SHOWCASE_ZOOM := 28.0
const SceneryScript := preload("res://scripts/world/scenery.gd")
const FocusShader := preload("res://assets/shaders/parcel_focus.gdshader")
const TideCrestShader := preload("res://assets/shaders/tide_crest.gdshader")
const RootShadow := preload("res://assets/models/flora/root_shadow.tres")
const TerrainSurface := preload("res://assets/models/terrain/terrain_surface.gd")

var biome: String = "forest"
var showcase: bool = false
var showcase_machines: Dictionary = {}
var overlay := "none"
var top_down := false
var _pitch := OBLIQUE
var _marks: BoardOverlay
var _wave: MeshInstance3D
var _wave_motion: Tween
var _specimens: Node3D
var hover_cell := Vector2i(-1, -1)
var selected_cell := Vector2i(-1, -1)

var scenery: Node3D
var camera: Camera3D
var _pivot: Node3D
var _yaw: float = 45.0
var _yaw_target: float = 45.0
var _zoom: float = PLAY_ZOOM
var _zoom_target: float = PLAY_ZOOM
var _pan := Vector3.ZERO
var _camera_pan := Vector3.ZERO
var _dragging: bool = false
var _entry_age: float = 0.0
var _selection_lifts: Dictionary = {}
var _moving_cells: Dictionary = {}
var _tile_heights: Dictionary = {}
var _prop_base_heights: Dictionary = {}
var _props_root := Node3D.new()
var _cell_props: Dictionary = {}
var _tiles: Dictionary = {}          # cell -> MeshInstance3D
static var _terrain_meshes: Dictionary = {}
var _tile_mats: Dictionary = {}      # cell -> StandardMaterial3D
var _grid_root: Node3D
var _machine_root: Node3D
var _machine_nodes: Dictionary = {}        # uid -> Dictionary of nodes
var _growth_nodes: Dictionary = {}
var _frame_nodes: Dictionary = {}
var _hover_frame: Node3D
var _select_frame: Node3D
var _aura_preview: Node3D
var _badge_timer: float = 0.0
var _label_font: Font

func setup(biome_id: String, is_showcase: bool = false) -> void:
	biome = biome_id
	showcase = is_showcase
	_zoom = SHOWCASE_ZOOM if showcase else PLAY_ZOOM
	_zoom_target = _zoom
	_label_font = UITheme.build().default_font
	scenery = SceneryScript.new()
	add_child(scenery)
	scenery.build(biome, Land.world_seed)
	_specimens = scenery.get_node("WoodlandAndRock")
	_build_camera()
	_grid_root = Node3D.new()
	add_child(_grid_root)
	_machine_root = Node3D.new()
	add_child(_machine_root)
	add_child(_props_root)
	_build_tiles()
	if not showcase:
		var layer := CanvasLayer.new()
		layer.layer = 2
		add_child(layer)
		_marks = BoardOverlay.new()
		layer.add_child(_marks)
		_marks.view = self
		get_viewport().size_changed.connect(_marks.queue_redraw)
		_build_wave()
	_hover_frame = _frame(Color("b6fff2"), false)
	_select_frame = _frame(Color("ffdb8d"), true)
	_aura_preview = Node3D.new()
	add_child(_aura_preview)
	_refresh_growth_visuals()
	_on_frames_changed(biome)
	refresh_machines()
	if showcase: return
	Land.parcels_changed.connect(_on_parcels_changed)
	Land.cells_changed.connect(_on_cells_changed)
	Land.tide_started.connect(_on_tide_started)
	Sim.pod_fired.connect(_marks.fire)
	Sim.cycle_finished.connect(_on_cycle_finished)
	Sim.machines_changed.connect(_on_machines_changed)
	Sim.machines_worked.connect(_on_machines_worked)
	Sim.cultivations_changed.connect(_on_growth_changed)
	Sim.frames_changed.connect(_on_frames_changed)

func _on_growth_changed(b: String) -> void:
	if b == biome:
		_refresh_growth_visuals()
		_refresh_extractors()
		_update_aura_preview()
		_marks.refresh()

static func cell_to_world(cell: Vector2i) -> Vector3:
	return Vector3((cell.x - 5) * TILE, 0.0, (cell.y - 5) * TILE)

# ------------------------------------------------------------------ camera
func _build_camera() -> void:
	_pivot = Node3D.new()
	add_child(_pivot)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = _zoom
	camera.near = 1.0
	camera.far = 200.0
	_pivot.add_child(camera)
	_apply_camera()
	camera.current = true

func _apply_camera() -> void:
	var pitch := deg_to_rad(_pitch)
	_pivot.position = _camera_pan
	_pivot.rotation.y = deg_to_rad(_yaw)
	camera.position = Vector3(0, sin(pitch) * 60.0, cos(pitch) * 60.0)
	camera.rotation = Vector3(-pitch, 0, 0)
	camera.size = _zoom * lerpf(1.0, 1.17, inverse_lerp(OBLIQUE, OVERHEAD, _pitch))

func toggle_top_down() -> void:
	top_down = not top_down

func camera_state() -> Dictionary:
	return {"pan": [_pan.x, _pan.z], "yaw": _yaw_target, "zoom": _zoom_target,
		"top_down": top_down, "overlay": overlay}

func restore_camera(state: Dictionary) -> void:
	var pan: Variant = state.get("pan", [])
	if pan is Array and pan.size() == 2:
		_pan = Vector3(float(pan[0]), 0, float(pan[1])).clamp(-PAN_LIMIT, PAN_LIMIT)
		_camera_pan = _pan
	_yaw_target = 45.0 + snappedf(float(state.get("yaw", 45.0)) - 45.0, 90.0)
	_yaw = _yaw_target
	top_down = bool(state.get("top_down", false))
	_pitch = OVERHEAD if top_down else OBLIQUE
	_zoom_target = clampf(float(state.get("zoom", PLAY_ZOOM)), 9, 32)
	_zoom = _zoom_target
	_apply_camera()
	set_overlay(str(state.get("overlay", "none")))

func rotate_view(step: int) -> void:
	_yaw_target += 90.0 * step

func reset_view() -> void:
	_pan = Vector3.ZERO
	top_down = false
	_yaw_target += wrapf(45.0 - _yaw_target, -180.0, 180.0)
	_zoom_target = SHOWCASE_ZOOM if showcase else PLAY_ZOOM

func _input(event: InputEvent) -> void:
	# A release over the HUD still ends a drag started on the board.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_MIDDLE and not event.pressed:
		_dragging = false

func _unhandled_input(event: InputEvent) -> void:
	if showcase or Settings.is_open(): return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed: _zoom_target = clampf(_zoom_target - 1.5 * Settings.camera_speed, 9.0, 32.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed: _zoom_target = clampf(_zoom_target + 1.5 * Settings.camera_speed, 9.0, 32.0)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE: _dragging = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			context_requested.emit(_pick(mb.position), mb.position)
			get_viewport().set_input_as_handled()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			var c: Vector2i = _pick(mb.position)
			clicked.emit(c, mb.button_index)
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		if _dragging:
			var motion := Vector2(mm.relative.x, mm.relative.y / sin(deg_to_rad(_pitch)))
			_pan_by(-motion * camera.size / get_viewport().get_visible_rect().size.y)
		_set_hover(_pick(mm.position))

func _pick(screen: Vector2) -> Vector2i:
	var origin: Vector3 = camera.project_ray_origin(screen)
	var dir: Vector3 = camera.project_ray_normal(screen)
	if absf(dir.y) < 0.0001: return Vector2i(-1, -1)
	var nearest: float = INF
	var result := Vector2i(-1, -1)
	for cell: Vector2i in _tiles:
		var tile: MeshInstance3D = _tiles[cell]
		var inverse: Transform3D = tile.global_transform.affine_inverse()
		var hit: Variant = tile.get_aabb().intersects_ray(inverse * origin, inverse.basis * dir)
		if hit is Vector3:
			var distance: float = origin.distance_to(tile.global_transform * hit)
			if distance < nearest:
				nearest = distance
				result = cell
	return result

func _set_hover(c: Vector2i) -> void:
	if c == hover_cell: return
	if Land.in_grid(hover_cell): _moving_cells[hover_cell] = true
	if Land.in_grid(c): _moving_cells[c] = true
	hover_cell = c
	_place_frame(_hover_frame, c)
	hovered.emit(c)

func pan_keys(dir: Vector2, delta: float) -> void:
	if dir == Vector2.ZERO: return
	_pan_by(dir.limit_length() * delta * camera.size * .78)

func _pan_by(motion: Vector2) -> void:
	var offset := _pivot.global_basis * Vector3(motion.x, 0, motion.y)
	_pan = (_pan + offset * Settings.camera_speed).clamp(-PAN_LIMIT, PAN_LIMIT)

# ------------------------------------------------------------------ tiles
func _build_tiles() -> void:
	for y in range(GRID):
		for x in range(GRID):
			var c := Vector2i(x, y)
			var parcel: Dictionary = Land.get_parcel(biome, c)
			var h: float = float(parcel.height)
			_tile_heights[c] = h
			_prop_base_heights[c] = h
			var base: Vector3 = cell_to_world(c)
			var tile := MeshInstance3D.new()
			_set_tile_model(tile, str(parcel.land), c)
			tile.scale = Vector3(1.0392, 1.0, 1.0392)
			tile.position = base + Vector3(0, h - 0.31 - ENTRY_DEPTH, 0)
			_grid_root.add_child(tile)
			_tiles[c] = tile
			var props := Node3D.new()
			_props_root.add_child(props)
			_cell_props[c] = props
			props.position.y = -ENTRY_DEPTH
	_recolor_tiles()

func set_overlay(mode: String) -> void:
	if showcase: return
	overlay = mode if mode in BoardOverlay.MODES else "none"
	# The grid replaces tall silhouettes with their exact footprint.
	_machine_root.visible = overlay != "grid"
	_props_root.visible = overlay != "grid"
	for n: Dictionary in _machine_nodes.values(): n.badge.visible = overlay == "none"
	for n: Dictionary in _growth_nodes.values(): n.label.visible = overlay == "none"
	for model: Node3D in _frame_nodes.values(): model.get_node("Countdown").visible = overlay == "none"
	_marks.refresh(_tiles.keys())

func _recolor_tiles() -> void:
	for c: Vector2i in _tiles: _recolor_tile(c)

func _recolor_tile(c: Vector2i) -> void:
	var p := Land.get_parcel(biome, c)
	if p.is_empty(): return
	var tile: MeshInstance3D = _tiles[c]
	if tile.get_meta(&"land_id") != p.land:
		_set_tile_model(tile, p.land, c)
		_tile_heights[c] = float(p.height)
		_moving_cells[c] = true
		scenery.land.refresh_boundary(c)
	_sync_ground_marks(c, p)
	var col := Color.WHITE
	if p.land == "sheet_dirt": col = Color("b77961")
	elif str(p.land).begins_with("vein_"): col = Color(str(Data.land_types[p.land].color)).lightened(.24)
	var selected := c == selected_cell
	var mat: StandardMaterial3D = _tile_mats[c]
	mat.albedo_color = col.lightened(0.2) if selected else col
	mat.emission_enabled = selected
	mat.emission = Color("f6d67b")
	mat.emission_energy_multiplier = 0.18

func _plot_mark(tile: MeshInstance3D, slot: String, kind: String) -> void:
	var prop := tile.get_node_or_null(slot) as MeshInstance3D
	if kind == "":
		if prop: prop.free()
		return
	if not prop:
		prop = MeshInstance3D.new()
		prop.name = slot
		prop.position.y = .315
		tile.add_child(prop)
	if prop.get_meta("kind", "") == kind: return
	prop.set_meta("kind", kind)
	prop.mesh = _specimens.plot_mesh(kind)

func _sync_ground_marks(cell: Vector2i, p: Dictionary) -> void:
	if showcase: return
	var tile: MeshInstance3D = _tiles[cell]
	var kind := str(p.attachment)
	if Data.attachments.has(kind):
		var a := Land.attachment_at(biome, cell)
		kind += "_tamed" if a.tamed else ("_angry" if a.stage == 2 else "")
	tile.set_meta("wild", p.attachment)
	_plot_mark(tile, "Wild", kind)
	var seam := str(p.land) if p.land == "sheet_dirt" or str(p.land).begins_with("vein_") else ""
	if p.cooldown > 0: seam += "_cool"
	_plot_mark(tile, "Deposit", seam)
	var binding := "bramble" if p.stabilized else "bound"
	_plot_mark(tile, "Binding", "occupied" if p.occupied else (binding if p.locked else ""))
	if tile.get_meta("stable", false) == p.stabilized: return
	tile.set_meta("stable", p.stabilized)
	var mark := tile.get_node_or_null("Stable")
	if mark: mark.free()
	if p.stabilized:
		mark = Node3D.new()
		mark.name = "Stable"
		tile.add_child(mark)
		for i in 4:
			var rivet := Vector3(.62, .34, .62).rotated(Vector3.UP, PI * .5 * i)
			MeshKit.box(mark, Vector3(.135, .06, .135), rivet, Color("68ead7"), .45, false).rotation.y = PI * .25

func _frame(color: Color, selected: bool) -> Node3D:
	var f := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * (TILE - 0.025)
	f.mesh = plane
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = FocusShader
	material.set_shader_parameter("ink", color)
	material.set_shader_parameter("selected", selected)
	material.render_priority = 4 if selected else 3
	f.material_override = material
	f.visible = false
	add_child(f)
	return f

func _place_frame(f: Node3D, c: Vector2i) -> void:
	f.visible = Land.in_grid(c)
	if f.visible:
		var tile: MeshInstance3D = _tiles[c]
		f.position = tile.transform * Vector3(0, 0.34, 0)
		f.rotation = tile.rotation

func select_cell(c: Vector2i) -> void:
	var previous := selected_cell
	selected_cell = c
	if Land.in_grid(previous):
		_moving_cells[previous] = true
		_recolor_tile(previous)
	if Land.in_grid(c):
		_moving_cells[c] = true
		_recolor_tile(c)
	_place_frame(_select_frame, c)
	_update_aura_preview()
	if not showcase:
		_marks.refresh()
		for cell: Vector2i in [previous, c]:
			var m := Sim.machine_at(biome, cell)
			if _machine_nodes.has(m.get("uid")): _update_machine_node(m)

# ------------------------------------------------------------------ range preview
func _update_aura_preview() -> void:
	for ch in _aura_preview.get_children(): ch.queue_free()
	if showcase: return
	var origin := selected_cell
	if not Land.in_grid(origin): return
	var m := Sim.machine_at(biome, origin)
	var g := Sim.cultivation_at(biome, origin)
	var area := ""
	if not m.is_empty() or not Sim.frame_at(biome, origin).is_empty(): area = "adjacent"
	elif not g.is_empty():
		area = "surrounding" if g.level == 0 else Data.cultivations[g.species].area
	if area in ["", "self"]: return
	var footprint := Land.machine_neighbors(origin, area)
	for cell: Vector2i in footprint:
		var marker := _frame(Color("8feace"), false)
		marker.reparent(_aura_preview)
		marker.set_meta("cell", cell)
		_place_frame(marker, cell)

# ------------------------------------------------------------------ machines
func _on_frames_changed(b: String) -> void:
	if showcase or b != biome: return
	for cell: Vector2i in _frame_nodes.keys():
		if Sim.frame_at(b, cell).is_empty():
			_frame_nodes[cell].queue_free()
			_frame_nodes.erase(cell)
	for f: Dictionary in Sim.frames_in(b):
		var cell := Vector2i(int(f.cell[0]), int(f.cell[1]))
		if not _frame_nodes.has(cell):
			var model := Workshop.frame_model()
			_cell_props[cell].add_child(model)
			model.position = cell_to_world(cell) + Vector3.UP * float(_prop_base_heights[cell])
			var badge := _label("", Vector3.UP * 1.35, UITheme.BRASS, 28)
			badge.name = "Countdown"
			badge.visible = overlay == "none"
			badge.pixel_size = .009
			model.add_child(badge)
			_frame_nodes[cell] = model
		for id: String in ["eternity", "silence"]:
			var socket: MeshInstance3D = _frame_nodes[cell].get_node(id)
			socket.material_override = MeshKit.mat(Data.item_color(id), .55) if f[id] else MeshKit.mat(Color("554844"))
	_update_frame_labels()
	_update_aura_preview()
	_marks.refresh()

func _update_frame_labels() -> void:
	for cell: Vector2i in _frame_nodes:
		var f := Sim.frame_at(biome, cell)
		var label: Label3D = _frame_nodes[cell].get_node("Countdown")
		match f.get("stage"):
			"window", "forming":
				var phase := tr("Add") if f.stage == "window" else tr("Forming")
				label.text = "%s %.1fs" % [phase, f.remaining]
			_: label.text = Data.item_name("machine_frame")

func refresh_machines() -> void:
	var alive: Dictionary = {}
	for m: Dictionary in (showcase_machines.values() if showcase else Sim.machines_in(biome)):
		alive[m.uid] = true
		if _machine_nodes.has(m.uid) and (_machine_nodes[m.uid].type != m.type or _machine_nodes[m.uid].cell != m.cell):
			_machine_nodes[m.uid].root.queue_free()
			_machine_nodes.erase(m.uid)
		if not _machine_nodes.has(m.uid): _machine_nodes[m.uid] = _make_machine_node(m)
		_update_machine_node(m)
	for uid: int in _machine_nodes.keys():
		if not alive.has(uid):
			_machine_nodes[uid].root.queue_free()
			_machine_nodes.erase(uid)

func _make_machine_node(m: Dictionary) -> Dictionary:
	var root := Node3D.new()
	root.position = cell_to_world(m.cell) + Vector3(0, float(Land.get_parcel(biome, m.cell).height), 0)
	_machine_root.add_child(root)
	_add_root_shadow(root, 1.0)
	var model: Node3D = VOLUMES[m.type].instantiate()
	root.add_child(model)
	var badge := _label("", Vector3(0, MACHINE_BADGE_HEIGHT, 0), Color("f0b35b"), 30)
	badge.visible = overlay == "none"
	badge.pixel_size = 0.0115
	root.add_child(badge)
	var node: Dictionary = {"type": m.type, "cell": m.cell, "root": root, "model": model, "badge": badge, "phase": randf() * TAU, "playhead": 0.0}
	var light := OmniLight3D.new()
	light.light_color = {"propagator": Color("e4cf76"), "collector": Color("9cf2c6"), "extractor": Color("85d9ee")}[m.type]
	light.omni_range = 2.7
	light.light_energy = 0.0
	light.position = Vector3(0, 1.0, 0.3)
	root.add_child(light)
	node.light = light
	node.pulse = 0.0
	return node

func _add_root_shadow(root: Node3D, size_factor: float) -> void:
	var shadow := MeshInstance3D.new()
	shadow.name = "ContactShadow"
	shadow.mesh = RootShadow
	shadow.scale = Vector3(size_factor, 1.0, size_factor)
	shadow.position.y = .013
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(shadow)

func _update_machine_node(m: Dictionary) -> void:
	var n: Dictionary = _machine_nodes[m.uid]
	n.work_rate = 1.0 if showcase else (0.30 if m.enabled else 0.0)
	var badge: Label3D = n.badge
	badge.text = "" if m.enabled else tr("Paused")
	badge.modulate = Color("b9bec8")
	if not showcase and m.enabled and m.type == "extractor":
		var preview := Sim.preview_extractor(m.biome,m.cell)
		if not preview.active:
			badge.text = tr("Idle")
			n.work_rate = 0.0
		elif selected_cell == m.cell:
			badge.text = Data.item_name(preview.canister_id)
	var finish := Color.WHITE if m.enabled else Color("8f9ca8")
	if m.get("paralyzed_cycles", 0) > 0 or m.get("was_paralyzed", false):
		badge.text = "×"
		badge.modulate = UITheme.BAD
		n.work_rate = 0.0
		finish = Color("a68aaa")
	elif m.get("last_efficiency", 1) == 2 or m.get("efficiency_mult", 1) == 2:
		badge.text = "×2"
		badge.modulate = UITheme.GOOD
	n.model.set_finish(finish)

func _refresh_extractors(cells: Array = []) -> void:
	for uid: int in _machine_nodes:
		if _machine_nodes[uid].type != "extractor" or not Sim.machines.has(uid): continue
		var m: Dictionary = Sim.machines[uid]
		if cells.is_empty() or cells.any(func(c: Vector2i) -> bool: return c.distance_squared_to(m.cell) == 1):
			_update_machine_node(m)

func _on_machines_changed(b: String) -> void:
	if b == biome:
		refresh_machines()
		_marks.refresh()
		_update_aura_preview()

func _on_parcels_changed(b: String) -> void:
	if b == biome:
		_recolor_tiles()
		_marks.refresh(_tiles.keys())

func _on_cells_changed(b: String, cells: Array) -> void:
	if b != biome: return
	for c: Vector2i in cells: _recolor_tile(c)
	_refresh_extractors(cells)
	_marks.refresh(cells)

func _on_cycle_finished(_number: int) -> void:
	if overlay == "attachments" or (overlay == "tide" and Land.tide_remaining in [0, Land.TIDE_WARNING]):
		_marks.refresh()

func _on_machines_worked(uids: Array) -> void:
	# A local ripple of short pulses, independent of world time and simulation order.
	for uid: int in uids:
		if not _machine_nodes.has(uid): continue
		var c: Vector2i = _machine_nodes[uid].cell
		var tw := create_tween()
		tw.tween_interval(.022 * (c.x + c.y))
		tw.tween_callback(_pulse.bind(uid, Sim.machines[uid].last_output))

func _pulse(uid: int, out: Dictionary) -> void:
	if not _machine_nodes.has(uid): return
	var n: Dictionary = _machine_nodes[uid]
	n.pulse = 1.0
	if overlay != "none": return
	var text: String = ""
	var col := Color("f2e6c8")
	for id: String in out:
		text += "+%d %s  " % [int(out[id]), Data.item_name(id)]
		col = Data.item_color(id).lightened(0.3)
	if text == "": return
	var lbl: Label3D = _label(text.strip_edges(), n.root.position + Vector3(0, 3.4, 0), col, 30)
	lbl.pixel_size = 0.0105
	add_child(lbl)
	var tw := create_tween()
	tw.tween_property(lbl, "position:y", lbl.position.y + 1.2, 1.4)
	tw.parallel().tween_property(lbl, "modulate:a", 0.0, 1.4)
	tw.tween_callback(lbl.queue_free)

func _label(text: String, pos: Vector3, color: Color, size: int) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.position = pos
	l.font = _label_font
	l.font_size = size
	l.pixel_size = 0.006
	l.modulate = color
	l.outline_size = 8
	l.outline_modulate = Color("1a1416")
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.render_priority = 5
	return l

# ------------------------------------------------------------------ per frame
func _process(delta: float) -> void:
	_update_tile_motion(delta)
	if showcase: _yaw_target += delta * 0.6
	var moving := not is_equal_approx(_yaw, _yaw_target) or not is_equal_approx(_zoom, _zoom_target) or not _camera_pan.is_equal_approx(_pan)
	var pitch_goal := OVERHEAD if top_down else OBLIQUE
	if moving or not is_equal_approx(_pitch, pitch_goal):
		_yaw = lerpf(_yaw, _yaw_target, 1.0 - exp(-delta * 8.0))
		_zoom = lerpf(_zoom, _zoom_target, 1.0 - exp(-delta * 9.0))
		_pitch = lerpf(_pitch, pitch_goal, 1.0 - exp(-delta * 8.0))
		_camera_pan = _camera_pan.lerp(_pan, 1.0 - exp(-delta * 20.0))
		_apply_camera()
		if not showcase:
			if overlay != "none": _marks.queue_redraw()
			if Land.in_grid(hover_cell): _set_hover(_pick(get_viewport().get_mouse_position()))
	var sim_speed := 1.0 if showcase else (0.0 if Sim.paused else Sim.time_scale)
	for marker: Node3D in _aura_preview.get_children():
		_place_frame(marker, marker.get_meta("cell"))
	for uid: int in _machine_nodes:
		var n: Dictionary = _machine_nodes[uid]
		var m: Dictionary = showcase_machines.get(uid, {}) if showcase else Sim.machines.get(uid, {})
		if m.is_empty(): continue
		n.root.position.y = _tiles[m.cell].position.y + 0.31
		n.pulse = maxf(0.0, float(n.pulse) - delta * sim_speed * 0.55)
		var rate: float = float(n.work_rate) + float(n.pulse) * 1.5 if m.enabled else 0.0
		if sim_speed * rate > 0.0:
			n.playhead = fposmod(float(n.playhead) + delta * sim_speed * rate * WORK_CYCLES_PER_SECOND, 4.0)
			n.model.pose(n.playhead)
		if n.has("light"):
			var flicker := sin(float(n.playhead) * TAU + float(n.phase))
			var target := 0.38 + 0.1 * flicker + float(n.pulse) if rate > 0.0 else 0.0
			n.light.light_energy = lerpf(n.light.light_energy, target, 1.0 - exp(-4.0 * delta * sim_speed))
	_badge_timer -= delta
	if _badge_timer <= 0.0:
		_badge_timer = 0.15
		_update_frame_labels()

# The sweep is presentation only. It never holds up the next settlement.
func _build_wave() -> void:
	_wave = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * TILE * GRID
	_wave.mesh = plane
	_wave.visible = false
	_wave.position.y = .15
	_wave.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var crest := ShaderMaterial.new()
	crest.shader = TideCrestShader
	crest.set_shader_parameter("crest_color", Color("a7f6fa").lerp(Data.palette(biome, "accent"), .25))
	_wave.material_override = crest
	add_child(_wave)

func _on_tide_started(edge: int) -> void:
	if _wave_motion: _wave_motion.kill()
	var crest: ShaderMaterial = _wave.material_override
	crest.set_shader_parameter("direction", [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP][edge])
	_wave.show()
	_wave_motion = create_tween()
	_wave_motion.tween_method(func(progress: float) -> void:
		crest.set_shader_parameter("progress", progress), 0.0, 1.0, WAVE_SECONDS)
	_wave_motion.tween_callback(_wave.hide)

func _set_tile_model(tile: MeshInstance3D, id: String, cell: Vector2i) -> void:
	if tile.get_meta(&"land_id", "") == id: return
	tile.set_meta(&"land_id", id)
	# New plot types share the painted sand strata and use their own top relief.
	var surface := "sheet_sand" if id == "sheet_dirt" or id.begins_with("vein_") else id
	if not _terrain_meshes.has(surface):
		_terrain_meshes[surface] = load("res://assets/models/terrain/%s.tres" % surface)
	tile.mesh = _terrain_meshes[surface]
	var top := TerrainSurface.apply(tile, surface, biome, cell)
	tile.set_surface_override_material(0, top)
	_tile_mats[cell] = top

func _refresh_growth_visuals() -> void:
	if showcase: return
	var alive: Dictionary = {}
	for key: String in Sim.cultivations:
		var g: Dictionary = Sim.cultivations[key]
		if g.biome != biome: continue
		alive[key] = true
		if not _growth_nodes.has(key):
			var cell := Vector2i(int(g.cell[0]), int(g.cell[1]))
			var root := Node3D.new()
			_cell_props[cell].add_child(root)
			root.position = cell_to_world(cell) + Vector3.UP * float(_prop_base_heights[cell])
			_add_root_shadow(root, .52)
			var label := _label("", Vector3.UP, UITheme.CREAM, 28)
			label.visible = overlay == "none"
			label.pixel_size = .0095
			root.add_child(label)
			_growth_nodes[key] = {"root": root, "model": null, "label": label, "stage": ""}
		var nodes: Dictionary = _growth_nodes[key]
		var stage := "%s%s%d" % [g.line, g.species, g.level]
		if nodes.stage != stage:
			nodes.stage = stage
			if nodes.model: nodes.model.free()
			nodes.model = Flora.growth_model(g, _specimens)
			nodes.root.add_child(nodes.model)
			nodes.label.position.y = nodes.model.get_aabb().end.y * nodes.model.scale.y + .22
		var suffix := ""
		if g.status == "stagnant": suffix = " · " + tr("Stagnant")
		if g.status == "maxed": suffix = " ★"
		nodes.label.text = "Lv.%d%s" % [g.level, suffix]
		nodes.label.modulate = UITheme.BRASS if g.status == "stagnant" else Data.item_color(g.line).lightened(.28)
	for key: String in _growth_nodes.keys():
		if not alive.has(key):
			_growth_nodes[key].root.queue_free()
			_growth_nodes.erase(key)

func _update_tile_motion(delta: float) -> void:
	# Once the entrance has settled, touch only the parcels that still have a lift or tide in flight.
	var entering := _entry_age < 1.37
	_entry_age += delta
	var cells: Array = _tiles.keys() if entering else _moving_cells.keys()
	var blend := 1.0 - exp(-delta * 14.0)
	for cell: Vector2i in cells:
		var target := 0.38 if cell == selected_cell else (0.095 if cell == hover_cell else 0.0)
		var lift := lerpf(float(_selection_lifts.get(cell, 0.0)), target, blend)
		var settled := absf(target - lift) < 0.001
		if settled: lift = target
		_selection_lifts[cell] = lift
		var tile: MeshInstance3D = _tiles[cell]
		var t := clampf((_entry_age - float(cell.x + cell.y) * 0.04) / 0.56, 0.0, 1.0)
		tile.position.y = float(_tile_heights[cell]) - 0.31 + lift - ENTRY_DEPTH * pow(1.0 - t, 3.0)
		if settled: _moving_cells.erase(cell)
		_cell_props[cell].position.y = tile.position.y + 0.31 - float(_prop_base_heights[cell])
	if is_instance_valid(_select_frame): _place_frame(_select_frame, selected_cell)
	if is_instance_valid(_hover_frame): _place_frame(_hover_frame, hover_cell if hover_cell != selected_cell else Vector2i(-1, -1))
	if not cells.is_empty() and overlay != "none": _marks.queue_redraw()
