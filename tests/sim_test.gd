extends Node
## godot --headless --path . res://tests/sim_test.tscn
const B := "forest"
const C := Vector2i(5, 5)
const N := [Vector2i(5,4), Vector2i(4,5), Vector2i(6,5), Vector2i(5,6),
	Vector2i(4,4), Vector2i(6,4), Vector2i(4,6), Vector2i(6,6)]
const WAVE := Land.TIDE_ROW_SECONDS * Land.GRID
var failures := 0
var checks := 0
var order: Array[int] = []

func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(label)

func _ready() -> void:
	Settings.tide_seconds = 0
	Settings.autosave_seconds = 0
	Sim.set_process(false)
	_land()
	_growth()
	_neighborhood_edges()
	_frames()
	_machines()
	_purity()
	_large_seed()
	_simultaneous_frames()
	_round_trip()
	_legacy_save()
	print("SIM: %d checks, %d failures" % [checks, failures])
	get_tree().quit(int(failures > 0))

func _terrain(cell: Vector2i, kind: String, stable := true, wild := false) -> void:
	Land.restore_terrain({Land.parcel_key(B, cell): "sheet_" + kind})
	if stable: Land.set_stabilized(B, cell)
	if not wild: Land.clear_attachment(B, cell)

func _board(host := "burnt", neighbor := "river") -> void:
	Sim.new_game(2026)
	_terrain(C, host, false)
	for c: Vector2i in N: _terrain(c, neighbor)

func _tide() -> void:
	Land.start_tide()
	Sim.step(WAVE)

func _land() -> void:
	Sim.new_game(2026)
	check(Sim.inventory == Sim.DEFAULT_STARTING_INVENTORY and Sim.count("life") == 12 and Sim.count("ember") == 12 and Sim.count("eternity") == 8 and Sim.count("silence") == 8 and Sim.count("machine_frame") == 6, "initial inventory")
	check(not Land.ENABLE_RIVER_TIDE_FLOW and Sim.AUTO_STABILIZE_CULTIVATION_HOST, "test switches")
	check(Land.machine_neighbors(C, "self") == [C], "self")
	check(Land.machine_neighbors(C, "adjacent").size() == 4 and Land.machine_neighbors(C,"surrounding").size() == 8, "ranges")
	check(Land.machine_neighbors(Vector2i.ZERO, "adjacent").size() == 2 and Land.machine_neighbors(Vector2i.ZERO, "surrounding").size() == 3, "clip edges")
	var obstacles := ["river", "river_low", "riverbed", "oasis"]
	for i in 4:
		_terrain(N[i], obstacles[i], false)
		check(Sim.plant_cultivation("life", B, N[i]) != "" and Sim.place_machine_frame(B,N[i]) != "", "blocked " + obstacles[i])
	_terrain(C, "grass", false)
	_terrain(N[4], "sand", false, true)
	_terrain(N[5], "grass", false, true)
	_terrain(N[6], "sand")
	var p := Land.get_parcel(B, N[4])
	check(p.attachment == "矮灌木" and Land.get_parcel(B, N[5]).attachment == "矮草丛", "wild plants")
	for key: String in p: check(key in ["land","land_name","height","support","flip_to","stabilized","attachment"], "pure land " + key)
	check(Sim.plant_cultivation("ember", B, N[4]) != "" and Sim.place_machine_frame(B,N[5]) != "", "wild blocks both")
	Land.clear_attachment(B,N[4])
	check(Sim.place_machine_frame(B,N[4]) == "" and Sim.plant_cultivation("life", B, N[4]) != "", "frame blocks planting")
	_tide()
	for i in 4: check(Land.get_parcel(B,N[i]).land == "sheet_" + obstacles[i], "static " + obstacles[i])
	check(Land.get_parcel(B,C).land == "sheet_grass" and Land.get_parcel(B,N[6]).land == "sheet_sand", "oasis after flip ignores stabilized")
	check(Land.get_parcel(B,N[4]).land == "sheet_grass" and Land.get_parcel(B,N[4]).attachment == "" and Land.get_parcel(B,N[5]).land == "sheet_sand", "paired flip without regrowth")
	check(Sim.count("life") == 12 and Sim.count("ember") == 12, "no passive income")

func _plant(cell: Vector2i, line: String) -> Dictionary:
	check(Sim.plant_cultivation(line, B, cell) == "", "plant " + line)
	return Sim.cultivation_at(B, cell)

