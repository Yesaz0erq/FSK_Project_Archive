extends Node3D
## An inhabited 3D landscape around the 11×11 playable plot grid.
## Simulation data lives in Land / Sim; this node only presents it and reports input.

signal hovered(cell: Vector2i)
signal clicked(cell: Vector2i, button: int)
signal context_requested(cell: Vector2i, point: Vector2)

const WILD_PIGMENT := {
	"forest": Color("fbffff"), "desert": Color("ffe5c1"),
	"volcano": Color("ffbebf"), "snow": Color("b8deff65"),
}
const TILE: float = 1.6
const GRID: int = 11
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
const PixelPresentShader := preload("res://assets/shaders/pixel_present.gdshader")
const RootShadow := preload("res://assets/models/flora/root_shadow.tres")
const TerrainSurface := preload("res://assets/models/terrain/terrain_surface.gd")
const PIXEL_GRADE := {
	"forest": {
		"shadow": Color("121225"),
		"mid": Color("fcf3ff"),
		"highlight": Color("ffdfa0"),
		"bloom": 0.30,
		"vignette": 0.24,
	},
	"desert": {
		"shadow": Color("1b1228"),
		"mid": Color("fbf4ec"),
		"highlight": Color("ffd494"),
		"bloom": 0.28,
		"vignette": 0.24,
	},
	"volcano": {
		"shadow": Color("161124"),
		"mid": Color("f6ecee"),
		"highlight": Color("ff9d6e"),
		"bloom": 0.36,
		"vignette": 0.27,
	},
	"snow": {
		"shadow": Color("111734"),
		"mid": Color("f2f7ff"),
		"highlight": Color("ffeed8"),
		"bloom": 0.30,
		"vignette": 0.22,
	},
}

var biome: String = "forest"
var showcase: bool = false
var showcase_machines: Dictionary = {}
var overlay := "none"
var _specimens: Node3D
var hover_cell := Vector2i(-1, -1)
var selected_cell := Vector2i(-1, -1)

var scenery: Node3D
var camera: Camera3D
var _pixel_vp: SubViewport
var _pixel_camera: Camera3D
var _pixel_layer: CanvasLayer
var _pixel_rect: TextureRect
var _pixel_mat: ShaderMaterial
var _label_layer: CanvasLayer
var _label_root: Control
var _world_labels: Array[Dictionary] = []
var _output_size := Vector2.ZERO
var _last_pixel_scale := -1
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
var _recolor_pending := false
var _cell_props: Dictionary = {}
var _tiles: Dictionary = {}          # cell -> MeshInstance3D
var _tide_tweens: Dictionary = {}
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
var _t: float = 0.0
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
	_build_pixel_pipeline()
	_build_label_layer()
	_grid_root = Node3D.new()
	add_child(_grid_root)
	_machine_root = Node3D.new()
	add_child(_machine_root)
	_build_tiles()
	_hover_frame = _frame(Color("a8fff1"), false)
	_select_frame = _frame(Color("ffde84"), true)
	_aura_preview = Node3D.new()
	add_child(_aura_preview)
	_refresh_growth_visuals()
	_on_frames_changed(biome)
	refresh_machines()
	_apply_camera()
	_sync_world_labels()
	Settings.display_style_changed.connect(_on_display_style_changed)
	Land.parcels_changed.connect(_on_parcels_changed)
	Land.tide_tile_changed.connect(_on_tide_tile)
	Land.tide_tile_transformed.connect(_on_tide_transform)
	Land.tide_tiles_settled.connect(_settle_wave_view)
	Sim.machines_changed.connect(_on_machines_changed)
	Sim.machine_cycled.connect(_on_machine_cycled)
	Sim.cultivations_changed.connect(_on_growth_changed)
	Sim.frames_changed.connect(_on_frames_changed)

func _exit_tree() -> void:
	if Settings.display_style_changed.is_connected(_on_display_style_changed):
		Settings.display_style_changed.disconnect(_on_display_style_changed)

func _on_display_style_changed() -> void:
	_last_pixel_scale = -1
	_sync_pixel_viewport()
	_sync_pixel_camera()

func _on_growth_changed(b: String) -> void:
	if b == biome:
		_refresh_growth_visuals()
		_update_aura_preview()
		_queue_recolor()

