extends Node
## Dead Cells / BV1Yb421e7UY Multi-Pass 3D-to-2D Sprite Baker.
## Run with Godot's Compatibility renderer: --path . res://tools/machine_models/bake.tscn
## Exports crisp nearest-neighbor pixel sprites (NO cartoon ink outline) in 4 passes:
##   <id>.png / <id>_portrait.png         - Lit PBR composite (for buttons, radial, cards)
##   <id>_albedo.png / _portrait_albedo   - Pure Base Albedo (Pass 1)
##   <id>_normal.png / _portrait_normal   - View-space Normal Map (Pass 4)
##   <id>_orm.png    / _portrait_orm      - Emissive / Grit Roughness / Metallic (Pass 2 & 3)
##   <id>_shadow.png                      - Sun silhouette projection
const Kit := preload("res://tools/machine_models/kit.gd")
const Layout := preload("res://scripts/world/machine_sprites.gd")
const PAINT_TEX := preload("res://assets/models/flora/organ_paint.png")
const BAKE_ALBEDO := preload("res://tools/machine_models/bake_albedo.gdshader")
const BAKE_NORMAL := preload("res://tools/machine_models/bake_normal.gdshader")
const BAKE_ORM := preload("res://tools/machine_models/bake_orm.gdshader")
const ACTIVE_IDS := ["propagator", "collector", "extractor"]
const PHASE_IDS := ["phase1", "phase2_1", "phase2_2", "phase3_1", "phase3_2"]
const GROUPS := {
	"flora": ACTIVE_IDS,
	"flora_growth": PHASE_IDS,
	"botany": ["pitcher_still", "leafwing_turbine", "taproot_drill"],
	"thermal": ["seedpod_kiln", "gourd_kettle", "ember_lily", "mist_fern"],
	"workshop": ["spore_garden", "vine_loom", "bloom_press"],
}
const OUT := "res://assets/machines/baked/"
var viewport := SubViewport.new()
var camera := Camera3D.new()
var stage := Node3D.new()
var _mat_albedo: ShaderMaterial
var _mat_normal: ShaderMaterial
var _mat_orm: ShaderMaterial

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	_mat_albedo = ShaderMaterial.new()
	_mat_albedo.shader = BAKE_ALBEDO
	_mat_albedo.set_shader_parameter("paint", PAINT_TEX)
	_mat_normal = ShaderMaterial.new()
	_mat_normal.shader = BAKE_NORMAL
	_mat_normal.set_shader_parameter("paint", PAINT_TEX)
	_mat_orm = ShaderMaterial.new()
	_mat_orm.shader = BAKE_ORM

	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	add_child(viewport)
	viewport.add_child(stage)
	stage.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = Layout.WORLD_SIZE
	camera.near = 0.1
	camera.far = 18.0
	camera.current = true
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0, 0, 0, 0)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color("2a3c56")
	world.environment.ambient_light_energy = 0.34
	world.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	stage.add_child(world)
	# Atmospheric chiaroscuro key + opposing cyan rim (no cartoon black outline pass!).
	var key := DirectionalLight3D.new()
	stage.add_child(key)
	key.position = Vector3(-3, 6, 4)
	key.look_at(Vector3.ZERO)
	key.light_color = Color("ffdda2")
	key.light_energy = 1.48
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 13.0
	key.shadow_bias = 0.03
	key.shadow_opacity = 0.85
	var rim := DirectionalLight3D.new()
	stage.add_child(rim)
	rim.position = Vector3(3, 2.5, -4)
	rim.look_at(Vector3.ZERO)
	rim.light_color = Color("6ae8d8")
	rim.light_energy = 0.72

	var wanted := OS.get_cmdline_user_args()
	if wanted.is_empty():
		wanted.append_array(PackedStringArray(ACTIVE_IDS))
	var all_ids: Array = []
	for ids: Array in GROUPS.values(): all_ids.append_array(ids)
	for id: String in wanted:
		if not all_ids.has(id):
			push_error("Unknown machine: " + id)
			get_tree().quit(1)
			return
	for model_group: String in GROUPS:
		for id: String in GROUPS[model_group]:
			if not wanted.has(id): continue
			if id in ACTIVE_IDS or id in PHASE_IDS:
				var model: Node3D = load("res://assets/models/flora/%s.scn" % id).instantiate()
				stage.add_child(model)
				var captured: bool = await _bake_growth(id) if id in PHASE_IDS else await _bake(id, model)
				model.free()
				if not captured:
					get_tree().quit(1)
					return
				continue
			var source: Script = load("res://tools/machine_models/%s.gd" % model_group)
			if not source or not source.can_instantiate():
				push_error("Cannot load 3D model source for " + id)
				get_tree().quit(1)
				return
			var kit := Kit.new()
			stage.add_child(kit.root)
			source.build(id, kit)
			var ok: bool = await _bake_growth(id) if model_group == "flora_growth" else await _bake(id, kit)
			if not ok:
				get_tree().quit(1)
				return
			kit.root.free()
	get_tree().quit()

func _angle(row: int) -> void:
	_orbit(Layout.FIRST_YAW + 360.0 * row / Layout.DIRECTIONS, Layout.PITCH)

func _orbit(azimuth: float, elevation: float) -> void:
	var yaw := deg_to_rad(azimuth)
	var pitch := deg_to_rad(elevation)
	var focus := Vector3.UP * Layout.FOCUS_HEIGHT
	camera.position = focus + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * 6.5
	camera.look_at(focus)

