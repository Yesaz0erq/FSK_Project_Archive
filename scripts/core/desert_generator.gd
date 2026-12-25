extends RefCounted
## Recipe for the 11 × 11 introduction. Keep each layer on its own random stream.

const VEINS := ["vein_rich", "vein_spring", "vein_ember_mix"]
const CENTER := Vector2i(5, 5)

var terrain := {}
var oases: Array[Vector2i] = []
var sites: Array[Dictionary] = []

func build() -> void:
	var water := Land._rng_for("desert", "desert_oasis")
	var grass := Land._rng_for("desert", "desert_grass")
	var wild := Land._rng_for("desert", "desert_attachments")
	var veins := Land._rng_for("desert", "desert_veins")
	var soil := Land._rng_for("desert", "desert_dirt")
	# Retry only the constrained frontier if a cluster or the starter vein cannot fit.
	_grow_oases(water, grass)
	var starter := terrain.duplicate()
	for attempt in 16:
		sites.clear()
		terrain = starter.duplicate()
		_place_sites(wild)
		_grow_veins(veins)
		if _valid(): break
		if attempt == 15: _fallback(grass)
	var dry: Array[Vector2i] = []
	for y in Land.GRID:
		for x in Land.GRID:
			var cell := Vector2i(x, y)
			if not terrain.has(cell): dry.append(cell)
	for i in soil.randi_range(4, 8):
		terrain[_draw(dry, soil)] = "sheet_dirt"

func _draw(pool: Array[Vector2i], rng: RandomNumberGenerator) -> Vector2i:
	return pool.pop_at(rng.randi_range(0, pool.size() - 1))

func _ring(radius: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for y in range(-radius, radius + 1):
		for x in range(-radius, radius + 1):
			if maxi(absi(x), absi(y)) == radius:
				result.append(CENTER + Vector2i(x, y))
	return result

func _distance(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)

func _grow_oases(water: RandomNumberGenerator, grass: RandomNumberGenerator) -> void:
	oases.append(Vector2i(water.randi_range(3, 7), water.randi_range(3, 7)))
	var outside := _ring(4)
	var count := water.randi_range(2, 3)
	while not outside.is_empty() and oases.size() < count:
		var cell := _draw(outside, water)
		# Keep the 3 × 3 growth patches disjoint.
		if oases.all(func(c: Vector2i) -> bool: return _distance(c, cell) >= 4 and _square_distance(cell, c) >= 3):
			oases.append(cell)
	_grow_grass(grass)

func _grow_grass(grass: RandomNumberGenerator) -> void:
	for oasis: Vector2i in oases:
		terrain[oasis] = "sheet_oasis"
		var sides := Land.machine_neighbors(oasis, "adjacent")
		var corners: Array[Vector2i] = []
		for diagonal: Vector2i in [Vector2i(-1,-1), Vector2i(1,-1), Vector2i(-1,1), Vector2i(1,1)]:
			corners.append(oasis + diagonal)
		var near := grass.randi_range(2, 3)
		for i in near: terrain[_draw(sides, grass)] = "sheet_grass"
		for i in (grass.randi_range(4, 6) - near): terrain[_draw(corners, grass)] = "sheet_grass"

func _place_sites(rng: RandomNumberGenerator) -> void:
	# A two-cell margin guarantees complete stressed squares and pod rays.
	var candidates := _ring(3)
	var count := rng.randi_range(2, 3)
	while not candidates.is_empty() and sites.size() < count:
		var cell := _draw(candidates, rng)
		if terrain.has(cell) or _distance(cell, oases[0]) < 4: continue
		if sites.any(func(a: Dictionary) -> bool: return _square_distance(cell, a.cell) < 4): continue
		var kind := "seabuckthorn" if sites.is_empty() else "crystalline_pod"
		if sites.size() == 2 and rng.randi_range(0, 1) == 0: kind = "seabuckthorn"
		var cluster: Array[Vector2i] = []
		sites.append({"type": kind, "cell": cell, "cluster": cluster})
		terrain[cell] = "sheet_sand"

func _square_distance(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))

