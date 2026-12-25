extends Node

const BIOME := "desert"

const NEXT := {"sheet_sand": "sheet_dirt", "sheet_dirt": "sheet_grass", "sheet_grass": "sheet_sand"}
var _waves := []
var _batches := {}

func _ready() -> void:
	Sim.set_process(false)
	for value in 128:
		Sim.new_game(value)
		_check_recipe()
	Sim.new_game(2026)
	var layout := Land.attachments.duplicate(true)
	Sim.step(60.0)
	var expected := Land.tide_targets.duplicate(true)
	Sim.new_game(2026)
	assert(Land.attachments == layout)
	Sim.paused = true
	var game: Node = load("res://scenes/game.tscn").instantiate()
	add_child(game)
	game.hud.set_view_mode("tide")
	Land.tide_started.connect(func(edge: int) -> void:
		assert(edge in [0, 1, 2, 3])
		_waves.append(Sim.cycle))
	_check_forecast(game, expected)
	_check_settlement_order()
	assert(_waves == [6, 12, 18] and Land.tide_count == 3 and Sim.cycle == 19)
	await get_tree().create_timer(game.view.WAVE_SECONDS + .3).timeout
	assert(not game.view._wave.visible)
	print("TIDE CHECK OK · 128 seeds, connected deposits, protects, forecasts, batch changes and waves ", _waves)
	get_tree().quit()

func _check_forecast(game: Node, expected: Dictionary) -> void:
	for i in 2:
		Sim.skip_cycle()
		assert(Land.tide_targets.is_empty() and Land.tide_remaining == 0)
	Sim.skip_cycle()
	assert(Sim.cycle == 4 and Land.tide_remaining == 3 and Land.tide_targets == expected)
	var targets: Array = expected[BIOME]
	var view: Node = game.view
	assert(targets.size() >= 4 and view._marks._targets.keys() == targets)
	for biome: String in expected:
		for c: Vector2i in expected[biome]: assert(not Land.tide_immune(biome, c))
	# All three transitions plus a player intervention after the list is locked.
	for i in 3:
		Land.restore_terrain({Land.parcel_key(BIOME, targets[i]): NEXT.keys()[i]})
	Land.set_stabilized(BIOME, targets[3])
	assert(view._marks._immune.has(targets[3]) and not view._marks._targets.has(targets[3]))
	var before := Land._base.duplicate(true)
	for remaining in [2, 1]:
		Sim.skip_cycle()
		assert(Land.tide_remaining == remaining and Land.tide_targets == expected)
	assert(Land.tide_count == 0 and not view._wave.visible and before == Land._base)
	Land.cells_changed.connect(_changed)
	Sim.skip_cycle()
	Land.cells_changed.disconnect(_changed)
	assert(Sim.cycle == 7 and _waves == [6] and view._wave.visible)
	assert(Land.tide_remaining == 0 and Land.tide_targets.is_empty() and view._marks._targets.is_empty())
	for biome: String in Data.biome_order:
		assert(_batches.has(biome))
		for p: Dictionary in before[biome]:
			var changed: bool = p.cell in expected[biome] and (biome != BIOME or p.cell != targets[3])
			var current := Land.get_parcel(biome, p.cell)
			assert(current.land == (NEXT[p.land] if changed else p.land))
			assert((p.cell in _batches[biome]) == changed)
			if biome == BIOME: assert(view._tiles[p.cell].get_meta("land_id") == current.land)

func _changed(biome: String, cells: Array) -> void:
	assert(not _batches.has(biome))
	_batches[biome] = cells

func _check_settlement_order() -> void:
	Sim.step(60.0)
	assert(Sim.cycle == 10 and Land.tide_remaining == 3)
	var target: Vector2i = Land.tide_targets[BIOME][0]
	var adjacent := Land.machine_neighbors(target, "adjacent")
	var site := adjacent.filter(func(c: Vector2i) -> bool: return Land.is_machine_site_terrain(BIOME, c))[0] as Vector2i
	Sim.step(40.0)
	Land.restore_terrain({Land.parcel_key(BIOME, target): "sheet_sand"})
	assert(Sim.place_machine_frame(BIOME, site) == "")
	assert(Sim.inject_frame(BIOME, site, "eternity") == "")
	Sim.skip_cycle()
	# Sand -> Soil (machine), Soil -> Grass (tide). In reverse order the machine would stabilize Grass.
	var p := Land.get_parcel(BIOME, target)
	assert(p.land == "sheet_grass" and not p.stabilized)
	assert(Sim.cycle == 13 and Land.tide_count == 2)
	Sim.step(120.0)

