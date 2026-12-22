extends Node3D
## Freestanding double-faced reliquary. All courses, arches, glazing and fittings
## share one indexed surface. The spring of the arch is 2.25 m above the bank.

const GlassShader := preload("res://assets/shaders/archive_glass.gdshader")
const STONE := 0
const BRASS := 1
const GLASS := 2
const SLATE := Color("434765")
const SHAFT := Color("737489")
const CORNICE := Color("999497")
const BRONZE := Color("ca8743")
const GOLD := Color("ffd582")
const SPRING := 2.25
const SECTORS := 6
const OCTAGON := [
	Vector2(-0.65, -1), Vector2(0.65, -1), Vector2(1, -0.65), Vector2(1, 0.65),
	Vector2(0.65, 1), Vector2(-0.65, 1), Vector2(-1, 0.65), Vector2(-1, -0.65)
]
static var _shared: ArrayMesh
var _surface: SurfaceTool

func build(biome: String, glass: Color) -> void:
	if _shared == null:
		_surface = SurfaceTool.new()
		_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		_carve()
		_surface.index()
		_shared = _surface.commit()
		_surface = null
	var material := ShaderMaterial.new()
	material.shader = GlassShader
	material.set_shader_parameter("pane_tint", glass)
	material.set_shader_parameter("sky_tint", Data.palette(biome, "ambient"))
	var monument := MeshInstance3D.new()
	monument.name = "SeedWindow"
	monument.mesh = _shared
	monument.material_override = material
	add_child(monument)

func _carve() -> void:
	# Stepped stone plinth with a deep footing for sloped ground.
	# A chipped apron breaks up the straight foundation on a sloping bank.
	for i in 5:
		var d := float(i - 2)
		_course(Vector2(d * 0.44, 0.64 - d * d * 0.035), -0.58, 0.035 - absf(d) * 0.035,
				0.216, 0.32 - 0.023 * d, SHAFT.darkened(0.08 * absf(d)), 0.94)
	for hand: float in [-1.0, 1.0]:
		var p := Vector2(1.16 * hand, -0.09)
		_course(p, -0.68, 0.21, 0.24, 0.37, SLATE)
		_course(p, 0.21, 0.30, 0.24, 0.35, SHAFT, 0.92)
		_course(p, 0.30, 0.73 + hand * 0.22, 0.15, 0.21, SLATE, 0.86)
		_course(p, 0.73 + hand * 0.22, 0.80 + hand * 0.22, 0.17, 0.22, BRONZE, 0.92, BRASS)
	_course(Vector2.ZERO, -0.80, 0.12, 1.025, 0.525, SLATE)
	_course(Vector2.ZERO, 0.12, 0.23, 1.025, 0.525, SHAFT, 0.90)
	_course(Vector2.ZERO, 0.23, 0.38, 0.91, 0.39, SLATE)
	_course(Vector2.ZERO, 0.38, 0.49, 1.00, 0.46, CORNICE, 0.94)
	_course(Vector2.ZERO, 0.49, 0.55, 0.76, 0.25, BRONZE, 0.96, BRASS)
	for hand: float in [-1.0, 1.0]:
		var pier := Vector2(hand * 0.79, 0)
		_course(pier, 0.46, 0.68, 0.22, 0.35, SLATE, 0.90)
		_course(pier, 0.68, 0.76, 0.20, 0.32, BRONZE, 0.88, BRASS)
		_course(pier, 0.76, 2.16, 0.17, 0.21, SLATE, 0.92)
		# Thin engaged shafts stand proud on both faces of each pier.
		for side: float in [-1.0, 1.0]:
			var shaft := pier + Vector2(-hand * 0.022, side * 0.19)
			_course(shaft, 0.76, 2.11, 0.085, 0.10, SHAFT, 0.91)
			_course(shaft, 2.11, 2.18, 0.105, 0.115, GOLD, 1.08, BRASS)
		_course(pier, 2.16, 2.28, 0.17, 0.28, SHAFT, 1.26)
		_course(pier, 2.28, 2.36, 0.23, 0.36, CORNICE, 0.99)
		_course(pier + Vector2(hand * 0.12, 0), 2.36, 2.78, 0.10, 0.16, SHAFT, 0.18)
		_course(Vector2(hand * 0.618, 0), 0.54, SPRING, 0.034, 0.135, BRONZE, 1.0, BRASS)
		_arch(hand)
	# Crown stone and capped pinnacle.
	_slab(Vector2(-0.07, 3.20), Vector2(-0.14, 3.46), Vector2(0.14, 3.46), Vector2(0.07, 3.20), 0.26, CORNICE)
	_course(Vector2.ZERO, 3.45, 3.54, 0.15, 0.26, BRONZE, 0.85, BRASS)
	_course(Vector2.ZERO, 3.54, 3.70, 0.085, 0.12, GOLD, 0.10, BRASS)