func _growth() -> void:
	check(Data.cultivations.size() == 6, "catalog")
	for line: String in ["life", "ember"]:
		var life := line == "life"
		var good := "grass" if life else "sand"
		var bad := "sand" if life else "grass"
		var neutral := "burnt" if life else "river"
		_board(bad, neutral)
		var g := _plant(C, line)
		check(Sim.count(line) == 11 and g.level == 0 and Land.get_parcel(B,C).stabilized, "seed and cost")
		check(Sim.place_machine_frame(B,C) != "" and Sim.plant_cultivation(line, B, C) != "", "occupied")
		_tide()
		check(g.species == ("life_yield_herb" if life else "ember_yield_gravel") and Sim.cultivation_point_yield(g) == 1, "fallback")
		_tide()
		check(g.level == 1 and g.status == "stagnant" and Sim.cultivation_point_yield(g) == 1, "stagnant yield")
		_terrain(C, good)
		_tide()
		check(g.level == 2 and g.status == "growing" and Sim.cultivation_point_yield(g) == 2, "recover")
		_tide()
		check(g.level == 3 and g.status == "maxed" and Sim.cultivation_point_yield(g) == 4, "max yield")
		Sim.remove_cultivation(B,C)
		check(Sim.cultivation_at(B,C).is_empty() and Sim.count(line) == 11, "uproot")
		_board("burnt", neutral)
		_terrain(N[0], good, true, true)
		g = _plant(C, line)
		_tide()
		check(g.species == ("life_power_fern" if life else "ember_power_crystal") and Sim.cultivation_power_pct(g) == 15 and Sim.cultivation_point_yield(g) == 0, "wild catalyst")
		_tide()
		check(g.status == "stagnant" and Sim.cultivation_power_pct(g) == 15, "stagnant power")
		_terrain(N[1], good)
		_tide()
		check(g.level == 2 and Sim.cultivation_power_pct(g) == 20, "two neighbors")
		_terrain(N[2], good)
		Land.clear_attachment(B,N[0])
		_tide()
		check(g.level == 2 and g.status == "stagnant", "missing final catalyst")
		_terrain(N[3], "river_low" if life else "riverbed")
		_tide()
		check(g.level == 3 and Sim.cultivation_power_pct(g) == 25, "four-way final catalyst")
		_board("burnt", neutral)
		for i in 4: _terrain(N[i], good, true, i == 0)
		g = _plant(C, line)
		_tide()
		check(g.species == ("life_crown_tree" if life else "ember_core_vein"), "eight beats four")
		check(Sim.cultivation_point_yield(g) == 1 and Sim.cultivation_power_pct(g) == 15, "dual I")
		_terrain(N[4], "oasis" if life else "riverbed")
		_tide()
		check(g.level == 2 and Sim.cultivation_point_yield(g) == 2 and Sim.cultivation_power_pct(g) == 20, "dual II")
		_terrain(N[5], good)
		_tide()
		check(g.status == "stagnant" and g.level == 2, "another mature neighbor required")
		var partner := _plant(N[5],line)
		_tide()
		check(g.level == 3 and partner.level == 1 and Sim.cultivation_point_yield(g) == 3 and Sim.cultivation_power_pct(g) == 25, "dual III after differentiation")
		_tide()
		check(g.level == 3 and g.status == "maxed", "level cap")

func _frame(cell: Vector2i, points: Array) -> Dictionary:
	check(Sim.place_machine_frame(B, cell) == "", "place frame")
	var m := Sim.frame_at(B,cell)
	for point: String in points: check(Sim.inject_frame(B,cell,point) == "", "inject " + point)
	return m