static func cell_to_world(cell: Vector2i) -> Vector3:
	return Vector3((cell.x - 5) * TILE, 0.0, (cell.y - 5) * TILE)

# ------------------------------------------------------------------ camera & 3D-to-2D pixel pipeline
func _build_camera() -> void:
	_pivot = Node3D.new()
	add_child(_pivot)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = _zoom
	camera.near = 1.0
	camera.far = 200.0
	# Main camera provides exact native-screen projection & picking while the
	# dedicated pixel SubViewport renders all 3D geometry without MSAA.
	camera.cull_mask = 0
	_pivot.add_child(camera)
	_apply_camera()
	camera.current = true

func _build_pixel_pipeline() -> void:
	_pixel_vp = SubViewport.new()
	_pixel_vp.name = "Pixel3DViewport"
	_pixel_vp.own_world_3d = false
	_pixel_vp.transparent_bg = false
	_pixel_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_pixel_vp.msaa_3d = Viewport.MSAA_DISABLED
	_pixel_vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_pixel_vp.use_taa = false
	_pixel_vp.snap_2d_transforms_to_pixel = true
	_pixel_vp.snap_2d_vertices_to_pixel = true
	add_child(_pixel_vp)

	_pixel_camera = Camera3D.new()
	_pixel_camera.name = "PixelCamera3D"
	_pixel_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_pixel_camera.near = 1.0
	_pixel_camera.far = 200.0
	_pixel_camera.cull_mask = 1
	_pixel_vp.add_child(_pixel_camera)
	_pixel_camera.current = true

	_pixel_layer = CanvasLayer.new()
	_pixel_layer.name = "Pixel3DPresent"
	_pixel_layer.layer = 1
	add_child(_pixel_layer)

	_pixel_rect = TextureRect.new()
	_pixel_rect.name = "PixelCanvas"
	_pixel_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pixel_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pixel_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_pixel_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pixel_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_pixel_rect.texture = _pixel_vp.get_texture()

	_pixel_mat = ShaderMaterial.new()
	_pixel_mat.shader = PixelPresentShader
	var grade: Dictionary = PIXEL_GRADE.get(biome, PIXEL_GRADE.forest)
	_pixel_mat.set_shader_parameter("shadow_tint", grade.shadow)
	_pixel_mat.set_shader_parameter("mid_tint", grade.mid)
	_pixel_mat.set_shader_parameter("highlight_tint", grade.highlight)
	_pixel_mat.set_shader_parameter("bloom_strength", grade.bloom)
	_pixel_mat.set_shader_parameter("vignette_strength", grade.vignette)
	_pixel_rect.material = _pixel_mat
	_pixel_layer.add_child(_pixel_rect)
	_sync_pixel_viewport()

func _build_label_layer() -> void:
	_label_layer = CanvasLayer.new()
	_label_layer.name = "WorldBadges"
	_label_layer.layer = 2
	add_child(_label_layer)
	_label_root = Control.new()
	_label_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_label_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label_layer.add_child(_label_root)

func _sync_pixel_viewport() -> void:
	if _pixel_vp == null: return
	# canvas_items keeps a logical HUD size even when the physical framebuffer changes.
	var pixels := Vector2(get_window().size).max(Vector2(64, 64))
	var scale_i: int = clampi(Settings.pixel_scale, 2, 4)
	if pixels == _output_size and scale_i == _last_pixel_scale: return
	_output_size = pixels
	_last_pixel_scale = scale_i
	var logical := pixels / float(scale_i)
	var vp_size := Vector2i(maxi(16, ceili(logical.x) + 2), maxi(16, ceili(logical.y) + 2))
	_pixel_vp.size = vp_size
	_pixel_mat.set_shader_parameter("pixel_scale", float(scale_i))
	_pixel_mat.set_shader_parameter("vp_size", Vector2(vp_size))

