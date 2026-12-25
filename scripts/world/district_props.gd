extends Node3D
## Volumetric specimens. Each sculpt is built once, then instanced throughout
## a district with its roots on the same height field as the playable plots.

const SPECIMEN_MATERIAL := preload("res://assets/shaders/district_specimen.tres")
const PLOT_EDGE := 8.8
# Row-major slots in the painted albedo atlas.
enum Paint { BASALT, CANOPY, BELL, BARK, SANDSTONE, QUARTZ, SNOW, CEDAR,
	MAGMA, FIR, AGAVE, SALT, BRONZE, SULFUR, REED, FRUIT }
const SPECIES := {
	"forest": ["elder", "bough", "fern", "bells"],
	"desert": ["arch", "hoodoo", "agave", "salt"],
	"volcano": ["organ", "chimney", "cinder", "sulfur"],
	"snow": ["fir", "ice_spire", "juniper", "frost"],
}
static var _models: Dictionary = {}
var _st: SurfaceTool
var _sculpt := RandomNumberGenerator.new()
var _locations := RandomNumberGenerator.new()

var _clearings := PackedVector2Array()

func build(biome: String, seed_value: int, terrain: Node3D, clearings := PackedVector2Array()) -> void:
	_clearings = clearings
	var species: Array = SPECIES[biome]
	var batches := {}
	_locations.seed = hash("district flora:%s:%d" % [biome, seed_value])
	var cover := FastNoiseLite.new()
	cover.seed = _locations.randi()
	cover.frequency = 0.081
	cover.fractal_octaves = 2
	# Widely spaced mature specimens with coppices, stone gardens and low
	# groundcover rooted in the clearings nearer the camera.
	for z in range(-11, 12):
		for x in range(-11, 12):
			var p := Vector2(x, z) * 4.3 + Vector2(_locations.randf_range(-1.85, 1.85), _locations.randf_range(-1.85, 1.85))
			var clearance := maxf(absf(p.x), absf(p.y)) - PLOT_EDGE
			if clearance < 0.70: continue
			var patch := cover.get_noise_2dv(p)
			if _locations.randf() > clampf(0.66 + patch * 0.70, 0.22, 0.93): continue
			var small := clearance < 3.8 or _locations.randf() < 0.22 - patch * 0.24
			var kind: String = species[_locations.randi_range(2, 3) if small else (1 if _locations.randf() < 0.30 else 0)]
			if biome == "desert" and not small:
				var erosion := _locations.randf()
				kind = "arch" if erosion < 0.085 else ("hoodoo" if erosion < 0.42 else "yardang")
			_place(batches, terrain, kind, p, _locations.randf_range(0.70, 1.35))
			if clearance < 16.0 or patch > 0.2:
				for j in _locations.randi_range(1, 3):
					var q := p + Vector2.from_angle(_locations.randf() * TAU) * _locations.randf_range(1.1, 2.8)
					_place(batches, terrain, species[_locations.randi_range(2, 3)], q, _locations.randf_range(0.57, 1.17))
	# Smaller tufts follow the fringe with a jittered spacing; patch noise
	# leaves openings at every angle instead of enclosing the board in a hedge.
	for z in range(-7, 8):
		for x in range(-7, 8):
			var q := Vector2(x, z) * 1.95 + Vector2(_locations.randf_range(-0.73, 0.73), _locations.randf_range(-0.73, 0.73))
			var edge := maxf(absf(q.x), absf(q.y)) - PLOT_EDGE
			if edge < 0.65 or edge > 4.7: continue
			if _locations.randf() > 0.48 + cover.get_noise_2dv(q) * 0.68: continue
			_place(batches, terrain, species[_locations.randi_range(2, 3)], q, _locations.randf_range(0.52, 0.95))
	_sow_margin(biome, terrain, batches, seed_value)
	for key: String in batches:
		var transforms: Array = batches[key]
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = _models[key]
		batch.instance_count = transforms.size()
		for i in transforms.size(): batch.set_instance_transform(i, transforms[i])
		var node := MultiMeshInstance3D.new()
		node.name = key
		node.multimesh = batch
		add_child(node)

# Loose groups along the banks and the untended land. The last pass uses a
# separate sequence so additional ground cover never relocates a mature tree.
func _sow_margin(biome: String, terrain: Node3D, batches: Dictionary, seed_value: int) -> void:
	_locations.seed = hash([biome, seed_value, "undergrowth"])
	var cover: String = {"forest": "sorrel", "desert": "straw", "volcano": "slag", "snow": "heather"}[biome]
	for side in 4:
		for group in 18:
			var out := _locations.randf_range(1.0, 7.1)
			var p := Vector2(PLOT_EDGE + out, _locations.randf_range(-11.7, 11.7)).rotated(side * PI * 0.5)
			for i in _locations.randi_range(2, 5):
				var offset := Vector2.from_angle(i * 2.4) * sqrt(float(i)) * 0.55
				_place(batches, terrain, cover, p + offset, _locations.randf_range(0.58, 1.16))
	for side in [-1.0, 1.0]:
		for arm in [-1.0, 1.0]:
			for i in 12:
				var z: float = arm * (PLOT_EDGE + 1.8 + i * 0.95)
				var span: Vector2 = terrain.river_span_at(z)
				var x: float = (span.x if side < 0.0 else span.y) + side * _locations.randf_range(0.36, 0.88)
				var point: Vector3 = terrain.to_global(Vector3(x, 0.0, z))
				if _locations.randf() < 0.58:
					_place(batches, terrain, "rush" if biome in ["forest", "desert"] else cover,
						Vector2(point.x, point.z), _locations.randf_range(0.71, 1.14))

