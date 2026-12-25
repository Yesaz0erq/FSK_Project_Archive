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

# Paint at a fixed texel density before generating the normal, roughness and
# mip chain. A cluster has a low, cool cast shadow, a body and a broken sunlit
# edge. Drawing into the shared atlas keeps the strokes on the rotating tiles.
const SEDGE := [
	"      4       3",
	"      43   3342",
	"  33  432 3432 ",
	"   32 332332   ",
	" 4 322 3221  33",
	" 432211221 442 ",
	"  33321123321  ",
	"   22111221   2",
	"111 1121112221 ",
	" 1111111111    ",
	"     1111      ",
]
const CLOVER := [
	"  333    44 ",
	" 34332  4332",
	"  3221 3321 ",
	"   221121   ",
	"  332112233 ",
	" 43321123332",
	"  2111  221 ",
	"   11      ",
]
const SHALE := [
	"    44444  ",
	"  44333332 ",
	" 4333333322",
	" 3333322221",
	" 2222221111",
	"  1111111  ",
]
const SHARD := [
	"  44   ",
	" 43332 ",
	"4332211",
	"221111 ",
]
# Palette order is cast shadow, turning plane, upper plane, rim.
const LEAVES := [
	["103437", "227054", "61a955", "bfdb68"],
	["373937", "747239", "adc151", "ffe486"],
	["2a2538", "656437", "a4af4f", "ffbe5f"],
	["22344f", "4c8292", "92c7bd", "e3f5e4"],
]
const CHIPS := [
	["523635", "996336", "c99555", "efce86"],
	["713332", "b55939", "df9164", "ffcb82"],
	["302039", "743940", "bc6651", "ffa563"],
	["34435e", "627999", "a1bed2", "edfcff"],
]
static var _prints := {}

static func _stamp(image: Image, corner: Vector2i, p: Vector2i, rows: Array,
		inks: Array[Color], opacity: float, mirror: int) -> void:
	for y in rows.size():
		var scanline: String = rows[y]
		for x in scanline.length():
			var ink := scanline.unicode_at(x) - 49
			if ink < 0: continue
			# Wrap the motif inside the usable 252 texels of this one biome.
			var xy := corner + Vector2i(posmod(p.x + x * mirror, 252), posmod(p.y + y, 252))
			image.set_pixelv(xy, image.get_pixelv(xy).lerp(inks[ink], opacity))

# Broken facets under the marks: a tuft sits on a raised moss pad, while the
# windward edge of an eroded lip is lighter than the seam just below it.
static func _bed(image: Image, corner: Vector2i, p: Vector2i, inks: Array[Color],
		grass: bool, mirror: int, width: int) -> void:
	for x in range(-5, width):
		var slope := (x + 4) >> 2
		var thick := mini(mini(x + 6, width - x), 6 if grass else 3)
		var h := 4 + slope + (2 if x > 8 else 0)
		for dy in range(-thick, thick):
			var xy := corner + Vector2i(posmod(p.x + x * mirror, 252), posmod(p.y + h + dy, 252))
			var face := 2 if dy < 0 else 0
			var strength := 0.27 if grass else (0.46 if dy == -1 or dy == 0 else 0.22)
			image.set_pixelv(xy, image.get_pixelv(xy).lerp(inks[face], strength))

static func brushwork(source: Texture2D, grass: bool) -> Texture2D:
	if source == null: return source
	var key := source.get_instance_id()
	if _prints.has(key): return _prints[key]
	var image := source.get_image()
	if image == null or image.is_empty(): return source
	if image.is_compressed() and image.decompress() != OK: return source
	image.resize(512, 512, Image.INTERPOLATE_TRILINEAR)
	var rng := RandomNumberGenerator.new()
	for district in BIOME_ROWS.size():
		rng.seed = 3769 + 263 * district + int(grass)
		var corner := Vector2i(district % 2, district >> 1) * 256 + Vector2i(2, 2)
		var inks: Array[Color] = []
		for color in (LEAVES[district] if grass else CHIPS[district]):
			inks.append(Color(color))
		# Group the marks on a loose lattice with gaps. Two or three strokes
		# read as one island, rather than a carpet of equally bright flecks.
		for j in 10:
			for i in 10:
				if rng.randf() < (0.19 if grass else 0.31): continue
				var p := Vector2i(i, j) * 25 + Vector2i(rng.randi_range(-10, 10), rng.randi_range(-10, 10))
				var mirror := 1 if rng.randf() < 0.55 else -1
				var opacity := rng.randf_range(0.47, 0.83)
				_bed(image, corner, p, inks, grass, mirror, rng.randi_range(12, 26))
				var broad := SEDGE if grass else SHALE
				var small := CLOVER if grass else SHARD
				_stamp(image, corner, p, broad if rng.randf() < 0.61 else small, inks, opacity, mirror)
				if rng.randf() < 0.68:
					var q := p + Vector2i(rng.randi_range(9, 16) * mirror, rng.randi_range(-6, 7))
					_stamp(image, corner, q, small, inks, opacity * 0.78, mirror)
	image.generate_mipmaps()
	var result := ImageTexture.create_from_image(image)
	_prints[key] = result
	return result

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
	if id in ["sheet_grass", "sheet_sand"]:
		top.albedo_texture = brushwork(top.albedo_texture, id == "sheet_grass")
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