func _sync_pixel_camera() -> void:
	if _pixel_camera == null or _pixel_vp == null: return
	_sync_pixel_viewport()
	var scale_f := float(clampi(Settings.pixel_scale, 2, 4))
	var vp_h := float(maxi(16, _pixel_vp.size.y))
	var texel_world := _zoom * scale_f / _output_size.y
	_pixel_camera.size = texel_world * vp_h

	var cam_xf := camera.global_transform
	var basis3 := cam_xf.basis
	var origin := cam_xf.origin
	var rx := origin.dot(basis3.x)
	var ry := origin.dot(basis3.y)
	var rz := origin.dot(basis3.z)
	var snapped_rx := roundf(rx / texel_world) * texel_world
	var snapped_ry := roundf(ry / texel_world) * texel_world
	var rem := Vector2((rx - snapped_rx) / texel_world, (ry - snapped_ry) / texel_world)
	_pixel_camera.global_transform = Transform3D(
		basis3,
		basis3.x * snapped_rx + basis3.y * snapped_ry + basis3.z * rz
	)
	_pixel_mat.set_shader_parameter("texel_offset", rem)

func _apply_camera() -> void:
	var pitch: float = deg_to_rad(33.0)
	_pivot.position = _camera_pan
	_pivot.rotation.y = deg_to_rad(_yaw)
	camera.position = Vector3(0, sin(pitch) * 60.0, cos(pitch) * 60.0)
	camera.rotation = Vector3(-pitch, 0, 0)
	camera.size = _zoom
	_sync_pixel_camera()

func rotate_view(step: int) -> void:
	_yaw_target += 90.0 * step

func reset_view() -> void:
	_pan = Vector3.ZERO
	_zoom_target = SHOWCASE_ZOOM if showcase else PLAY_ZOOM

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
			var scale_f: float = _zoom / get_viewport().get_visible_rect().size.y
			var right: Vector3 = _pivot.global_transform.basis.x
			var fwd: Vector3 = Vector3(_pivot.global_transform.basis.z.x, 0, _pivot.global_transform.basis.z.z).normalized()
			_pan -= (right * mm.relative.x + fwd * mm.relative.y * 1.7) * scale_f * Settings.camera_speed
			_pan = _pan.clamp(Vector3(-12, 0, -12), Vector3(12, 0, 12))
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
	var right: Vector3 = _pivot.global_transform.basis.x
	var fwd: Vector3 = Vector3(_pivot.global_transform.basis.z.x, 0, _pivot.global_transform.basis.z.z).normalized()
	_pan += (right * dir.x + fwd * dir.y) * delta * _zoom * 0.9 * Settings.camera_speed
	_pan = _pan.clamp(Vector3(-12, 0, -12), Vector3(12, 0, 12))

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
			# Meet adjoining faces exactly, including the outer valley margin.
			var span := tile.mesh.get_aabb().size
			tile.scale = Vector3(TILE / span.x, 1.0, TILE / span.z)
			tile.position = base + Vector3(0, h - 0.31 - ENTRY_DEPTH, 0)
			_grid_root.add_child(tile)
			_tiles[c] = tile
			var props := Node3D.new()
			_grid_root.add_child(props)
			_cell_props[c] = props
			props.position.y = -ENTRY_DEPTH
	_recolor_tiles()

func set_overlay(mode: String) -> void:
	overlay = mode
	_recolor_tiles()

func _recolor_tiles() -> void:
	_recolor_pending = false
	for c: Vector2i in _tiles:
		_recolor_tile(c)

func _recolor_tile(c: Vector2i) -> void:
	if _tide_tweens.has(c): return
	var p: Dictionary = Land.get_parcel(biome, c)
	_sync_ground_marks(c, p)
	var col := Color.WHITE
	if overlay != "none":
		var g := Sim.cultivation_at(biome, c)
		col = Color("50566a")
		match overlay:
			"cultivation":
				col = Color("95994c") if p.attachment != "" else Color("53828a")
				if not g.is_empty(): col = Data.item_color(g.line)
			"power":
				if Sim.cultivation_power_pct(g) > 0: col = Data.item_color(g.line)
				if Sim.machine_at(biome, c).get("type") == "extractor": col = Color("8feeff")
			"support":
				col = Color("68caca") if p.support >= 1 else Color("983f49")
				if p.stabilized: col = Color("cedd61")
	var selected: bool = c == selected_cell
	_tile_mats[c].albedo_color = col.lightened(0.2) if selected else col
	_tile_mats[c].emission_enabled = selected
	_tile_mats[c].emission = Color("f6d67b")
	_tile_mats[c].emission_energy_multiplier = 0.18