func _check_recipe() -> void:
	var start := Land.start_oasis
	assert(start.x >= 3 and start.y >= 3 and start.x <= 7 and start.y <= 7)
	assert(Land.get_parcel(BIOME, start).land == "sheet_oasis")
	assert(Land.river_mouths.desert.is_empty())
	var oases := []
	var types := {}
	var sand := 0
	var shallow := 0
	for base: Dictionary in Land._base[BIOME]:
		var c: Vector2i = base.cell
		var p := Land.get_parcel(BIOME, c)
		assert(not Land.is_river_terrain(p.land))
		assert(p.life_pips + p.ember_pips + p.impurity_pips == 10)
		if p.land == "sheet_oasis":
			var grass := 0
			var sides := 0
			for n in Land.machine_neighbors(c, "surrounding"):
				if Land.get_parcel(BIOME, n).land != "sheet_grass": continue
				grass += 1
				if n.distance_squared_to(c) == 1:
					sides += 1
					assert(Land.tide_immune(BIOME, n))
			assert(grass >= 4 and grass <= 6 and sides >= 2)
			for other: Vector2i in oases: assert(_distance(c, other) >= 4)
			oases.append(c)
		elif p.land == "vein_shallow":
			shallow += 1
			assert(not p.locked and not p.occupied and _distance(start, c) in [2, 3])
		elif p.land == "sheet_sand":
			sand += 1
		types[p.land] = true
	assert(oases.size() in [2, 3] and sand > 60 and shallow in [1, 2])
	for id in ["sheet_dirt", "vein_rich", "vein_spring", "vein_ember_mix"]: assert(types.has(id))
	assert(Land.attachments.size() in [2, 3])
	var seen := {}
	for a: Dictionary in Land.attachments.values():
		assert(_distance(a.cell, start) >= 4)
		for b: Dictionary in Land.attachments.values():
			if b.cell != a.cell: assert(_distance(a.cell, b.cell) >= 4)
		seen[a.type] = true
		assert(Land.influence(a).size() == 8)
		assert(not Land.is_machine_site_terrain(BIOME, a.cell))
		if a.type == "crystalline_pod":
			_check_pod_access(a)
		else:
			var dry := 0
			var expanded := a.duplicate()
			expanded.radius = 2
			for cell in Land.influence(expanded):
				if Land.is_modifiable_land(BIOME, cell) and Sim.predict_differentiation("life", BIOME, cell) == "life_yield_herb":
					dry += 1
			assert(dry >= 4)
		assert(a.cluster.size() in [2, 3, 4])
		assert(a.cluster[0].distance_squared_to(a.cell) == 1)
		var connected := [a.cluster[0]]
		var index := 0
		while index < connected.size():
			var c: Vector2i = connected[index]
			index += 1
			var p := Land.get_parcel(BIOME, c)
			assert(Land.is_machine_site_terrain(BIOME, c))
			assert(p.locked and p.land in ["vein_rich", "vein_spring", "vein_ember_mix"])
			for n in Land.machine_neighbors(c, "adjacent"):
				if n in a.cluster and n not in connected: connected.append(n)
		assert(connected.size() == a.cluster.size())
	assert(seen.has("seabuckthorn") and seen.has("crystalline_pod"))

func _distance(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)

func _check_pod_access(a: Dictionary) -> void:
	var build_axes := [Vector2i.RIGHT, Vector2i.DOWN]
	var crops := {}
	for cell in Land.influence(a):
		var offset: Vector2i = cell - a.cell
		if not Land.is_machine_site_terrain(BIOME, cell):
			build_axes.erase(offset.abs().sign())
		if Land.is_modifiable_land(BIOME, cell):
			crops[Sim.predict_differentiation("life", BIOME, cell)] = true
	assert(crops.has("life_power_fern") and crops.has("life_yield_herb") and not build_axes.is_empty())
