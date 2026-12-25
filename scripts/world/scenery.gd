extends Node3D
## Terrain, scenery and illumination share the board's world coordinates.

const DistrictLand := preload("res://scripts/world/district_land.gd")
const DistrictProps := preload("res://scripts/world/district_props.gd")
const Crossing := preload("res://scripts/world/river_crossing.gd")
const Fence := preload("res://scripts/world/workspace_fence.gd")
const Contour := preload("res://assets/shaders/relief_contour.gdshader")
const Lancet := preload("res://scripts/world/archive_lancet.gd")
const Column := preload("res://assets/shaders/sun_column.gdshader")

# [sun_key, ambient_shadow, depth_fog, sky_horizon, mist_tint, god_ray_color]
const LIGHT := {
	"forest": [
		Color("ffd998"), Color("344963"), Color("182636"), Color("4a3d5a"),
		Color("64d9cb"), Color(1.0, 0.84, 0.54, 0.155)
	],
	"desert": [
		Color("ffc884"), Color("4c3f63"), Color("2f253c"), Color("784d5e"),
		Color("cfa58a"), Color(1.0, 0.78, 0.48, 0.140)
	],
	"volcano": [
		Color("ff9e6e"), Color("3d3859"), Color("26182a"), Color("5c2d3e"),
		Color("c4644e"), Color(1.0, 0.56, 0.34, 0.145)
	],
	"snow": [
		Color("ffefd8"), Color("34507a"), Color("1e2c48"), Color("5a6287"),
		Color("8ce6f8"), Color(0.92, 0.94, 1.0, 0.150)
	],
}
# Glass on the two river banks, then the light over the work area.
const POOLS := {
	"forest": [Color("61f5d6"), Color("ffbd65"), Color("bce7ce")],
	"desert": [Color("48deed"), Color("ffac52"), Color("ffdba2")],
	"volcano": [Color("9893ff"), Color("ff6932"), Color("ffb483")],
	"snow": [Color("6eceff"), Color("ffbc74"), Color("c6daff")],
}
const HAZE := {
	"forest": Color("406477"), "desert": Color("af7280"),
	"volcano": Color("814566"), "snow": Color("668ebc"),
}
var _windows: Array[Node3D] = []
var biome := "forest"
var land := DistrictLand.new()
var env := Environment.new()
var sun := DirectionalLight3D.new()

func build(biome_id: String, seed_value: int) -> void:
	biome = biome_id
	_build_lights()
	land.name = "Landscape"
	add_child(land)
	land.build(biome, seed_value)
	var props := DistrictProps.new()
	props.name = "WoodlandAndRock"
	add_child(props)
	var clearings := _build_windows()
	props.build(biome, seed_value, land, clearings)
	var bridge := Crossing.new()
	bridge.name = "UpstreamCrossing"
	add_child(bridge)
	bridge.build(biome, land)
	var fence := Fence.new()
	fence.name = "WorkspaceFence"
	add_child(fence)
	fence.build(biome, land)
	_grazing_light()
	_atmosphere()
	_depth_atmosphere_pass()

func _build_lights() -> void:
	var palette: Array = LIGHT[biome]
	var world := WorldEnvironment.new()
	var atmosphere := ProceduralSkyMaterial.new()
	atmosphere.sky_top_color = Data.palette(biome, "sky_top")
	atmosphere.sky_horizon_color = palette[3]
	atmosphere.ground_horizon_color = palette[2]
	atmosphere.ground_bottom_color = Data.palette(biome, "ground")
	atmosphere.sun_angle_max = 11.0
	atmosphere.sky_curve = 0.22
	var sky := Sky.new()
	sky.sky_material = atmosphere
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	# Low-key cool ambient so directional key light & local lamps carve deep chiaroscuro.
	# A lower fill-to-key ratio gives cast shadows clean, readable shapes.
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = palette[1]
	env.ambient_light_energy = {"forest": 0.24, "desert": 0.24, "volcano": 0.27, "snow": 0.23}[biome]
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = palette[2]
	env.fog_light_energy = 0.85
	# Keep the 11x11 playable clearing crisp while letting far valleys recede into moody dusk.
	env.fog_depth_begin = 70.0
	env.fog_depth_end = 122.0
	env.fog_depth_curve = 0.90
	env.fog_aerial_perspective = 0.34
	env.fog_sky_affect = 0.48
	world.environment = env
	add_child(world)

	sun.name = "Sun"
	sun.light_color = palette[0]
	sun.light_energy = {"forest": 1.45, "desert": 1.40, "volcano": 1.55, "snow": 1.12}[biome]
	sun.rotation_degrees = Vector3(-39, -57, 0)
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.90
	sun.shadow_bias = 0.085
	sun.shadow_normal_bias = 0.55
	sun.directional_shadow_max_distance = 96.0
	sun.directional_shadow_blend_splits = false
	add_child(sun)

	# Cool opposing rim-bounce light separates silhouettes in shadow without cartoon outlines.
	var fill := DirectionalLight3D.new()
	fill.name = "SkyBounce"
	fill.light_color = palette[4].lerp(Data.palette(biome, "ambient"), 0.55)
	fill.light_energy = 0.33
	fill.rotation_degrees = Vector3(-21, 123, 0)
	fill.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(fill)