func _place(batches: Dictionary, terrain: Node3D, kind: String, p: Vector2, size: float) -> void:
	var clearance := maxf(absf(p.x), absf(p.y)) - PLOT_EDGE
	if clearance < 0.62 or terrain.is_channel_at(p.x, p.y): return
	if terrain.is_crossing_at(p.x, p.y): return
	var y: float = terrain.height_at(p.x, p.y)
	var key := "%s_%d" % [kind, _locations.randi_range(0, 2)]
	if not _models.has(key): _models[key] = _model(kind, key)
	var bounds: AABB = _models[key].get_aabb()
	var extent := maxf(bounds.size.x, bounds.size.z) * 0.57
	# A 33-degree orthographic sightline must still clear the nearest plot
	# when a specimen is between the camera and the board.
	size = minf(size, (clearance - 0.18) / maxf(0.2, extent))
	size = minf(size, (clearance * 0.57 + 0.48 - maxf(0.0, y)) / maxf(0.2, bounds.end.y + extent * 0.43))
	if size < 0.28: return
	var basis := Basis(Vector3.UP, _locations.randf() * TAU).scaled(Vector3.ONE * size)
	# Do this after choosing the rotation to preserve seeded placement elsewhere.
	for clearing: Vector2 in _clearings:
		if p.distance_to(clearing) < 1.35 + extent * size: return
	if not batches.has(key): batches[key] = []
	batches[key].append(Transform3D(basis, Vector3(p.x, y - 0.05 * size, p.y)))

func _model(kind: String, key: String) -> ArrayMesh:
	_sculpt.seed = hash("district sculpture/" + key)
	_st = SurfaceTool.new()
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	match kind:
		"矮草丛", "矮灌木", "life", "ember", "life_yield_herb", "life_power_fern", "life_crown_tree", "ember_yield_gravel", "ember_power_crystal", "ember_core_vein":
			_plot_specimen(kind)
		"sorrel", "straw", "slag", "heather", "rush": _ground_cover(kind)
		"elder": _elder()
		"bough": _bough()
		"fern": _fern()
		"bells": _bells()
		"arch": _arch()
		"hoodoo": _hoodoo()
		"yardang": _yardang()
		"agave": _agave()
		"salt": _salt()
		"organ": _organ()
		"chimney": _chimney()
		"cinder": _cinder()
		"sulfur": _sulfur()
		"fir": _fir()
		"ice_spire": _ice_spire()
		"juniper": _juniper()
		"frost": _frost()
	_st.set_material(SPECIMEN_MATERIAL)
	_st.index()
	return _st.commit()

# The triangular facets have independent normals and share a pigment within
# each cut. Godot treats clockwise vertices as front-facing.
func _face(a: Vector3, b: Vector3, c: Vector3, color: Color, tissue: float, sway: float) -> void:
	var normal := (c - a).cross(b - a)
	if normal.length_squared() < 0.00000008: return
	normal = normal.normalized()
	for vertex: Vector3 in [a, b, c]:
		_st.set_normal(normal)
		_st.set_color(color)
		_st.set_uv2(Vector2(tissue, sway))
		_st.add_vertex(vertex)