func _sync_ground_marks(cell: Vector2i, p: Dictionary) -> void:
	if showcase: return
	var tile: MeshInstance3D = _tiles[cell]
	if tile.get_meta("wild", "") != p.attachment:
		tile.set_meta("wild", p.attachment)
		var wild := tile.get_node_or_null("Wild")
		if wild: wild.free()
		if p.attachment != "":
			var prop := MeshInstance3D.new()
			prop.name = "Wild"
			# Keep the silhouette inside the cell and the same after a tide or reload.
			var variety := hash([Land.world_seed, biome, cell])
			prop.mesh = _specimens.plot_mesh(p.attachment, variety % 7)
			prop.set_instance_shader_parameter("growing_season", WILD_PIGMENT[biome])
			var angle := float((variety >> 2) & 63) * TAU / 64.0
			prop.rotation.y = angle
			prop.position = Vector3(0.09, 0.315, 0.0).rotated(Vector3.UP, angle)
			prop.scale = Vector3.ONE * (0.90 + 0.022 * float((variety >> 8) & 15))
			tile.add_child(prop)
	if tile.get_meta("stable", false) != p.stabilized:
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
			badge.pixel_size = .009
			model.add_child(badge)
			_frame_nodes[cell] = model
		for id: String in ["eternity", "silence"]:
			var socket: MeshInstance3D = _frame_nodes[cell].get_node(id)
			socket.material_override = MeshKit.mat(Data.item_color(id), .55) if f[id] else MeshKit.mat(Color("554844"))
	_update_frame_labels()
	_update_aura_preview()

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
	badge.pixel_size = 0.0115
	root.add_child(badge)
	var node: Dictionary = {"type": m.type, "cell": m.cell, "root": root, "model": model, "badge": badge, "phase": randf() * TAU, "playhead": 0.0}
	var light := OmniLight3D.new()
	light.light_color = {"propagator": Color("f5cf74"), "collector": Color("7bf6d0"), "extractor": Color("74e4ff")}[m.type]
	light.omni_range = 4.6
	light.omni_attenuation = 1.15
	light.light_energy = 0.0
	light.position = Vector3(0, 1.15, 0.25)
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
			badge.text = preview.canister_name
	n.model.set_finish(Color.WHITE if m.enabled else Color("8f9ca8"))

func _on_machines_changed(b: String) -> void:
	if b == biome:
		refresh_machines()
		if overlay == "power": _queue_recolor()
		_update_aura_preview()

func _on_parcels_changed(b: String) -> void:
	if b == biome: _queue_recolor()

func _queue_recolor() -> void:
	if not _recolor_pending:
		_recolor_pending = true
		_recolor_tiles.call_deferred()

func _on_machine_cycled(uid: int) -> void:
	if showcase or not _machine_nodes.has(uid): return
	var n: Dictionary = _machine_nodes[uid]
	n.pulse = 1.0
	var m: Dictionary = Sim.machines.get(uid, {})
	var out: Dictionary = m.get("last_output", {})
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
	l.outline_modulate = Color("120e14")
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.render_priority = 5
	# Hide from the low-res 3D pixel camera; projected crisply in native 2D instead.
	l.layers = 2
	if _label_root != null:
		var badge := Label.new()
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.add_theme_font_override("font", _label_font)
		badge.add_theme_font_size_override("font_size", clampi(roundi(size * 0.52), 12, 18))
		badge.add_theme_color_override("font_outline_color", Color("0c0a10ee"))
		badge.add_theme_constant_override("outline_size", 4)
		badge.visible = false
		_label_root.add_child(badge)
		_world_labels.append({"source": l, "view": badge})
	return l