func _grab() -> Image:
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var pixels := viewport.get_texture().get_image()
	pixels.convert(Image.FORMAT_RGBA8)
	return pixels

func _override_meshes(root: Node, mat: Material) -> void:
	for part: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		part.material_override = mat

func _bake_pass_atlas(model: Object, mat: Material, crop_frame: Rect2i) -> Image:
	if model is Node:
		_override_meshes(model, mat)
	var atlas := Image.create(Layout.FRAME.x * Layout.POSES, Layout.FRAME.y * Layout.DIRECTIONS, false, Image.FORMAT_RGBA8)
	for row in Layout.DIRECTIONS:
		_angle(row)
		for frame in Layout.POSES:
			model.pose(float(frame) / Layout.POSES)
			var pixels := await _grab()
			var bounds := pixels.get_used_rect()
			if not crop_frame.grow(-1).encloses(bounds) or bounds.size.x < 16:
				push_error("row %d frame %d outside bake area: %s" % [row, frame, bounds])
				return null
			atlas.blit_rect(pixels, crop_frame, Vector2i(frame, row) * Layout.FRAME)
	return atlas

func _bake(id: String, kit: Object) -> bool:
	var cell := Layout.CAPTURE_SIZE
	var crop_frame := Rect2i((Vector2i(cell, cell) - Layout.FRAME) / 2, Layout.FRAME)
	viewport.size = Vector2i(cell, cell)

	# 1. Pre-lit dark-fantasy PBR composite atlas (for crisp icons / fallback).
	var lit_atlas := await _bake_pass_atlas(kit, null, crop_frame)
	if lit_atlas == null or lit_atlas.save_png(OUT + id + ".png") != OK: return false

	# 2. Dead Cells / BV1Yb421e7UY multi-pass 2D PBR sprite sheets (Albedo + Normal + ORM).
	if kit is Node:
		var albedo_atlas := await _bake_pass_atlas(kit, _mat_albedo, crop_frame)
		if albedo_atlas == null or albedo_atlas.save_png(OUT + id + "_albedo.png") != OK: return false
		var normal_atlas := await _bake_pass_atlas(kit, _mat_normal, crop_frame)
		if normal_atlas == null or normal_atlas.save_png(OUT + id + "_normal.png") != OK: return false
		var orm_atlas := await _bake_pass_atlas(kit, _mat_orm, crop_frame)
		if orm_atlas == null or orm_atlas.save_png(OUT + id + "_orm.png") != OK: return false
		_override_meshes(kit, null)

	# 3. Sun shadow projection.
	_orbit(-32.0, 43.0)
	var shadow := Image.create(Layout.FRAME.x * Layout.POSES, Layout.FRAME.y, false, Image.FORMAT_RGBA8)
	for frame in Layout.POSES:
		kit.pose(float(frame) / Layout.POSES)
		var light_view := await _grab()
		if not crop_frame.grow(-1).encloses(light_view.get_used_rect()):
			push_error("Sun projection clips " + id)
			return false
		shadow.blit_rect(light_view, crop_frame, Vector2i(Layout.FRAME.x * frame, 0))
	for y in shadow.get_height():
		for x in shadow.get_width():
			var coverage := shadow.get_pixel(x, y).a
			shadow.set_pixel(x, y, Color(1, 1, 1, coverage))
	if shadow.save_png(OUT + id + "_shadow.png") != OK: return false

	# 4. Crisp pixel-art portrait & its synchronized Albedo / Normal / ORM maps.
	viewport.size = Vector2i(176, 176)
	_angle(0)
	kit.pose(0.0)
	var portrait := await _grab()
	var crop := portrait.get_used_rect().grow(4).intersection(Rect2i(Vector2i.ZERO, portrait.get_size()))
	if portrait.get_region(crop).save_png(OUT + id + "_portrait.png") != OK: return false
	if kit is Node:
		_override_meshes(kit, _mat_albedo)
		var p_albedo := await _grab()
		if p_albedo.get_region(crop).save_png(OUT + id + "_portrait_albedo.png") != OK: return false
		_override_meshes(kit, _mat_normal)
		var p_normal := await _grab()
		if p_normal.get_region(crop).save_png(OUT + id + "_portrait_normal.png") != OK: return false
		_override_meshes(kit, _mat_orm)
		var p_orm := await _grab()
		if p_orm.get_region(crop).save_png(OUT + id + "_portrait_orm.png") != OK: return false
		_override_meshes(kit, null)

	print("BAKED PBR ", id, " ", lit_atlas.get_size(), " portrait ", crop.size)
	return true

func _bake_growth(id: String) -> bool:
	const DIRECTORY := "res://assets/growth/baked/"
	if DirAccess.make_dir_recursive_absolute(DIRECTORY) != OK: return false
	var size := Layout.CAPTURE_SIZE
	viewport.size = Vector2i(size, size)
	var crop := Rect2i((viewport.size - Layout.FRAME) / 2, Layout.FRAME)
	var strip := Image.create(Layout.FRAME.x, Layout.FRAME.y * Layout.DIRECTIONS, false, Image.FORMAT_RGBA8)
	for row in Layout.DIRECTIONS:
		_angle(row)
		var frame := await _grab()
		if not crop.grow(-1).encloses(frame.get_used_rect()) or frame.get_used_rect().size.x < 12:
			push_error("Invalid growth silhouette: %s facing %d" % [id, row])
			return false
		strip.blit_rect(frame, crop, Vector2i(0, row * Layout.FRAME.y))
	print("BAKED GROWTH ", id)
	return strip.save_png(DIRECTORY + id + ".png") == OK