func _build_windows() -> PackedVector2Array:
	# Keep each plinth beyond the fence and clear of the crossing. Place
	# the windows in river coordinates so both watershed orientations work.
	var clearings := PackedVector2Array()
	for i in 2:
		var sign_z := -1.0 if i == 0 else 1.0
		var z := sign_z * (land.EDGE + 7.1)
		var banks := land.river_span_at(z)
		var side := -1.0 if absf(banks.x) < absf(banks.y) else 1.0
		var bank := banks.x if side < 0.0 else banks.y
		var x := bank + side * 1.95
		if absf(z - land.crossing_z) < 1.9:
			var ends := land.river_span_at(land.crossing_z)
			x = minf(x, ends.x - 3.2) if side < 0.0 else maxf(x, ends.y + 3.2)
		var pos := land.to_global(Vector3(x, land.height_in_river_frame(x, z), z))
		var window := Lancet.new()
		add_child(window)
		window.name = "UpperArchive" if i == 0 else "LowerArchive"
		window.position = pos
		var facing := land.basis * Vector3(-side * 0.12, 0.0, -sign_z).normalized()
		window.basis = Basis.looking_at(facing, Vector3.UP, true)
		# A 33° camera must clear the crown even looking straight down the river.
		var safe_height := (absf(z) - land.EDGE - 0.65) * 0.63 - maxf(pos.y, 0.0)
		window.scale = Vector3.ONE * clampf(safe_height / 3.70, 0.50, 1.0)
		window.build(biome, POOLS[biome][i])
		clearings.append(Vector2(pos.x, pos.z))
		_windows.append(window)
	return clearings

func _grazing_light() -> void:
	var mouth_focus: Array[Vector3] = []
	for sign_z: float in [-1.0, 1.0]:
		var z := sign_z * (land.EDGE + 1.3)
		var banks := land.river_span_at(z)
		mouth_focus.append(land.to_global(Vector3((banks.x + banks.y) * 0.5, 0, z)))
	for i in 2:
		var pool := SpotLight3D.new()
		pool.name = "RiverLight" if i == 0 else "BankLight"
		var focus: Vector3 = mouth_focus[i] * (0.76 if i == 0 else 0.88)
		pool.position = focus + (Vector3(1.5, 7.2, 0.8) if i == 0 else Vector3(-3.3, 8.6, -3.5))
		add_child(pool)
		pool.look_at(focus, Vector3.UP)
		pool.spot_range = 21.0
		pool.spot_angle = 40.0 if i == 0 else 44.0
		pool.spot_attenuation = 0.72
		pool.spot_angle_attenuation = 1.35
		pool.light_color = POOLS[biome][i]
		pool.light_energy = 2.15 if i == 0 else 2.32
		pool.light_specular = 0.55 if i == 0 else 0.70

	# Gentle overhead sanctuary spotlight keeping the 11x11 work grid well-defined & readable.
	var hearth := SpotLight3D.new()
	hearth.name = "SanctuaryFocus"
	hearth.position = Vector3(-4.5, 16.5, -4.0)
	add_child(hearth)
	hearth.look_at(Vector3.ZERO, Vector3.UP)
	hearth.spot_range = 34.0
	hearth.spot_angle = 44.0
	hearth.spot_attenuation = 0.65
	hearth.spot_angle_attenuation = 1.65
	hearth.light_color = POOLS[biome][2]
	# The work area is the lit stage; the valley around it falls into shadow.
	hearth.light_energy = {"forest": 1.85, "desert": 1.70, "volcano": 2.35, "snow": 1.45}[biome]
	hearth.light_specular = 0.35

func _shaft(ray: CylinderMesh, start: Vector3, end: Vector3, width: float, tint: Color) -> void:
	var shaft := MeshInstance3D.new()
	var ink := ShaderMaterial.new()
	ink.shader = Column
	ink.set_shader_parameter("radiance", tint)
	ink.set_shader_parameter("seed", start.x + start.z)
	shaft.mesh = ray
	shaft.material_override = ink
	shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var axis := start.direction_to(end)
	var side := axis.cross(Vector3.UP).normalized()
	shaft.transform = Transform3D(
		Basis(side * width, (end - start) * 0.5, side.cross(axis) * width),
		(start + end) * 0.5
	)
	add_child(shaft)