func _rim(phase: float, n: int, rough: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in n:
		var a := phase + TAU * i / n + _sculpt.randf_range(-0.18, 0.18) * TAU / n
		points.append(Vector2(cos(a), sin(a)) * _sculpt.randf_range(1.0 - rough, 1.0 + rough))
	return points

func _v(ring: PackedVector2Array, i: int, point: Vector3, radius: Vector2, axis: Basis) -> Vector3:
	var p := ring[i] * radius
	return point + axis * Vector3(p.x, 0, p.y)

# A closed, tapered solid between arbitrary joints. Curved trunks, roots and
# crystal bodies follow axes in 3D; the same cross-section is reused along
# adjacent strata to keep layered rock flush.
func _band(a: Vector3, b: Vector3, lower: Vector2, upper: Vector2, ring: PackedVector2Array, axis: Basis, base: Color, cap: Color, tissue := 0.0, sway := 0.0, lid := true) -> void:
	for k in ring.size():
		var j := (k + 1) % ring.size()
		var p := _v(ring, k, a, lower, axis)
		var q := _v(ring, j, a, lower, axis)
		var r := _v(ring, j, b, upper, axis)
		var s := _v(ring, k, b, upper, axis)
		var color := base.darkened(_sculpt.randf_range(0.0, 0.105))
		_face(p, q, r, color, tissue, sway)
		_face(p, r, s, color, tissue, sway)
		_face(a, q, p, base.darkened(0.17), tissue, sway)
		if lid: _face(b, s, r, cap.darkened(_sculpt.randf_range(0.0, 0.06)), tissue, sway)

func _stick(a: Vector3, b: Vector3, r1: float, r2: float, color: Color, n := 6, tissue := 3.0, sway := 0.0) -> void:
	var axis := Basis(Quaternion(Vector3.UP, (b - a).normalized()))
	_band(a, b, Vector2.ONE * r1, Vector2.ONE * r2, _rim(_sculpt.randf() * TAU, n, 0.05), axis, color, color.lightened(0.10), tissue, sway)

func _radial(angle: float, radius: float, y: float) -> Vector3:
	return Vector3(cos(angle) * radius, y, sin(angle) * radius)

func _leaf(start: Vector3, angle: float, reach: float, rise: float, width: float, color: Color, curl := 0.2, paint := Paint.CANOPY) -> void:
	var along := _radial(angle, 1.0, 0)
	var across := along.cross(Vector3.UP) * width
	var shoulder := start + along * reach * 0.48 + Vector3.UP * rise * 0.80
	var tip := start + along * reach + Vector3.UP * (rise - curl)
	var keel := shoulder + Vector3.UP * width * 0.78
	var back := shoulder - Vector3.UP * width * 0.16
	var l := shoulder - across
	var r := shoulder + across
	for data: Array in [[start, keel, l], [keel, tip, l], [start, r, keel], [keel, r, tip], [start, l, back], [back, l, tip], [start, back, r], [back, tip, r]]:
		var a: Vector3 = data[0]
		var b: Vector3 = data[1]
		var c: Vector3 = data[2]
		var mid := (a + b + c) / 3.0 - shoulder
		var face_color := color if mid.dot(across) < 0.0 else color.darkened(0.18)
		_face(a, c, b, face_color, paint, 0.75)

func _crown(center: Vector3, radius: float, height: float, base: Color, top: Color, paint := Paint.CANOPY) -> void:
	# Each leaf fan has a long hanging tip and a sheltered notch. Its upper
	# fold and dropped outer edge read separately even at board zoom.
	var lobes := 7 if radius > .65 else 4
	var phase := _sculpt.randf() * TAU
	var rim := PackedVector3Array()
	var shoulder := PackedVector3Array()
	var apex := center + Vector3(-.12*radius,.53*height,.09*radius)
	var root := center - Vector3.UP*.37*height
	for lobe in lobes:
		var angle := phase + TAU*lobe/lobes
		var reach := _sculpt.randf_range(.82,1.13)*radius
		var drop := _sculpt.randf_range(.16,.32)*height
		for point in 3:
			var a: float = angle + TAU/lobes*[0.0,.33,.62][point]
			var contour: float = reach * [0.68,.96,1.04][point]
			var edge_y: float = height*[.15,.02,0.0][point] - (drop if point == 2 else 0.)
			rim.append(center + _radial(a,contour,edge_y))
			shoulder.append(center + _radial(a-.07,contour*.59,height*(.30 if point == 0 else .40)))
	for i in rim.size():
		var k := (i+1)%rim.size()
		var crease := base.darkened(.20) if i%3 == 2 else base
		_face(root,rim[k],rim[i],base.darkened(.22),paint,.43)
		_face(rim[i],rim[k],shoulder[k],crease,paint,.65)
		_face(rim[i],shoulder[k],shoulder[i],crease,paint,.65)
		_face(apex,shoulder[i],shoulder[k],top,paint,.61)

# A mass of leaves is sculpted as a scalloped shelf. Its ragged skirt,
# rounded shoulder and sunlit lid carry separate colours. The offset crest
# lets adjacent crowns interlock instead of radiating from a single spike.
func _leaf_bank(center: Vector3, radius: float, high: float, body: Color, light: Color) -> void:
	var count := 14 if radius > 1.0 else 10
	var phase := _sculpt.randf() * TAU
	var under := center - Vector3.UP * high * 0.48
	var crest := center + _radial(phase, radius * 0.24, high * 0.64)
	var lip := PackedVector3Array()
	var ridge := PackedVector3Array()
	for i in count:
		var angle := phase + i * TAU / count
		var lobe := _sculpt.randf_range(0.88, 1.13)
		var drop := _sculpt.randf_range(-0.25, -0.04) if i % 2 == 0 else 0.06
		var reach := radius * lobe * (1.0 if i % 2 == 0 else 0.78)
		lip.append(center + _radial(angle, reach, high * drop))
		ridge.append(center + _radial(angle + 0.08, reach * 0.74, high * _sculpt.randf_range(0.29, 0.50)))
	var shade := body.lerp(Color("123050"), 0.62)
	for i in count:
		var j := (i + 1) % count
		var fold := body if i % 2 == 0 else body.lerp(light, 0.29)
		_face(under, lip[j], lip[i], shade, Paint.CANOPY, 0.53)
		_face(lip[i], lip[j], ridge[j], fold, Paint.CANOPY, 0.53)
		_face(lip[i], ridge[j], ridge[i], fold, Paint.CANOPY, 0.53)
		_face(crest, ridge[i], ridge[j], light, Paint.CANOPY, 0.53)
		# Offset the leaf sprays from the radial seams and break up the skyline.
		if i % 2 == 0:
			var side := phase + i * TAU / count
			var bud := ridge[i].lerp(lip[i], 0.38)
			_leaf(bud, side + 0.58, radius * 0.49, high * 0.12, radius * 0.145, fold, high * 0.49)
			if i % 4 == 0:
				_leaf(ridge[i], side - 0.83, radius * 0.39, high * 0.28, radius * 0.10, light, high * 0.14)

func _elder() -> void:
	var bark := Color("804847")
	var elbow := Vector3(0.29, 1.86, -0.22)
	var fork := Vector3(-0.27, 3.25, 0.29)
	_stick(Vector3.DOWN * 0.26, elbow, 0.65, 0.45, bark, 8)
	_stick(elbow, fork, 0.47, 0.28, bark, 7)
	for i in 6:
		var angle := i * TAU / 6.0 + _sculpt.randf_range(-0.25, 0.25)
		var foot := _radial(angle, 1.52, -0.14)
		var knuckle := _radial(angle + 0.13, 0.74, 0.42)
		_stick(foot, knuckle, 0.09, 0.28, bark, 5)
		_stick(knuckle, elbow + _radial(angle, 0.30, -0.29), 0.30, 0.14, bark.lightened(0.09), 5)
		if i % 2 == 0:
			_leaf_bank(knuckle, 0.45, 0.34, Color("286457"), Color("a7b461"))
	var moss := Color("309682").lerp(Color("71a554"), _sculpt.randf())
	var spring := moss.lerp(Color("d3d868"), 0.48)
	var phase := _sculpt.randf() * TAU
	for i in 6:
		var a := phase + i * TAU / 6.0 + _sculpt.randf_range(-0.25, 0.25)
		var height := -0.51 + 0.71 * (i % 3)
		var perch := fork + _radial(a, _sculpt.randf_range(1.16, 1.80), height)
		var tip := perch + _radial(a + 0.38, 0.73, _sculpt.randf_range(0.62, 0.95))
		_stick(fork - Vector3.UP * 0.84, perch, 0.27, 0.17, bark)
		_stick(perch, tip, 0.18, 0.09, bark)
		var foliage := Color("175e64").lerp(moss, 0.23 * (i % 3))
		var sun := moss.lerp(spring, 0.33 * (i % 3))
		_leaf_bank(tip, _sculpt.randf_range(1.14, 1.62), 1.06, foliage, sun)
		_leaf_bank(tip + _radial(a + 0.79, 0.95, -0.42), 0.83, 0.80, Color("17505b"), foliage)
		if i % 2 == 0:
			_leaf_bank(tip + _radial(a - 1.7, 0.45, 0.46), 0.87, 0.72, moss, spring)
		# Hanging catkins are grouped at the crooks rather than scattered.
		for j in 2:
			var side := a + 0.3 + j * 0.44
			var vine := tip + _radial(side, 0.92, -0.06)
			var end := vine + _radial(side, 0.16, -_sculpt.randf_range(0.78, 1.54))
			_stick(end, vine, 0.024, 0.068, Color("397661"), 4, Paint.CANOPY, 0.58)
			for k in 3:
				var sign_x := -1.0 if k % 2 else 1.0
				_leaf(vine.lerp(end, 0.23 + 0.23 * k), side + sign_x * 1.09, 0.34 - k * 0.06, -0.08, 0.11, moss, 0.25)
			if j == 0 and i % 2 == 0:
				_crystal(end, 0.24, 0.115, Vector3.ZERO, Color("d16b50"), Color("ffcb6c"), Paint.FRUIT)
	_leaf_bank(fork + Vector3.UP * 1.50, 1.98, 1.36, Color("28765a"), spring)
	_leaf_bank(fork + Vector3(0.58, 2.13, 0.27), 1.13, 0.85, moss, spring)

func _bough() -> void:
	var bark := Color("6d5551")
	var foot := Vector3(-1.5, 0.08, -0.24)
	var knee := Vector3(0.16, 0.49, 0.22)
	_stick(foot, knee, 0.51, 0.41, bark, 8)
	_stick(knee, Vector3(1.65, 0.25, 0.42), 0.40, 0.20, bark)
	_stick(knee, Vector3(0.68, 1.23, 0.11), 0.17, 0.08, bark)
	for i in 5:
		var p := foot.lerp(knee, i / 5.0) + Vector3(0, 0.38, 0.12)
		_leaf_bank(p, 0.43, 0.38, Color("267164"), Color("b5ce5c"))
	_bells(knee + Vector3(0.18, -0.35, -0.24))

func _fern() -> void:
	# Alternating paired pinnae share a continuous arch. Wide tips survive
	# the distant view, with more finely divided leaves on the tall stems.
	for j in 9:
		var angle := j * TAU / 9.0
		var p := _radial(angle, 0.08, -0.03)
		var reach := _sculpt.randf_range(0.59, 0.98)
		var rise := _sculpt.randf_range(0.35, 0.63)
		var tint := Color("268173").lerp(Color("aed652"), rise * 1.4 - 0.31)
		var knee := p + _radial(angle, reach * 0.51, rise)
		var end := p + _radial(angle, reach, rise - 0.14)
		_stick(p, knee, 0.039, 0.024, Color("539156"), 4, Paint.CANOPY, 0.75)
		_leaf(knee, angle, reach * 0.58, 0.10, 0.12, tint, 0.25)
		for k in 4:
			var joint := p.lerp(knee, 0.41 + k * 0.27) if k < 3 else knee.lerp(end, 0.32)
			var green := Color("117268").lerp(tint, 0.24 + 0.24 * k)
			for direction in [-1.0, 1.0]:
				_leaf(joint, angle + direction * (1.18 - 0.10 * k), 0.37 - k * 0.043, 0.14, 0.103 - 0.009 * k, green, 0.10)

func _bells(base := Vector3.ZERO) -> void:
	# Bellflowers open in a five-point star around a warm pollen heart.
	var phase := _sculpt.randf() * TAU
	for i in 11:
		var a := phase + i * 2.4
		var leaf_color := Color("17505d").lerp(Color("40ac81"), (i % 3) * 0.42)
		_leaf(base, a, _sculpt.randf_range(0.44, 0.76), 0.24 + (i % 3) * 0.10, 0.14, leaf_color, 0.13)
	for i in 4:
		var angle := phase + 2.4 * i
		var p := base + _radial(angle, 0.12 * i, -0.03)
		var q := p + _radial(angle, 0.18, 0.83 - 0.11 * i + _sculpt.randf_range(-0.06, 0.06))
		_stick(p, q, 0.042, 0.025, Color("66b08d"), 4, Paint.CANOPY, 0.75)
		_leaf(p.lerp(q, 0.41), angle + 1.73, 0.26, 0.15, 0.11, Color("429f88"), 0.05)
		for j in 5:
			var a := angle + j * TAU / 5.0
			var petal := Color("64d9d9") if j % 2 == 0 else Color("b4f6d7")
			_leaf(q, a, 0.245 - i * 0.027, 0.14, 0.096 - i * 0.011, petal, 0.08, Paint.BELL)
		_stick(q, q + Vector3.UP * 0.17, 0.054, 0.074, Color("ffd576"), 5, Paint.FRUIT, 0.75)

func _sandstone(center: Vector3, width: Vector2, height: float, breadth: Array, tones: Array, drift: Vector2, paint := Paint.SANDSTONE) -> void:
	var ring := _rim(_sculpt.randf() * TAU, 9, 0.15)
	var previous := center
	for i in range(1, breadth.size()):
		var f := float(i) / (breadth.size() - 1)
		var top := center + Vector3(drift.x * f, f * height, drift.y * f)
		var color: Color = tones[(i - 1) % tones.size()]
		_band(previous, top, width * float(breadth[i - 1]), width * float(breadth[i]), ring, Basis.IDENTITY, color, color.lightened(0.16), paint)
		previous = top

func _hoodoo() -> void:
	var faces := [Color("8c6375"), Color("b27c79"), Color("d69c88"), Color("926675"), Color("cb9a86"), Color("e8bd99")]
	_sandstone(Vector3(0, -0.2, 0), Vector2(1.05, 0.78), 4.55, [1.10, 0.76, 0.62, 0.67, 0.53, 1.01, 0.82], faces, Vector2(-0.27, 0.16))
	_sandstone(Vector3(0.99, -0.15, 0.33), Vector2(0.69, 0.56), 2.82, [1.1, 0.68, 0.58, 0.53, 1.0, 0.72], faces, Vector2(0.09, -0.15))

func _yardang() -> void:
	# Low elongated ridges predominate. Taller pillars and hollow arches
	# stand out against this irregular field of wind-worn sandstone.
	var faces := [Color("a07279"), Color("cb8e7f"), Color("d6ab8e"), Color("e7c19e")]
	for i in 3:
		var h := _sculpt.randf_range(0.78, 1.55) * (1.0 - i * 0.15)
		var foot := Vector3(i * 0.43, -0.16, i * 0.60)
		var width := Vector2(_sculpt.randf_range(1.2, 1.85) - i * 0.17, 0.45)
		_sandstone(foot, width, h, [1.0, 0.88, 0.71, 0.73, 0.42], faces, Vector2(-0.68, -0.16))

func _arch() -> void:
	# Two windcut buttresses and a striated lintel enclose a true opening.
	var tones := [Color("81586f"), Color("b97b7d"), Color("d89a83"), Color("ae747b"), Color("d5a089"), Color("e6bc93")]
	var y := _sculpt.randf_range(2.5, 3.1)
	_sandstone(Vector3(-1.66, -0.22, 0), Vector2(1.35, 0.82), y + 0.6, [1.20, 0.74, 0.69, 0.64, 0.74, 0.83], tones, Vector2(0.35, 0))
	_sandstone(Vector3(1.59, -0.22, 0.1), Vector2(1.06, 0.91), y + 0.61, [1.14, 0.89, 0.72, 0.66, 0.69, 0.74], tones, Vector2(-0.30, -0.05))
	_sandstone(Vector3(-0.15, y + 0.03, 0), Vector2(2.32, 0.80), 0.78, [0.71, 1.0, 0.89, 0.71], [tones[2], tones[3], tones[5]], Vector2(-0.26, -0.08))
	_sandstone(Vector3(-1.84, -0.19, 0.80), Vector2(1.0, 0.87), 1.0, [1.0, 0.87, 0.63], tones, Vector2(0.2, 0))

func _agave() -> void:
	for j in 3:
		for k in 8 - j:
			var a := (k + j * 0.47) * TAU / (8 - j)
			var reach := (0.90 - 0.22 * j) * _sculpt.randf_range(0.82, 1.14)
			var color := Color("26858c").lerp(Color("d7dc7e"), j * 0.41)
			_leaf(Vector3.UP * j * 0.052, a, reach, 0.37 + j * 0.20, 0.184 - j * 0.029, color, 0.13, Paint.AGAVE)
	var sprig := Vector3(0.12, _sculpt.randf_range(1.16, 1.51), -0.08)
	_stick(Vector3.ZERO, sprig, 0.042, 0.026, Color("927e66"), 4)
	for j in 6:
		var bud := sprig * (0.73 + j * 0.044)
		_leaf(bud, j * 2.39, 0.18, 0.19, 0.087, Color("ff8451") if j < 3 else Color("ffda67"), 0.05, Paint.FRUIT)

func _salt() -> void:
	for i in 6:
		var p := _radial(_sculpt.randf() * TAU, _sculpt.randf_range(0.05, 0.57), -0.09)
		var h := _sculpt.randf_range(0.14, 0.43)
		_sandstone(p, Vector2(h * 0.81, h), h, [0.94, 0.88, 0.63], [Color("a594a2"), Color("e1c6c4")], Vector2(0.06, -0.03), Paint.SALT)

func _basalt(point: Vector3, radius: float, h: float, top: Color, hot := false, mineral := Paint.BASALT) -> void:
	var ring := _rim(0.19, 6, 0.07)
	var base := point - Vector3.UP * 0.17
	var middle := point + Vector3(0.075, h * 0.62, -0.02)
	var neck := middle + Vector3(0, 0.055 + 0.023 * h, 0)
	_band(base, middle, Vector2.ONE * radius * 1.09, Vector2.ONE * radius, ring, Basis.IDENTITY, Color("3f354b"), top, mineral)
	var seam := Color("fa8847") if hot else Color("635366")
	_band(middle, neck, Vector2.ONE * radius, Vector2.ONE * radius * 0.97, ring, Basis.IDENTITY, seam, seam, Paint.MAGMA if hot else mineral)
	_band(neck, point + Vector3(0.14, h, -0.06), Vector2.ONE * radius * 0.97, Vector2.ONE * radius * 0.87, ring, Basis.IDENTITY, Color("554763"), top, mineral)

func _organ() -> void:
	for k in 9:
		var a := k * TAU / 9.0
		var p := _radial(a, 0.94, 0)
		var h := 2.5 + 1.5 * cos(a + 0.75) + _sculpt.randf_range(-0.35, 0.45)
		_basalt(p, 0.48, h, Color("927a97"), k % 4 == 0)
	_basalt(Vector3(0, 0, -0.1), 0.72, 4.50, Color("92819b"), true)
	_basalt(Vector3(0.26, 0, 1.55), 0.42, 1.17, Color("917e93"))

func _chimney() -> void:
	var ring := _rim(0.21, 8, 0.18)
	var r := Vector2(1.30, 1.15)
	var middle := Vector3(-0.24, 1.75, 0.05)
	var top := Vector3(-0.35, 2.62, 0.09)
	_band(Vector3.DOWN * 0.26, middle, r * 1.12, r * 0.69, ring, Basis.IDENTITY, Color("553b50"), Color("b26867"), 0, 0, false)
	_band(middle, top, r * 0.69, r * 0.80, ring, Basis.IDENTITY, Color("765064"), Color("9a6468"), 0, 0, false)
	# Rim and recessed incandescent core are built into the caldera itself.
	for k in ring.size():
		var j := (k + 1) % ring.size()
		var lip := _v(ring, k, top, r * 0.8, Basis.IDENTITY)
		var far_lip := _v(ring, j, top, r * 0.8, Basis.IDENTITY)
		var rim := _v(ring, k, top + Vector3.UP * 0.06, r * 0.66, Basis.IDENTITY)
		var far_rim := _v(ring, j, top + Vector3.UP * 0.06, r * 0.66, Basis.IDENTITY)
		var pit := _v(ring, k, top - Vector3.UP * 0.29, r * 0.57, Basis.IDENTITY)
		var far_pit := _v(ring, j, top - Vector3.UP * 0.29, r * 0.57, Basis.IDENTITY)
		_face(lip, far_lip, far_rim, Color("b67574"), 0, 0)
		_face(lip, far_rim, rim, Color("bb7f76"), 0, 0)
		_face(rim, far_rim, far_pit, Color("e47754"), Paint.MAGMA, 0)
		_face(rim, far_pit, pit, Color("ba5854"), Paint.MAGMA, 0)
		_face(top - Vector3.UP * 0.34, pit, far_pit, Color("ffae56"), Paint.MAGMA, 0)

func _crystal(point: Vector3, h: float, radius: float, lean: Vector3, base: Color, lit: Color, tissue := 5.0) -> void:
	var axis := Basis(Quaternion(Vector3.UP, (Vector3.UP * h + lean).normalized()))
	var ring := _rim(0.19, 5, 0.12)
	var bottom := point - Vector3.UP * 0.12
	var shoulder := point + axis * Vector3.UP * h * 0.72
	var tip := point + axis * Vector3(h * 0.032, h, h * 0.028)
	_band(bottom, shoulder, Vector2.ONE * radius * 0.73, Vector2.ONE * radius, ring, axis, base, lit, tissue, 0, false)
	_band(shoulder, tip, Vector2.ONE * radius, Vector2.ONE * radius * 0.028, ring, axis, lit, lit, tissue)

func _cinder() -> void:
	for k in 5:
		var p := _radial(k * 2.4, sqrt(float(k)) * 0.24, 0)
		var h := _sculpt.randf_range(0.24, 0.84)
		_crystal(p, h, h * 0.29, p * 0.67, Color("684451"), Color("eb8260"), Paint.MAGMA if k == 1 else Paint.BASALT)

func _sulfur() -> void:
	for k in 6:
		var p := _radial(k * 2.4, sqrt(float(k)) * 0.24, 0)
		_basalt(p, _sculpt.randf_range(0.19, 0.39), _sculpt.randf_range(0.19, 0.51), Color("ae9869"), k == 1, Paint.SULFUR)

func _fir() -> void:
	var h := _sculpt.randf_range(4.5, 6.6)
	var r := h * _sculpt.randf_range(0.17, 0.24)
	var bark := Color("6b5c67")
	_stick(Vector3.DOWN * 0.21, Vector3.UP * h * 0.91, r * 0.18, 0.035, bark, 8)
	for tier in 6:
		var height := 0.9 + (h - 1.05) * tier / 6.0
		var width := r * (1.0 - tier * 0.131)
		var ring := _rim(tier * 0.82, 9, 0.21)
		var layers := [Color("224954"), Color("33636a"), Color("5b8691"), Color("bbd0dd"), Color("dfedec")]
		for k in ring.size():
			var j := (k + 1) % ring.size()
			var spine := _v(ring, k, Vector3.UP * (height + 0.12), Vector2.ONE * width * 0.30, Basis.IDENTITY)
			var apex := Vector3(0.04, height + width * 0.83, -0.02)
			var tip := _v(ring, k, Vector3.UP * (height - 0.18 + _sculpt.randf_range(-0.07, 0.05)), Vector2.ONE * width, Basis.IDENTITY)
			var next := _v(ring, j, Vector3.UP * height, Vector2.ONE * width * 0.81, Basis.IDENTITY)
			var tip_next := tip.lerp(next, 0.36) - Vector3.UP * 0.09
			if tier < 5 and k % 2 == 0:
				var a := atan2(tip.z, tip.x)
				_leaf(tip.lerp(apex, 0.25), a - 0.43, width * 0.61, -0.18, width * 0.17, Color("3b9395"), 0.33, Paint.FIR)
				_leaf(tip.lerp(apex, 0.32), a + 0.16, width * 0.57, 0.02, width * 0.19, Color("aacbd7"), 0.26, Paint.SNOW)
			var cut := tip.lerp(apex, _sculpt.randf_range(0.22, 0.42))
			var cut_next := next.lerp(apex, _sculpt.randf_range(0.25, 0.49))
			_face(spine, tip_next, tip, layers[0], Paint.FIR, 0.47)
			_face(spine, next, tip_next, layers[0], Paint.FIR, 0.47)
			_face(tip, tip_next, cut, layers[1], Paint.FIR, 0.52)
			_face(tip_next, next, cut_next, layers[2], Paint.FIR, 0.52)
			_face(tip_next, cut_next, cut, layers[1], Paint.FIR, 0.52)
			_face(cut, cut_next, apex, layers[3] if k % 3 == 0 else layers[4], 6, 0.59)
	_crystal(Vector3.UP * h * 0.90, h * 0.105, 0.10, Vector3.ZERO, Color("86a6ae"), Color("d8edeb"))

func _ice_spire() -> void:
	for k in 7:
		var p := _radial(k * 2.4, sqrt(float(k)) * 0.39, 0)
		var h := 4.25 / (1.0 + 0.24 * k) * _sculpt.randf_range(0.87, 1.15)
		_crystal(p, h, 0.24 + h * 0.086, p * 0.75, Color("4b99ad"), Color("b9e4ec"))

func _juniper() -> void:
	for k in 6:
		var p := _radial(k * 2.4, sqrt(float(k)) * 0.19, 0.15)
		_crown(p, _sculpt.randf_range(0.25, 0.49), _sculpt.randf_range(0.26, 0.47), Color("347580"), Color("cad8da"), Paint.FIR if k%3 else Paint.SNOW)
		if k % 2 == 0:
			_crystal(p + Vector3.UP * 0.24, 0.12, 0.091, Vector3.ZERO, Color("b34e51"), Color("f79754"), Paint.FRUIT)

func _frost() -> void:
	for k in 7:
		var p := _radial(k * 2.4, sqrt(float(k)) * 0.16, 0)
		var h := _sculpt.randf_range(0.20, 0.71)
		_crystal(p, h, 0.09 + h * 0.13, p * 0.55, Color("77b7c7"), Color("d3f2f4"))

# Narrow seed heads catch the light above low clusters. The same instanced
# geometry carries broken slate shelves in the volcanic and alpine districts.
func _ground_cover(kind: String) -> void:
	var phase := _sculpt.randf() * TAU
	var stone := Color("645a68") if kind == "slag" else Color("697d91")
	if kind in ["slag", "heather"]:
		for i in 3:
			var foot := _radial(i * 2.1, i * 0.18, -0.14)
			var mass := 1.0 - i * 0.29
			var tip := foot + Vector3.UP * (0.46 * mass)
			var rock := Vector2(0.40, 0.24) * mass
			var rim := _rim(phase, 6, 0.18)
			var cap := Color("ff9249") if kind == "slag" else Color("bddfe9")
			_band(foot, tip, rock, rock * 0.74, rim, Basis.IDENTITY, stone, cap, Paint.BASALT)
			_band(tip, tip + Vector3.UP * 0.055, rock * 0.74, rock * 0.53, rim,
				Basis.IDENTITY, stone, cap, Paint.MAGMA if kind == "slag" else Paint.SNOW)
		if kind == "slag": return
	var dry := kind == "straw"
	var tall := kind == "rush"
	var cold := kind == "heather"
	var low := Color("b4563b") if dry else (Color("225776") if cold else Color("1f7667"))
	var high := Color("ffc467") if dry else (Color("83c6cf") if cold else Color("bad455"))
	for i in 9:
		var a := phase + i * 2.4
		var origin := _radial(a, _sculpt.randf_range(0.02, 0.16), -0.04)
		var reach := _sculpt.randf_range(0.18, 0.42)
		var lift := _sculpt.randf_range(0.13, 0.39)
		var width := 0.084 if dry or tall else 0.13
		if tall: lift *= 1.90
		_blade(origin, a, reach, lift, width, low, low.lerp(high, i * 0.125), 0.052)
	if not tall and _sculpt.randf() < 0.52: return
	for j in (3 if tall else 2):
		var a := phase + j * 2.46
		var stem := _radial(a, 0.11, 0.0)
		var tip := _radial(a, 0.23 + j * 0.063, (0.99 if tall else 0.57) - 0.12 * j)
		_stick(stem, tip, 0.033, 0.025, low, 4, Paint.REED, 0.55)
		var bud := Color("fb9d3e") if not cold else Color("ed5d78")
		_stick(tip, tip + _radial(a, 0.053, 0.23 if tall else 0.092), 0.08, 0.049, bud, 5, Paint.FRUIT, 0.57)
		if not tall:
			for petal in 4:
				var lip := tip + _radial(a + petal * PI * 0.5, 0.12, 0.055)
				_stick(tip, lip, 0.031, 0.065, Color("ffdd85"), 4, Paint.FRUIT, 0.57)

# Crops keep their species model. Wild plants share seven seeded silhouettes.
func plot_mesh(kind: String, variety: int = 0) -> ArrayMesh:
	var key := kind if variety == 0 else "%s_%d" % [kind, variety]
	if not _models.has(key): _models[key] = _model(kind, key)
	return _models[key]

# The painted fold is part of the mesh. A wide shoulder and an offset ridge
# leave two readable colour planes even when the entire blade is six pixels.
func _blade(root: Vector3, a: float, reach: float, lift: float, width: float, base: Color, sun: Color, arch: float) -> void:
	var direction := _radial(a, 1.0, 0.0)
	var side := direction.cross(Vector3.UP) * width
	var axis := direction * reach + Vector3.UP * lift
	var tip := root + axis + side * 0.17
	var mid := root + axis * 0.52 + Vector3.UP * arch
	var left := mid - side
	var right := mid + side + axis * 0.08
	var ridge := mid + side * 0.12 + Vector3.UP * width * 0.58
	var under := mid - Vector3.UP * width * 0.20
	var shade := base.lerp(Color("193d4f"), 0.42)
	_face(root, left, ridge, base, Paint.CANOPY, 0.65)
	_face(root, ridge, right, base.darkened(0.18), Paint.CANOPY, 0.65)
	_face(ridge, left, tip, sun, Paint.CANOPY, 0.65)
	_face(ridge, tip, right, base.lerp(sun, 0.48), Paint.CANOPY, 0.65)
	_face(root, under, left, shade, Paint.CANOPY, 0.65)
	_face(root, right, under, shade, Paint.CANOPY, 0.65)
	_face(under, tip, left, base, Paint.CANOPY, 0.65)
	_face(under, right, tip, base, Paint.CANOPY, 0.65)

# Each basal fan has its own tilt and a contrasting pair of new leaves.
# The longest reach, including the stem offset and scale, fits one cell.
func _wild_grass() -> void:
	var phase := _sculpt.randf() * TAU
	var height := _sculpt.randf_range(0.75, 1.26)
	var dew := Color("60f2ca").lerp(Color("e7ed63"), _sculpt.randf())
	var root := Vector3.DOWN * 0.018
	for i in 7:
		var a := phase + i * 2.4
		var reach := _sculpt.randf_range(0.32, 0.48)
		var lift := _sculpt.randf_range(0.09, 0.26) * height
		_blade(root, a, reach, lift, 0.093, Color("268675"), dew.lerp(Color("66b85b"), 0.42), 0.11)
	for i in 4:
		var a := phase + i * 1.57 + 0.56
		_blade(root, a, 0.29 - i * 0.045, (0.32 + i * 0.058) * height, 0.088, Color("67bc60"), dew, 0.055)
	if _sculpt.randf() > 0.54:
		var stem := _radial(phase, 0.21, 0.56 * height)
		_stick(root, stem, 0.027, 0.018, Color("a5ce55"), 4, Paint.CANOPY, 0.65)
		_stick(stem, stem + _radial(phase, 0.065, 0.12), 0.053, 0.019, Color("ffed8c"), 5, Paint.FRUIT, 0.65)

func _wild_shrub() -> void:
	var phase := _sculpt.randf() * TAU
	var copper := Color("ff6a45").lerp(Color("ffda59"), _sculpt.randf())
	var budding := _sculpt.randf() > 0.54
	var habit := _sculpt.randf_range(0.69, 1.36)
	var count := _sculpt.randi_range(3, 5)
	var heart := _radial(phase, 0.056, 0.13)
	_stick(Vector3.DOWN * 0.02, heart, 0.084, 0.062, Color("893d49"), 5)
	for i in count:
		var a := phase + i * TAU / count
		var shoulder := heart + _radial(a, 0.135, 0.045)
		var stem := shoulder + _radial(a, 0.075, _sculpt.randf_range(0.038, 0.25) * habit)
		_stick(heart, shoulder, 0.051, 0.039, Color("ac5550"), 4)
		_stick(shoulder, stem, 0.042, 0.021, Color("df7141"), 4)
		_blade(shoulder, a + 0.28, 0.29, -0.056, 0.12, Color("933351"), Color("ce5641"), 0.06)
		for j in 3:
			var fan := a + (j - 1) * 1.21
			_blade(stem, fan, 0.19 if budding else 0.23, 0.095 if j == 1 else 0.022, 0.091, Color("d84f42"), copper, 0.057)
		if budding and i % 2 == 0:
			_stick(stem, stem + Vector3.UP * 0.16, 0.086, 0.062, Color("ff9734"), 5, Paint.FRUIT, 0.54)
			_stick(stem + Vector3.UP * 0.14, stem + Vector3.UP * 0.20, 0.074, 0.021, Color("ffe486"), 5, Paint.FRUIT, 0.54)
		if i % 3 == 0:
			_blade(stem, a + 2.8, 0.14, 0.18, 0.074, copper, Color("ffe791"), 0.04)
	_blade(heart, phase - 0.4, 0.12, 0.36, 0.14, Color("c54848"), copper, 0.08)

func _dew_fern() -> void:
	# Arching ribs with alternating leaflets and a luminous drop at the tip.
	for i in 6:
		var a := i * 2.4
		var reach := 0.72 if i < 3 else 0.38
		var h := 0.78 + i * 0.116
		var knee := _radial(a, reach * 0.37, h * 0.72)
		var tip := _radial(a, reach, h)
		_stick(Vector3.ZERO, knee, 0.055, 0.035, Color("328d86"), 5, Paint.CANOPY, 0.65)
		_stick(knee, tip, 0.038, 0.024, Color("6be1b2"), 5, Paint.CANOPY, 0.65)
		for k in 4:
			var point := knee.lerp(tip, k * 0.245) if k else knee * 0.72
			var shade := Color("248d79").lerp(Color("80ffd1"), k * 0.23)
			for signum in [-1.0, 1.0]:
				_blade(point, a + 1.18 * signum, 0.39 - 0.046 * k, 0.17 - 0.044 * k,
					0.118 - 0.011 * k, shade, Color("a1ffbf"), 0.039)
		_crown(tip, 0.13, 0.21, Color("36ded6"), Color("caffff"), Paint.BELL)

func _plot_specimen(kind: String) -> void:
	match kind:
		"矮草丛": _wild_grass()
		"矮灌木": _wild_shrub()
		"life":
			var stalk := Vector3.UP * 0.37
			_stick(Vector3.ZERO, stalk, 0.06, 0.037, Color("7cce73"))
			for i in 2:
				_blade(stalk, PI * i + 0.5, 0.41, 0.2, 0.16, Color("6cec86"), Color("e6ff80"), 0.075)
			_crown(stalk + Vector3.UP * 0.072, 0.089, 0.16, Color("95ff65"), Color("e9ffe4"), Paint.FRUIT)
		"life_yield_herb":
			for i in 10:
				_blade(Vector3.ZERO, i * 2.4, 0.62 - 0.025 * i, 0.12 + 0.06 * i, 0.17,
					Color("319868"), Color("bbfa6f"), 0.12)
			var flower := Vector3.UP * 0.83
			_stick(Vector3.ZERO, flower, 0.05, 0.036, Color("80c964"))
			for i in 6:
				_blade(flower, i * TAU / 6.0, 0.29, 0.048, 0.107, Color("ffba42"), Color("fffaca"), 0.047)
			_crown(flower + Vector3.UP * 0.064, 0.135, 0.19, Color("f8882d"), Color("fff274"), Paint.FRUIT)
		"life_power_fern": _dew_fern()
		"life_crown_tree":
			var fork := Vector3(0.087, 0.67, -0.08)
			_stick(Vector3.ZERO, fork, 0.183, 0.107, Color("895638"))
			for i in 6:
				var a := i * 2.4
				var perch := _radial(a, 0.37 - i * 0.029, 0.98 + 0.12 * i)
				_stick(fork, perch, 0.087, 0.035, Color("de8f52"))
				_crown(perch, 0.343, 0.395, Color("22846c"), Color("9bea74"))
				var fruit := perch + _radial(a, 0.126, -0.243)
				_stick(perch, fruit, 0.033, 0.022, Color("698e45"), 4)
				_crown(fruit, 0.114, 0.19, Color("ff7d38"), Color("fff672"), Paint.FRUIT)
			for i in 4:
				_blade(Vector3.UP * 0.048, i * PI / 2.0, 0.39, 0.16, 0.13, Color("21705d"), Color("a3df62"), 0.1)
		"ember":
			_crystal(Vector3.ZERO, .56, .24, Vector3.ZERO, Color("a23337"), Color("ff954c"), Paint.MAGMA)
		"ember_yield_gravel":
			for i in 7:
				_basalt(_radial(i * 2.4, sqrt(float(i)) * .17, 0), .23, .58 - .06 * i, Color("ff9847"), true)
		"ember_power_crystal", "ember_core_vein":
			var vein := kind == "ember_core_vein"
			for i in (8 if vein else 4):
				var offset := _radial(i * 2.4, .35 if i > 0 else 0.0, 0)
				_crystal(offset, (1.56 if vein else 1.12) - .12 * i, .24, offset * .55,
					Color("993044"), Color("ffbf4e") if vein else Color("ff6640"), Paint.MAGMA)
			if vein: _crown(Vector3.UP * .65, .46, .48, Color("de4328"), Color("ffec7d"), Paint.MAGMA)