func _sync_world_labels() -> void:
	if _label_root == null or camera == null: return
	var bounds := Rect2(Vector2(-120, -40), get_viewport().get_visible_rect().size + Vector2(240, 80))
	var i := _world_labels.size() - 1
	while i >= 0:
		var entry: Dictionary = _world_labels[i]
		var src_var: Variant = entry.source
		var view_var: Variant = entry.view
		if not is_instance_valid(src_var):
			if is_instance_valid(view_var): (view_var as Node).queue_free()
			_world_labels.remove_at(i)
			i -= 1
			continue
		if not is_instance_valid(view_var):
			_world_labels.remove_at(i)
			i -= 1
			continue
		var src: Label3D = src_var
		var view_lbl: Label = view_var
		if not src.is_inside_tree() or not src.is_visible_in_tree() or src.text.is_empty() or src.modulate.a <= 0.01:
			view_lbl.visible = false
		else:
			var pt := camera.unproject_position(src.global_position)
			if bounds.has_point(pt):
				if view_lbl.text != src.text:
					view_lbl.text = src.text
					view_lbl.reset_size()
				view_lbl.modulate = src.modulate
				view_lbl.position = (pt - view_lbl.size * Vector2(0.5, 1.0)).round()
				view_lbl.visible = true
			else:
				view_lbl.visible = false
		i -= 1

# ------------------------------------------------------------------ per frame
func _process(delta: float) -> void:
	_update_tile_motion(delta)
	var in_wave := not Land.tide_state.is_empty()
	for tween: Tween in _tide_tweens.values():
		tween.set_speed_scale(0.0 if Sim.paused else (1.0 if in_wave else Sim.time_scale))
	_t += delta
	if showcase: _yaw_target += delta * 0.6
	_yaw = lerpf(_yaw, _yaw_target, 1.0 - exp(-delta * 7.0))
	_zoom = lerpf(_zoom, _zoom_target, 1.0 - exp(-delta * 9.0))
	_camera_pan = _camera_pan.lerp(_pan, 1.0 - exp(-delta * 20.0))
	_apply_camera()
	var sim_speed := 1.0 if showcase else (0.0 if Sim.paused or in_wave else Sim.time_scale)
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
			var target := 0.92 + 0.22 * flicker + float(n.pulse) * 1.4 if rate > 0.0 else 0.14
			n.light.light_energy = lerpf(n.light.light_energy, target, 1.0 - exp(-4.0 * delta * sim_speed))
	_badge_timer -= delta
	if _badge_timer <= 0.0:
		_badge_timer = 0.15
		_update_frame_labels()
		for m2: Dictionary in (showcase_machines.values() if showcase else Sim.machines_in(biome)):
			if _machine_nodes.has(m2.uid): _update_machine_node(m2)
	_sync_world_labels()

func _begin_tide_motion(cell: Vector2i, new_id: String) -> Tween:
	var tile: MeshInstance3D = _tiles[cell]
	if _tide_tweens.has(cell):
		_tide_tweens[cell].kill()
	tile.rotation = Vector3.ZERO
	tile.material_overlay = null
	_tile_heights[cell] = float(Data.land_types[new_id].get("height", 0.0))
	_moving_cells[cell] = true
	var tween := create_tween()
	tween.set_speed_scale(0.0 if Sim.paused else (1.0 if not Land.tide_state.is_empty() else Sim.time_scale))
	_tide_tweens[cell] = tween
	scenery.land.refresh_boundary(cell)
	return tween

func _settle_wave_view() -> void:
	if showcase: return
	# A single slow frame can advance several rows before the renderer runs.
	for tween: Tween in _tide_tweens.values():
		tween.set_speed_scale(1.0)
		tween.custom_step(1.0)
	scenery.land.settle_wave()

func _finish_tide_motion(cell: Vector2i) -> void:
	var tile: MeshInstance3D = _tiles[cell]
	tile.material_overlay = null
	tile.rotation = Vector3.ZERO
	_tide_tweens.erase(cell)
	_moving_cells[cell] = true
	_queue_recolor()