func _neighborhood_edges() -> void:
	# Diagonal catalysts count for crowns but never for a four-way fern.
	_board("grass","burnt")
	_terrain(N[4],"river")
	var herb := _plant(C,"life")
	_tide()
	check(herb.species == "life_yield_herb", "diagonal water cannot trigger fern")
	_board("sand","burnt")
	for i in [0,1,4,5]: _terrain(N[i],"grass")
	_terrain(N[6],"river")
	var tree := _plant(C,"life")
	_tide()
	check(tree.species == "life_crown_tree", "eight-way diagonal catalyst")
	_board("grass","river")
	_terrain(N[0],"sand")
	_terrain(N[1],"riverbed")
	var crystal := _plant(C,"ember")
	_tide()
	check(crystal.species == "ember_power_crystal", "two dry neighbors without shrub")
	_board("burnt","burnt")
	var gravel := _plant(C,"ember")
	# Test the self branch in isolation from the dry eight-way rule.
	for c: Vector2i in N: _terrain(c,"river")
	_tide()
	Land.set_stabilized(B,C,false)
	_tide()
	_tide()
	check(gravel.species == "ember_yield_gravel" and gravel.level == 3, "unstabilized burnt supports Lv.3")
	_board("burnt","burnt")
	var fern := _plant(C,"life")
	_terrain(N[1],"grass", false, true)
	_terrain(N[4],"oasis")
	_tide()
	check(Land.get_parcel(B,N[1]).land == "sheet_grass" and fern.species == "life_power_fern", "oasis restores grass before differentiation")

func _frames() -> void:
	Sim.new_game(47, false, {"machine_frame": 0})
	check(Sim.count("machine_frame") == 0 and Sim.count("life") == 12, "loadout")
	for first: String in ["eternity","silence"]:
		var other := "silence" if first == "eternity" else "eternity"
		_board()
		var m := _frame(C,[first])
		Sim.step(4.999)
		check(m.stage == "window" and Sim.inject_frame(B,C, first) != "" and Sim.count(first) == 7, "no duplicate")
		Sim.step(.001)
		check(m.stage == "forming" and is_equal_approx(m.remaining,5.0) and Sim.inject_frame(B,C,other) != "", "window closes exactly")
		Sim.step(5.0)
		m = Sim.machine_at(B,C)
		check(m.type == ("propagator" if first == "eternity" else "collector"), "single recipe")
		Sim.remove_machine(m.uid)
		Sim.remove_machine(m.uid)
		check(Sim.count("machine_frame") == 6 and Sim.count(first) == 7, "completed refund once")
		m = _frame(C,[first])
		Sim.step(4.9)
		check(Sim.inject_frame(B,C, other) == "" and m.stage == "forming" and m.remaining == 5, "full recipe starts immediately")
		Sim.step(4.999)
		check(not Sim.frame_at(B,C).is_empty(), "not early")
		Sim.step(.001)
		m = Sim.machine_at(B,C)
		check(m.type == "extractor", "both orders")
	for points: Array in [[], ["eternity"], ["silence"], ["silence","eternity"]]:
		_board()
		_frame(C,points)
		Sim.step(2.0)
		Sim.remove_machine_frame(B,C)
		check(Sim.inventory == Sim.DEFAULT_STARTING_INVENTORY, "refund incomplete")

func _mature(cell: Vector2i, species: String) -> Dictionary:
	var g := _plant(cell,Data.cultivations[species].line)
	g.merge({"species": species, "level": 3, "status": "maxed"}, true)
	return g

func _machines() -> void:
	_board("burnt","burnt")
	_frame(C,["silence"])
	_frame(N[0],["eternity"])
	_frame(N[1],["eternity"])
	var g := _plant(N[2],"life")
	_mature(N[3],"ember_core_vein")
	_mature(N[7],"life_yield_herb")
	_terrain(N[4],"riverbed",false)
	_terrain(Vector2i(5,3),"river",false)
	_terrain(Vector2i(7,5),"burnt")
	Sim.step(45)
	var collector := Sim.machine_at(B,C)
	var early := Sim.machine_at(B,N[0])
	var late := Sim.machine_at(B,N[1])
	check(collector.cycles == 0 and early.cycles == 0 and g.level == 0, "no independent production")
	# Reverse the backing dictionary to catch accidental insertion-order settlement.
	Sim.machines = {late.uid: late, collector.uid: collector, early.uid: early}
	var record := func(uid: int) -> void: order.append(uid)
	Sim.machine_cycled.connect(record)
	_tide()
	Sim.machine_cycled.disconnect(record)
	check(order == [early.uid, late.uid, collector.uid], "machine type then UID")
	check(collector.last_output == {"life":1,"ember":3} and Sim.count("life") == 11 and Sim.count("ember") == 14, "collect after growth from four only")
	check(Land.get_parcel(B,C).stabilized and Land.get_parcel(B,C).land == "sheet_grass" and Land.get_parcel(B,N[2]).land == "sheet_burnt", "cardinal propagation")
	check(Land.get_parcel(B,N[4]).land == "sheet_riverbed" and Land.get_parcel(B,Vector2i(5,3)).land == "sheet_river", "propagation skips obstacles")