func _grow_veins(rng: RandomNumberGenerator) -> void:
	var exposed: Array[Vector2i] = []
	for y in Land.GRID:
		for x in Land.GRID:
			var c := Vector2i(x, y)
			if terrain.has(c) or _distance(c, oases[0]) not in [2, 3]: continue
			if sites.all(func(a: Dictionary) -> bool: return _square_distance(a.cell, c) > 2):
				exposed.append(c)
	if exposed.is_empty(): return
	var first := _draw(exposed, rng)
	terrain[first] = "vein_shallow"
	var adjacent := exposed.filter(func(c: Vector2i) -> bool: return _distance(first, c) == 1)
	if not adjacent.is_empty() and rng.randf() < 0.5:
		terrain[_draw(adjacent, rng)] = "vein_shallow"
	# Start at a cardinal neighbor, then flood only from already owned vein cells.
	# Rotating through the three types guarantees diversity even with two small sites.
	var kind := rng.randi_range(0, VEINS.size() - 1)
	for a: Dictionary in sites:
		var frontier := Land.machine_neighbors(a.cell, "adjacent")
		var count := rng.randi_range(2, 4)
		while not frontier.is_empty() and a.cluster.size() < count:
			var c := _draw(frontier, rng)
			if terrain.has(c) or _square_distance(c, a.cell) > 2: continue
			if sites.any(func(b: Dictionary) -> bool: return b.cell != a.cell and _square_distance(b.cell, c) <= 2): continue
			if a.cluster.is_empty(): frontier.clear()
			a.cluster.append(c)
			terrain[c] = VEINS[kind % VEINS.size()]
			kind += 1
			frontier.append_array(Land.machine_neighbors(c, "adjacent"))

func _valid() -> bool:
	if oases.size() < 2 or sites.size() < 2 or not terrain.values().has("vein_shallow"): return false
	for oasis: Vector2i in oases:
		var grass := 0
		for c in Land.machine_neighbors(oasis, "surrounding"):
			if terrain.get(c) == "sheet_grass": grass += 1
		if terrain[oasis] != "sheet_oasis" or grass < 4 or grass > 6: return false
	var kinds := {}
	for a: Dictionary in sites:
		kinds[a.type] = true
		if a.cluster.size() < 2 or not _site_accessible(a): return false
		if _distance(a.cell, a.cluster[0]) != 1: return false
		var reached := []
		for c: Vector2i in a.cluster:
			if terrain[c] not in VEINS: return false
			if not reached.is_empty() and not reached.any(func(n: Vector2i) -> bool: return _distance(c, n) == 1):
				return false
			reached.append(c)
	return kinds.has("seabuckthorn") and kinds.has("crystalline_pod")

func _site_accessible(a: Dictionary) -> bool:
	# Pod needs two different crops and a full pair of lanes. For a thorn,
	# leave four dry plots to prepare before its stressed ring locks.
	var pod: bool = a.type == "crystalline_pod"
	var blocked_axes := {}
	var power := false
	var dry := 0
	for cell in Land.influence({"type": a.type, "cell": a.cell, "radius": 2}):
		if not pod and _square_distance(cell, a.cell) < 2: continue
		if cell in oases:
			blocked_axes[(cell - a.cell).abs().sign()] = true
		elif not terrain.has(cell) or terrain[cell] == "sheet_grass":
			var wet := false
			for n in Land.machine_neighbors(cell, "adjacent"):
				if n in oases or str(terrain.get(n, "")).begins_with("vein_"): wet = true
			if wet: power = true
			else: dry += 1
	if pod: return blocked_axes.size() < 2 and power and dry > 0
	return dry >= Data.attachments.seabuckthorn.yield_plants

func _fallback(grass: RandomNumberGenerator) -> void:
	# Guaranteed disjoint anchors, connected veins and a clear east/west pod axis.
	terrain.clear()
	oases.assign([CENTER, Vector2i(1, 5)])
	_grow_grass(grass)
	terrain[Vector2i(5, 3)] = "vein_shallow"
	sites.assign([
		{"type": "seabuckthorn", "cell": Vector2i(2, 2), "cluster": [Vector2i(2, 1), Vector2i(1, 1)]},
		{"type": "crystalline_pod", "cell": Vector2i(8, 8), "cluster": [Vector2i(9, 8), Vector2i(9, 7)]},
	])
	var kind := 0
	for a: Dictionary in sites:
		terrain[a.cell] = "sheet_sand"
		for c: Vector2i in a.cluster:
			terrain[c] = VEINS[kind % VEINS.size()]
			kind += 1
	assert(_valid())