# Two circular arcs with offset centers join at a point. Every band has its
# own sweep angle so the masonry meets exactly along the central seam.
func _arc(hand: float, radius: float, sector: int) -> Vector2:
	var angle := acos(0.42 / radius) * float(sector) / SECTORS
	return Vector2(hand * (radius * cos(angle) - 0.42), SPRING + radius * sin(angle))

func _arch(hand: float) -> void:
	const RADII := [1.02, 1.08, 1.24, 1.33]
	const DEPTHS := [0.135, 0.21, 0.165]
	const COLORS := [BRONZE, SLATE, SHAFT]
	for i in SECTORS:
		var left := _arc(hand, RADII[0], i)
		var right := _arc(hand, RADII[0], i + 1)
		_slab(Vector2(left.x, 0.52), left, right, Vector2(right.x, 0.52), 0.045, Color.WHITE, GLASS)
		for band in 3:
			var inner: float = RADII[band]
			var outer: float = RADII[band + 1]
			_slab(_arc(hand, inner, i), _arc(hand, inner, i + 1),
				_arc(hand, outer, i + 1), _arc(hand, outer, i),
				DEPTHS[band], COLORS[band].darkened(0.09 * (i % 2)), BRASS if band == 0 else STONE)

# Extrude a convex panel with identical decoration on both sides.
func _slab(a: Vector2, b: Vector2, c: Vector2, d: Vector2, depth: float, color: Color, kind: int = STONE) -> void:
	var outline := [a, b, c, d]
	if (b - a).cross(c - a) > 0.0: outline.reverse()
	var face := PackedVector3Array()
	for p: Vector2 in outline: face.append(Vector3(p.x, p.y, depth))
	var dz := Vector3.FORWARD * depth * 2.0
	_surface.set_color(color)
	_surface.set_uv(Vector2(kind, 0))
	_quad(face[0], face[1], face[2], face[3])
	_quad(face[3] + dz, face[2] + dz, face[1] + dz, face[0] + dz)
	for i in 4:
		var p := face[i]
		var q := face[(i + 1) % 4]
		_quad(p, p + dz, q + dz, q)

# Octagonal courses have horizontal caps and planar chamfers.
func _course(center: Vector2, low: float, high: float, rx: float, rz: float, color: Color, taper: float = 1.0, kind: int = STONE) -> void:
	var foot := Vector3(center.x, low, center.y)
	var head := Vector3(center.x, high, center.y)
	_surface.set_color(color)
	_surface.set_uv(Vector2(kind, 0))
	for i in 8:
		var a: Vector2 = OCTAGON[i]
		var b: Vector2 = OCTAGON[(i + 1) % 8]
		var u := Vector3(a.x * rx, 0, a.y * rz)
		var v := Vector3(b.x * rx, 0, b.y * rz)
		_quad(foot + u, foot + v, head + v * taper, head + u * taper)
		_surface.set_normal(Vector3.UP)
		for p: Vector3 in [head, head + u * taper, head + v * taper]:
			_surface.add_vertex(p)

func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_surface.set_normal((c - a).cross(b - a).normalized())
	for p: Vector3 in [a, b, c, a, c, d]:
		_surface.add_vertex(p)