func _composition(record: Dictionary) -> Dictionary:
	return {"life_pct":record.life_pct, "ember_pct":record.ember_pct, "impurity_pct":record.impurity_pct}

func _purity() -> void:
	for sample: Array in [[2,0,50,0,50,"life"], [4,0,100,0,0,"life"], [2,1,37.5,12.5,50,"life"], [2,2,25,25,50,"mixed"], [0,3,0,75,25,"ember"], [1,0,25,0,75,""]]:
		_board("burnt","burnt")
		_frame(C,["silence","eternity"])
		Sim.step(5)
		var m := Sim.machine_at(B,C)
		for i in (sample[0] + sample[1]):
			_mature(N[i],"life_power_fern" if i < sample[0] else "ember_core_vein")
		_mature(N[4],"ember_power_crystal")
		var preview := Sim.preview_extractor(B,C)
		check(preview.source_count == sample[0] + sample[1], "ignore diagonal")
		_tide()
		if sample[5] == "":
			check(not preview.active and Sim.canister_records.is_empty() and m.cycles == 0, "one source idle")
			continue
		var expected := {"life_pct": float(sample[2]), "ember_pct": float(sample[3]), "impurity_pct": float(sample[4])}
		var kind: String = sample[5] + "_canister"
		check(preview.active and preview.canister_id == kind and _composition(preview) == expected, "preview " + str(sample))
		check(Sim.canister_records.size() == 1 and _composition(Sim.canister_records[0]) == expected and Sim.count(kind) == 1, "production " + str(sample))
		var c: Dictionary = Sim.canister_records[0]
		check(c.life_pct + c.ember_pct + c.impurity_pct == 100, "purity sums to 100")

func _large_seed() -> void:
	const LARGE_SEED := 9007199254740993
	var path := "res://.godot/seed-%d.json" % OS.get_process_id()
	Sim.new_game(LARGE_SEED)
	var terrain := Land._base.duplicate(true)
	for plot: Dictionary in Land._base[B]:
		if Sim.cultivations.size() == 12: break
		if not Land.is_cultivable_land(B, plot.cell): continue
		Land.clear_attachment(B, plot.cell)
		_plant(plot.cell, "life")
	var crops := Sim.cultivations.duplicate(true)
	var cleared := Land.cleared.duplicate()
	var stabilized := Land.stabilized_cells.duplicate()
	var inventory := Sim.inventory.duplicate()
	check(crops.size() == 12 and Sim.save_game(path), "save twelve plants with a 64-bit seed")
	var source := FileAccess.get_file_as_string(path)
	var stored: Variant = JSON.parse_string(source).seed
	check(stored is String and stored == str(LARGE_SEED), "decimal string in new saves")
	for legacy: bool in [false, true]:
		if legacy:
			var file := FileAccess.open(path, FileAccess.WRITE)
			file.store_string(source.replace('"9007199254740993"', "9007199254740993"))
			file.close()
		Sim.new_game(7)
		check(Sim.load_game(path) and Sim.seed_value == LARGE_SEED, "exact seed (legacy=%s)" % legacy)
		check(Land.world_seed == LARGE_SEED and Land._base == terrain, "original terrain across all regions")
		check(Sim.cultivations == crops and Sim.inventory == inventory, "all plants and inventory restored")
		check(Land.cleared == cleared and Land.stabilized_cells == stabilized, "cleared and stabilized plots")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _simultaneous_frames() -> void:
	var path := "res://.godot/frames-%d.json" % OS.get_process_id()
	Sim.new_game(2026)
	Sim.paused = true
	# Place in reverse key order so a JSON object sort would swap both UIDs.
	for cell: Vector2i in [Vector2i(8,8), Vector2i(2,2)]:
		_terrain(cell, "burnt")
		_frame(cell, ["eternity", "silence"])
		for offset: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT]:
			_terrain(cell + offset, "burnt")
			_mature(cell + offset, "life_power_fern" if cell.x == 8 else "ember_power_crystal")
	Sim.step(1.25)
	check(Sim.save_game(path), "save two concurrently forming extractors")
	Sim.step(3.75)
	_tide()
	var machines := Sim.machines.duplicate(true)
	var records := Sim.canister_records.duplicate(true)
	var latest := Sim.latest_canister().duplicate(true)
	check(machines[1].cell == Vector2i(8,8) and machines[2].cell == Vector2i(2,2), "UIDs follow placement")
	check(records.size() == 2 and records[0].item == "life_canister" and latest.item == "ember_canister", "production follows UID")
	check(Sim.load_game(path), "resume simultaneous formation")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	Sim.step(3.75)
	_tide()
	check(Sim.machines == machines, "identical machine positions and UIDs after resume")
	check(Sim.canister_records == records, "identical tide production order after resume")
	check(Sim.latest_canister() == latest, "identical latest canister after resume")