func _on_tide_tile(b: String, cell: Vector2i, old_id: String, next_id: String, edge: int) -> void:
	if b != biome or showcase or not _tiles.has(cell): return
	if old_id in ["sheet_river", "sheet_riverbed"] and next_id in ["sheet_river", "sheet_riverbed"]:
		_on_tide_transform(b, cell, old_id, next_id, edge)
		return
	var tile: MeshInstance3D = _tiles[cell]
	var tween := _begin_tide_motion(cell, next_id)
	var start_y := tile.position.y
	var axis: Vector3 = Vector3.FORWARD if edge < 2 else Vector3.RIGHT
	if edge == 1 or edge == 2: axis = -axis
	_set_tile_model(tile, old_id, cell)
	var animate := func(t: float) -> void:
		var lift := float(_selection_lifts.get(cell, 0.0))
		var rest_y := float(_tile_heights[cell]) - 0.31 + lift
		var angle := smoothstep(0.0, 1.0, t) * PI
		tile.position.y = lerpf(start_y, rest_y, t) + 0.93 * sin(t * PI)
		tile.rotation = axis * (angle if t < 0.5 else angle - PI)
	tween.tween_method(animate, 0.0, 0.5, Land.TIDE_ROW_SECONDS * 0.43)
	tween.tween_callback(_set_tile_model.bind(tile, next_id, cell))
	tween.tween_method(animate, 0.5, 1.0, Land.TIDE_ROW_SECONDS * 0.43)
	tween.tween_callback(_finish_tide_motion.bind(cell))

func _set_tile_model(tile: MeshInstance3D, id: String, cell: Vector2i) -> void:
	if tile.get_meta(&"land_id", "") == id: return
	tile.set_meta(&"land_id", id)
	var model_path: String = "res://assets/models/terrain/%s.tres" % id
	tile.material_override = null
	if not _terrain_meshes.has(id) and ResourceLoader.exists(model_path):
		_terrain_meshes[id] = load(model_path)
	if _terrain_meshes.has(id):
		tile.mesh = _terrain_meshes[id]
		var top := TerrainSurface.apply(tile, id, biome, cell)
		tile.set_surface_override_material(0, top)
		_tile_mats[cell] = top
	else:
		var fallback := BoxMesh.new()
		fallback.size = Vector3(TILE - 0.07, 0.62, TILE - 0.07)
		tile.mesh = fallback
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(str(Data.land_types[id].color))
		tile.material_override = material
		_tile_mats[cell] = material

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
		if not _tide_tweens.has(cell):
			var t := clampf((_entry_age - float(cell.x + cell.y) * 0.04) / 0.56, 0.0, 1.0)
			tile.position.y = float(_tile_heights[cell]) - 0.31 + lift - ENTRY_DEPTH * pow(1.0 - t, 3.0)
			if settled: _moving_cells.erase(cell)
		_cell_props[cell].position.y = tile.position.y + 0.31 - float(_prop_base_heights[cell])
	if is_instance_valid(_select_frame): _place_frame(_select_frame, selected_cell)
	if is_instance_valid(_hover_frame): _place_frame(_hover_frame, hover_cell if hover_cell != selected_cell else Vector2i(-1, -1))

func _on_tide_transform(b: String, cell: Vector2i, old_id: String, new_id: String, edge: int) -> void:
	if b != biome or showcase or not _tiles.has(cell): return
	var tile: MeshInstance3D = _tiles[cell]
	var tween := _begin_tide_motion(cell, new_id)
	if old_id != "": _set_tile_model(tile, old_id, cell)
	var crest := ShaderMaterial.new()
	crest.shader = TideCrestShader
	var directions: Array[Vector2] = [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]
	crest.set_shader_parameter("direction", directions[edge])
	crest.set_shader_parameter("crest_color", Color("a7f6fa").lerp(Data.palette(biome, "accent"), 0.42))
	tile.material_overlay = crest
	var start_y: float = tile.position.y - float(_selection_lifts.get(cell, 0.0))
	var end_y: float = float(_tile_heights[cell]) - 0.31
	var sweep := func(progress: float) -> void:
		crest.set_shader_parameter("progress", progress)
		tile.position.y = lerpf(start_y, end_y, smoothstep(0.0, 1.0, progress)) + float(_selection_lifts.get(cell, 0.0))
	tween.tween_method(sweep, 0.0, 0.5, Land.TIDE_ROW_SECONDS * 0.39)
	tween.tween_callback(_set_tile_model.bind(tile, new_id, cell))
	tween.tween_method(sweep, 0.5, 1.0, Land.TIDE_ROW_SECONDS * 0.39)
	tween.tween_callback(_finish_tide_motion.bind(cell))