func _atmosphere() -> void:
	var ray := CylinderMesh.new()
	ray.radial_segments = 20
	ray.rings = 0
	# The two glass beams sample the same palette and direction as the light
	# projected onto the soil. End them beyond ground level on sloping banks.
	for i in _windows.size():
		var window := _windows[i]
		var source := window.to_global(Vector3(0, 1.9, 0))
		var target := window.to_global(Vector3(0, -0.62, 5.1))
		_shaft(ray, source, target, 0.88, Color(POOLS[biome][i], 0.20))
		var light := OmniLight3D.new()
		light.name = "GlassBounce"
		light.light_color = POOLS[biome][i]
		light.omni_range = 3.8
		light.omni_attenuation = 1.25
		light.light_energy = 1.68
		light.light_specular = 0.30
		window.add_child(light)
		light.position = Vector3(0.0, 1.4, 0.78)
	var banks := land.river_span_at(land.crossing_z)
	var bridge := land.to_global(Vector3(banks.x, 0, land.crossing_z))
	var sunlight: Color = LIGHT[biome][5]
	for pos: Vector3 in [bridge, -bridge * 0.82, Vector3(-3.3, 0.0, -5.4)]:
		pos.y = land.height_at(pos.x, pos.z)
		var on_board := maxf(absf(pos.x), absf(pos.z)) < land.EDGE
		var color := Color(sunlight, 0.12 if on_board else sunlight.a * 1.58)
		_shaft(ray, pos + sun.global_basis.z * 15.0, pos - sun.global_basis.z * 1.4,
			1.64 if on_board else 1.36, color)
	match biome:
		"forest": MeshKit.particles(self, Vector3(0, 1.4, 0), Color("ffe084"), 64, Vector3(12, 2.0, 12), Vector3(0.05, 0.22, -0.09), 0.085, 6.0, 0.18)
		"desert": MeshKit.particles(self, Vector3(0, 1.1, 0), Color("f2be84"), 54, Vector3(13, 1.2, 13), Vector3(1.15, 0.12, 0.32), 0.085, 4.4, 0.17)
		"volcano": MeshKit.particles(self, Vector3(0, 0.2, 0), Color("ff8038"), 72, Vector3(13, 1.4, 13), Vector3(0.12, 0.85, 0), 0.10, 5.2, 0.48)
		"snow": MeshKit.particles(self, Vector3(0, 5.0, 0), Color("d6f4ff"), 104, Vector3(14, 1.4, 14), Vector3(0.24, -0.78, 0.18), 0.095, 8.5, 0.16)

func _depth_atmosphere_pass() -> void:
	# Depth-based crevice AO + dappled cloud shadows + drifting luminous ground mist
	# (rendered inside the low-res pixel SubViewport; coloured rims).
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	var pass_node := MeshInstance3D.new()
	pass_node.name = "ReliefContours"
	pass_node.mesh = quad
	pass_node.custom_aabb = AABB(Vector3(-140, -60, -140), Vector3(280, 180, 280))
	pass_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = Contour
	mat.render_priority = -120
	var weather_seed := hash([Land.world_seed, biome, "cloud cover"])
	var banks: Vector2 = land.river_span_at(land.crossing_z)
	var center := land.to_global(Vector3((banks.x + banks.y) * 0.5, 0.0, land.crossing_z))
	mat.set_shader_parameter("bridge_center", Vector2(center.x, center.z))
	mat.set_shader_parameter("bridge_axis", Vector2(land.basis.x.x, land.basis.x.z))
	mat.set_shader_parameter("bridge_span", (banks.y - banks.x) * 0.5 + 1.24)
	mat.set_shader_parameter("plot_edge", land.EDGE)
	mat.set_shader_parameter("horizon_tint", HAZE[biome])
	mat.set_shader_parameter("edge_tint", LIGHT[biome][0])
	mat.set_shader_parameter("sun_direction", sun.global_basis.z)
	for i in _windows.size():
		mat.set_shader_parameter("to_pane_%d" % i, _windows[i].global_transform.affine_inverse())
		mat.set_shader_parameter("glass_%d" % i, POOLS[biome][i])
	mat.set_shader_parameter("cloud_phase", Vector2(weather_seed & 255, (weather_seed >> 8) & 255) * 0.13)
	mat.set_shader_parameter("shade_tint", LIGHT[biome][1].darkened(0.72))
	mat.set_shader_parameter("mist_tint", LIGHT[biome][4])
	mat.set_shader_parameter("cloud_opacity", 0.24 if biome in ["forest", "volcano"] else 0.20)
	mat.set_shader_parameter("mist_density", 0.40 if biome in ["forest", "snow"] else 0.32)
	mat.set_shader_parameter("mist_ceiling", 1.15 if biome in ["forest", "snow"] else 0.85)
	pass_node.material_override = mat
	add_child(pass_node)