func _round_trip() -> void:
	_board("burnt","burnt")
	_frame(C, ["silence","eternity"])
	Sim.step(5.0)
	var m := Sim.machine_at(B,C)
	_mature(N[0],"life_power_fern")
	_mature(N[1],"ember_power_crystal")
	_mature(N[2],"life_crown_tree")
	_tide()
	_frame(N[4],["silence"])
	_frame(N[5],["eternity","silence"])
	_plant(N[6],"life")
	Sim.active_biome = "desert"
	Sim.step(1.375)
	Land.start_tide()
	Sim.step(2.25)
	var path := "res://.godot/sim-%d.json" % OS.get_process_id()
	var inventory := Sim.inventory.duplicate()
	var crops := Sim.cultivations.duplicate(true)
	var cans := Sim.canister_records.duplicate(true)
	var frames := Sim.machine_frames.duplicate(true)
	var wave := Land.tide_state.duplicate()
	var machines := Sim.machines.duplicate(true)
	check(Sim.save_game(path), "save during tide")
	Sim.new_game(7)
	check(Sim.load_game(path), "load")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	check(Sim.active_biome == "desert" and Sim.inventory == inventory and Sim.canister_records == cans and Sim.canister_records[0].life_pct == 37.5, "inventory and exact contents")
	check(Sim.machine_frames == frames and Land.is_stabilized(B,N[6]), "frames and host stability")
	check(Sim.cultivations == crops and Sim.machines == machines and Land.tide_state == wave, "occupants, timers, UID and wave")
	Sim.step(WAVE - 2.25)
	check(Sim.canister_records.size() == 2 and Sim.machines[m.uid].cycles == 2, "settle once after reload")
	check(Sim.frame_at(B,N[4]).remaining == 3.625 and Sim.frame_at(B,N[5]).remaining == 3.625, "wave freezes timers")
	Sim.step(3.625)
	check(Sim.frame_at(B,N[4]).stage == "forming" and Sim.machine_at(B,N[5]).type == "extractor", "both frame phases resume")
	Settings.tide_seconds = 6.0
	Sim.step(2.0, 3.0)
	check(Land.tide_state.row == 1, "automatic tide boundary")
	Sim.step(WAVE + .4, 2.0)
	check(Land.tide_state.is_empty() and is_equal_approx(Land.tide_elapsed,.8), "clock excludes wave")

func _legacy_save() -> void:
	var path := "res://.godot/legacy-%d.json" % OS.get_process_id()
	var old := {"version": 4, "terrain_generator": 2, "seed": 2026,
		"inventory": {"life": 7, "ember": 3},
		"terrain_overrides": {"forest:2:2":"sheet_grass","forest:3:2":"sheet_sand","forest:4:2":"sheet_burnt"},
		"machine_frames": {"forest:4:2": {"biome": B, "cell": [4,2], "eternity": 1, "stage": "window", "remaining": 3.5}},
		"life_growth": {"forest:2:2": {"biome": B, "cell": [2,2]}},
		"machines": [{"uid": 8, "biome": B, "type": "collector", "cell": [3,2]}]}
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(old))
	file.close()
	check(Sim.load_game(path), "read legacy save")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	check(Sim.frame_at(B, Vector2i(4,2)).remaining == 3.5, "legacy frame map")
	check(Sim.count("life") == 7 and Sim.count("machine_frame") == 6, "legacy starter items")
	check(Sim.cultivation_at(B,Vector2i(2,2)).level == 0 and Sim.machines[8].type == "collector", "legacy bud and machine")
	check(not Land.has_attachment(B,Vector2i(3,2)) and Land.is_stabilized(B,Vector2i(2,2)), "legacy occupancy")
