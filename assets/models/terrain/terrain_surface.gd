extends RefCounted

# Tops use a 2x2 district atlas. The independently printed side strata use one
# row per district and four geological variations per row.
# Derive relief and roughness from the same low-pass image of each atlas.
const BIOME_ROWS := ["forest", "desert", "volcano", "snow"]
const GUTTER := 2.0 / 512.0
const TOP_SPAN := 252.0 / 512.0
const SIDE_SLOT := 128.0 / 512.0
const SURFACE_FX := preload("res://assets/shaders/parcel_light.gdshader")
const EFFECTS := {"sheet_river": 0, "sheet_oasis": 1, "sheet_burnt": 2, "sheet_grass": 3, "sheet_river_low": 4,
	"sheet_sand": 5, "sheet_riverbed": 5}

# Each zero starts another print of the seamless painting. Vary the number
# of cells in a print so a distinctive stone seldom repeats in the next row.
const PAINT_EDGES := [0.0, 0.23, 0.47, 0.74, 0.0, 0.18, 0.38, 0.59, 0.81,
	0.0, 0.27, 0.51, 0.73]

static var _sides: Dictionary = {}
static var _glints: Dictionary = {}
static var _glint_seed := -1
static var _pbr_maps: Dictionary = {} # albedo_tex -> {"normal": Texture2D, "rough": Texture2D}

static func _edge(position: int) -> float:
	return PAINT_EDGES[posmod(position, PAINT_EDGES.size())]

static func atlas_rect(id: String, district: int, cell: Vector2i, seed_value: int) -> Rect2:
	var atlas_origin := Vector2(district % 2, floori(district / 2.0)) * 0.5 + Vector2.ONE * GUTTER
	var x := cell.x + posmod(seed_value, PAINT_EDGES.size())
	var y := cell.y + posmod(hash(seed_value), PAINT_EDGES.size())
	var first := Vector2(_edge(x), _edge(y))
	var last := Vector2(_edge(x + 1), _edge(y + 1))
	if last.x == 0.0: last.x = 1.0
	if last.y == 0.0: last.y = 1.0
	if id == "sheet_oasis":
		var column := posmod(hash(Vector3i(cell.x, cell.y, seed_value)), 4)
		first = Vector2(column % 2, floori(column / 2.0))
		last = Vector2.ONE - first
	return Rect2(atlas_origin + first * TOP_SPAN, (last - first) * TOP_SPAN)

static func _ensure_pbr_maps(tex: Texture2D, is_water: bool) -> Dictionary:
	if tex == null: return {}
	var key := "%d_%s" % [tex.get_instance_id(), "w" if is_water else "d"]
	if _pbr_maps.has(key): return _pbr_maps[key]
	var src: Image = tex.get_image()
	if src == null or src.is_empty():
		_pbr_maps[key] = {}
		return _pbr_maps[key]
	# Average before computing slopes. A camera move should never change a
	# painted dune into a field of glittering single-pixel normals.
	if src.is_compressed() and src.decompress() != OK:
		_pbr_maps[key] = {}
		return _pbr_maps[key]
	var w := mini(256, src.get_width())
	var h := mini(256, src.get_height())
	if w != src.get_width() or h != src.get_height():
		src.resize(w, h, Image.INTERPOLATE_TRILINEAR)
	var heights := PackedFloat32Array()
	heights.resize(w * h)
	for y in h:
		for x in w:
			heights[y * w + x] = src.get_pixel(x, y).get_luminance()
	var normal_img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var rough_img := Image.create(w, h, false, Image.FORMAT_L8)
	var strength := 0.65 if is_water else 1.45
	var half_w := w >> 1
	var half_h := h >> 1
	for y in h:
		# Clamp the height stencil to this biome's quadrant.
		var ym := y if y == half_h else maxi(y - 1, 0)
		var yp := y if y == half_h - 1 else mini(y + 1, h - 1)
		for x in w:
			var xm := x if x == half_w else maxi(x - 1, 0)
			var xp := x if x == half_w - 1 else mini(x + 1, w - 1)
			var dx := heights[y * w + xm] - heights[y * w + xp]
			var dy := heights[ym * w + x] - heights[yp * w + x]
			var n := Vector3(dx * strength, dy * strength, 1.0).normalized()
			normal_img.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
			var relief := minf(1.0, 5.0 * (absf(dx) + absf(dy)))
			var roughness := (0.56 - 0.06 * relief) if is_water else (0.88 - 0.21 * relief)
			rough_img.set_pixel(x, y, Color(roughness, roughness, roughness))
	normal_img.generate_mipmaps()
	rough_img.generate_mipmaps()
	var result := {
		"normal": ImageTexture.create_from_image(normal_img),
		"rough": ImageTexture.create_from_image(rough_img),
	}
	_pbr_maps[key] = result
	return result

static func apply(tile: MeshInstance3D, id: String, biome: String, cell: Vector2i) -> StandardMaterial3D:
	var district := maxi(BIOME_ROWS.find(biome), 0)
	var column := posmod(hash(Vector3i(cell.x, cell.y, Land.world_seed)), 4)
	var side_key := "%s/%d/%d" % [id, district, column]
	if not _sides.has(side_key):
		var side: StandardMaterial3D = tile.mesh.surface_get_material(1).duplicate()
		side.uv1_offset = Vector3(column * SIDE_SLOT + GUTTER, district * SIDE_SLOT + GUTTER, 0)
		side.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
		side.roughness = 0.82
		side.metallic = 0.06
		_sides[side_key] = side
	for face in range(1, 5):
		tile.set_surface_override_material(face, _sides[side_key])

	var rect := atlas_rect(id, district, cell, Land.world_seed)
	var offset := rect.position
	var span := rect.size
	var top: StandardMaterial3D = tile.mesh.surface_get_material(0).duplicate()
	var is_water := id in ["sheet_river", "sheet_river_low", "sheet_oasis"]
	if id in ["sheet_river", "sheet_river_low"]:
		top.detail_enabled = false
	top.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	top.uv1_offset = Vector3(offset.x, offset.y, 0)
	top.uv1_scale = Vector3(span.x, span.y, 1)
	var maps := _ensure_pbr_maps(top.albedo_texture, is_water)
	if not maps.is_empty():
		top.normal_enabled = true
		top.normal_texture = maps.normal
		top.normal_scale = 0.64 if is_water else 0.88
		top.roughness_texture = maps.rough
		top.roughness = 1.0
	else:
		top.roughness = 0.56 if is_water else 0.78
	# On the second quarter-turn the camera looks directly into the sun.
	# Keep this lobe broad. Small highlights are drawn by the reflection pass.
	top.metallic = 0.12 if is_water else (0.14 if id == "sheet_burnt" else 0.06)
	top.metallic_specular = 0.16 if is_water else 0.28
	if EFFECTS.has(id):
		if _glint_seed != Land.world_seed:
			_glints.clear()
			_glint_seed = Land.world_seed
		var key := "%s/%d" % [id, district]
		if id in ["sheet_grass", "sheet_burnt", "sheet_river_low", "sheet_oasis"]:
			key += "/%s/%s" % [offset, span]
		if not _glints.has(key):
			var glint := ShaderMaterial.new()
			glint.shader = SURFACE_FX
			glint.set_shader_parameter("family", EFFECTS[id])
			glint.set_shader_parameter("district", district)
			glint.set_shader_parameter("paint", top.albedo_texture)
			glint.set_shader_parameter("atlas_corner", offset)
			glint.set_shader_parameter("atlas_span", span)
			_glints[key] = glint
		top.next_pass = _glints[key]
	return top
