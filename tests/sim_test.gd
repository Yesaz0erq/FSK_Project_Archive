extends Node
## godot --headless --path . res://tests/sim_test.tscn
const B := "forest"
const C := Vector2i(5, 5)
const N := [Vector2i(5,4), Vector2i(4,5), Vector2i(6,5), Vector2i(5,6),
	Vector2i(4,4), Vector2i(6,4), Vector2i(4,6), Vector2i(6,6)]
const D := "desert"
var failures := 0
var checks := 0
var order: Array[int] = []

func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(label)

func _ready() -> void:
	Settings.autosave_seconds = 0
	Sim.set_process(false)
	_land()
	_growth()
	_clock()
	_frames()
	_machines()
	_energy()
	_veins()
	_thorns()
	_pods()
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

func _clock() -> void:
	Sim.new_game(1)
	check(Sim.active_biome == D and Sim.cycle == 1 and Sim.CYCLE_SECONDS == 20.0, "desert start")
	Sim.paused = true
	Sim._process(40)
	check(Sim.game_time == 0.0 and Sim.cycle == 1, "pause")
	Sim.paused = false
	Sim.time_scale = 2.0
	Sim._process(9.75)
	check(Sim.cycle_elapsed == 19.5 and Sim.cycle == 1, "double speed")
	Sim.paused = true
	Sim.skip_cycle()
	check(Sim.cycle == 2 and Sim.game_time == 20.0 and Sim.paused, "jump to boundary while paused")
	Sim.step(61.25)
	check(Sim.cycle == 5 and Sim.cycle_elapsed == 1.25 and Land.tide_remaining == 2, "multi-cycle step")
	_board("grass", "sand")
	Sim.step(10.0)
	_frame(C, ["eternity"])
	Sim.skip_cycle()
	check(Sim.machine_at(B, C).cycles == 1 and Land.get_parcel(B, N[0]).land == "sheet_dirt", "formation exactly on boundary")
	Sim.skip_cycle()
	check(Land.get_parcel(B, N[0]).land == "sheet_grass" and Land.is_stabilized(B, N[0]), "two steps to stable grass")

func _land() -> void:
	Sim.new_game(2026)
	check(Sim.inventory == Sim.DEFAULT_STARTING_INVENTORY, "initial inventory")
	check(Land.machine_neighbors(C, "self") == [C], "self")
	check(Land.machine_neighbors(C, "adjacent").size() == 4 and Land.machine_neighbors(C,"surrounding").size() == 8, "ranges")
	check(Land.machine_neighbors(Vector2i.ZERO, "adjacent").size() == 2 and Land.machine_neighbors(Vector2i.ZERO, "surrounding").size() == 3, "clip edges")
	for id: String in ["river","river_low","riverbed","oasis"]:
		_terrain(C, id, false)
		check(Sim.plant_cultivation("life", B, C) != "" and Sim.place_machine_frame(B,C) != "", "blocked " + id)
	for kind: String in ["sheet_sand","sheet_dirt","sheet_grass","vein_shallow","sheet_oasis"]:
		var cell := Vector2i.ZERO
		Land.restore_terrain({Land.parcel_key(D,cell): kind})
		check(Sim.can_plant_cultivation("life",D,cell).is_empty() == (kind == "sheet_grass"), "grass only " + kind)
		check(Sim.can_place_frame(D,cell).is_empty() == (kind != "sheet_oasis"), "build on " + kind)
		check(Sim.can_plant_cultivation("ember",D,cell) != "", "desert hides Ember")
	_terrain(C, "grass", false, true)
	check(Land.has_attachment(B,C) and Sim.can_place_frame(B,C) != "", "ambient cover in other regions")
	check(Land.clear_attachment(B,C) and Sim.place_machine_frame(B,C) == "", "clear and place")
	check(Sim.plant_cultivation("ember",B,C) != "", "frame occupancy")
	Sim.step(120)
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
		_board(bad, "burnt" if life else "river")
		var plant := _plant(C,line)
		check(Sim.count(line) == 11 and plant.level == 0 and not Land.is_stabilized(B,C), "sowing costs one and does not stabilize")
		check(Sim.place_machine_frame(B,C) != "" and Sim.plant_cultivation(line,B,C) != "", "plant occupancy")
		Sim.skip_cycle()
		check(plant.species == ("life_yield_herb" if life else "ember_yield_gravel") and Sim.cultivation_point_yield(plant) == 1, "fallback")
		Sim.skip_cycle()
		check(plant.status == "stagnant" and plant.level == 1, "stagnation")
		_terrain(C,good,not life)
		Sim.skip_cycle()
		check(plant.level == 2 and Sim.cultivation_point_yield(plant) == 2, "recovery")
		Sim.skip_cycle()
		if life:
			check(plant.status == "stagnant" and plant.level == 2, "herb III requires stability")
			check(Land.seed_plot(B,C), "propagation stabilizes planted grass")
			Sim.skip_cycle()
		check(plant.status == "maxed" and Sim.cultivation_point_yield(plant) == 4, "max")
		Sim.remove_cultivation(B,C)
		check(Sim.cultivation_at(B,C).is_empty() and Sim.count(line) == 11, "uproot")
	_board("grass","burnt")
	_terrain(N[4],"oasis")
	check(Sim.predict_differentiation("life",B,C) == "life_yield_herb", "diagonal water excluded")
	_terrain(N[0],"oasis")
	var fern := _plant(C,"life")
	Sim.skip_cycle()
	check(fern.species == "life_power_fern" and Sim.energy_at(B,C).life_pips == 2, "orthogonal oasis")
	_terrain(N[1],"grass")
	Sim.skip_cycle()
	check(fern.level == 2 and Sim.energy_at(B,C).life_pips == 4, "fern II")
	_plant(N[1],"life")
	Sim.skip_cycle()
	check(fern.level == 2 and Land.tide_immune(B,C) and not Land.is_stabilized(B,C), "oasis protects but cannot unlock fern III")
	Land.seed_plot(B,C)
	Sim.skip_cycle()
	check(fern.level == 3 and Sim.energy_at(B,C).life_pips == 6, "fern III after differentiation")
	_board("grass","grass")
	Land.restore_terrain({Land.parcel_key(B,N[0]):"vein_shallow"})
	check(Sim.predict_differentiation("life",B,C) == "life_power_fern", "vein catalyst")
	_mature(N[4],"life_yield_herb")
	var tree := _plant(C,"life")
	for i in 3:
		if i == 2:
			_plant(N[5],"life")
			Sim.skip_cycle()
			check(tree.level == 2 and tree.status == "stagnant", "crown III requires stability")
			Land.seed_plot(B,C)
		Sim.skip_cycle()
		check(tree.species == "life_crown_tree" and tree.level == i+1 and Sim.cultivation_point_yield(tree) == i+1 and Sim.energy_at(B,C).life_pips == 3+2*i, "crown %d" % (i+1))
	_board("burnt","river")
	_terrain(N[0],"sand")
	_terrain(N[1],"sand")
	check(Sim.predict_differentiation("ember",B,C) == "ember_power_crystal", "Ember support")
	for i in [4,5,6,7]: _terrain(N[i],"burnt")
	check(Sim.predict_differentiation("ember",B,C) == "ember_core_vein", "eight-way Ember")

func _frame(cell: Vector2i, points: Array) -> Dictionary:
	check(Sim.place_machine_frame(B, cell) == "", "place frame")
	var m := Sim.frame_at(B,cell)
	for point: String in points: check(Sim.inject_frame(B,cell,point) == "", "inject " + point)
	return m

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
	_board("sand","sand")
	Sim.active_biome = B
	_frame(C,["silence"])
	_frame(N[0],["eternity"])
	_frame(N[1],["eternity"])
	var plant := _plant(N[2],"life")
	_mature(N[3],"ember_core_vein")
	_mature(N[7],"life_yield_herb")
	_terrain(N[4],"riverbed",false)
	_terrain(Vector2i(5,3),"river",false)
	Sim.step(19.99)
	var collector := Sim.machine_at(B,C)
	var early := Sim.machine_at(B,N[0])
	var late := Sim.machine_at(B,N[1])
	check(collector.cycles == 0 and early.cycles == 0 and plant.level == 0, "no independent production")
	Sim.machines = {late.uid: late, collector.uid: collector, early.uid: early}
	var record := func(uids: Array) -> void: order.append_array(uids)
	var events := [0,0,0]
	var inventory := func() -> void: events[0] += 1
	var changed := func(_b: String) -> void: events[1] += 1
	var dirty := func(b: String, cells: Array) -> void:
		if b == B:
			events[2] += 1
			check(cells.size() <= 8 and cells.count(C) == 1, "deduplicate dirty cells")
	Sim.machines_worked.connect(record)
	Sim.inventory_changed.connect(inventory)
	Sim.machines_changed.connect(changed)
	Land.cells_changed.connect(dirty)
	Sim.skip_cycle()
	Sim.machines_worked.disconnect(record)
	Sim.inventory_changed.disconnect(inventory)
	Sim.machines_changed.disconnect(changed)
	Land.cells_changed.disconnect(dirty)
	check(order == [early.uid, late.uid, collector.uid], "machine type then UID")
	check(events == [1,1,1], "merged inventory, machine and terrain notifications")
	check(collector.last_output == {"life":1,"ember":3}, "collect after growth from four only")
	check(Land.is_stabilized(B,C) and Land.get_parcel(B,C).land == "sheet_grass", "two propagators")
	check(Land.get_parcel(B,N[4]).land == "sheet_riverbed" and Land.get_parcel(B,Vector2i(5,3)).land == "sheet_river", "propagation skips obstacles")
	collector.paralyzed_cycles = 1
	Sim.skip_cycle()
	check(collector.last_output.is_empty() and collector.was_paralyzed, "stun suppresses production")
	collector.efficiency_mult = 2
	Sim.skip_cycle()
	check(collector.last_output == {"life":2,"ember":6} and collector.efficiency_mult == 1, "double harvest for one cycle")

func _energy() -> void:
	for sample: Array in [[2,0,6,0,4,"life"], [4,0,6,0,4,"life"], [2,1,4,2,4,"life"], [1,1,3,3,4,"mixed"], [0,3,0,6,4,"ember"], [1,0,6,0,4,"life"],[0,0,0,0,10,""]]:
		_board("burnt","burnt")
		_frame(C,["silence","eternity"])
		Sim.step(5)
		var m := Sim.machine_at(B,C)
		for i in (sample[0] + sample[1]):
			_mature(N[i],"life_power_fern" if i < sample[0] else "ember_power_crystal")
		_mature(N[4],"ember_power_crystal")
		if sample[0] + sample[1] < 4: _mature(N[3],"life_yield_herb")
		var preview := Sim.preview_extractor(B,C)
		check(preview.source_count == sample[0] + sample[1], "ignore diagonal, herb and empties")
		Sim.skip_cycle()
		if sample[5] == "":
			check(not preview.active and Sim.canister_records.is_empty() and m.cycles == 0, "zero sources idle")
			continue
		var kind: String = sample[5] + "_canister"
		var record := {"type":kind,"life_pips":sample[2],"ember_pips":sample[3],"impurity_pips":sample[4],"cell":[5,5],"biome":B,"cycle":1}
		check(preview.active and preview.canister_id == kind and preview.life_pips == sample[2] and preview.ember_pips == sample[3], "independent means " + str(sample))
		check(Sim.canister_records == [record] and Sim.count(kind) == 1, "production " + str(sample))
	_board()
	_terrain(N[2],"burnt")
	Land.restore_terrain({Land.parcel_key(B,N[0]):"vein_shallow", Land.parcel_key(B,N[1]):"vein_shallow"})
	_plant(N[2],"ember").merge({"species":"ember_power_crystal","level":1,"status":"growing"}, true)
	_frame(C,["silence","eternity"])
	Sim.step(5)
	var dilute := Sim.preview_extractor(B,C)
	check(dilute.source_count == 3 and dilute.life_pips == 0 and dilute.ember_pips == 0, "both means floor to zero")
	check(not dilute.active and dilute.canister_id == "", "dilute preview idle")
	Sim.skip_cycle()
	check(not Sim.inventory.has("") and Sim.canister_records.is_empty() and Sim.machine_at(B,C).cycles == 0, "no empty canister")
	check(Sim._pips(12,8) == {"life_pips":6,"ember_pips":4,"impurity_pips":0}, "proportional cap")

func _veins() -> void:
	_board("grass","oasis")
	Land.restore_terrain({Land.parcel_key(B,N[0]):"vein_shallow",Land.parcel_key(B,N[1]):"vein_ember_mix",
		Land.parcel_key(B,N[2]):"vein_rich",Land.parcel_key(B,N[3]):"vein_spring"})
	_frame(C,["silence","eternity"])
	Sim.step(5)
	var m := Sim.machine_at(B,C)
	m.efficiency_mult = 2
	var first := Sim.preview_extractor(B,C)
	check(first.life_pips == 2 and first.ember_pips == 0 and first.impurity_pips == 8, "floor each channel separately")
	Sim.skip_cycle()
	check(Sim.canister_records.size() == 2 and Land.get_parcel(B,N[2]).remaining == 5, "one draw for two cans")
	check(Land.get_parcel(B,N[3]).cooldown == 1 and Sim.preview_extractor(B,C).source_count == 3, "spring excluded for one cycle")
	Sim.skip_cycle()
	check(Land.get_parcel(B,N[3]).cooldown == 0 and Sim.preview_extractor(B,C).source_count == 4, "spring returns")
	Sim.step(80)
	check(Land.get_parcel(B,N[2]).land == "sheet_sand" and not Sim.energy_at(B,N[2]).valid, "rich exhausted at six")
	check(Sim.energy_at(B,N[0]).life_pips == 1 and Sim.energy_at(B,N[1]).ember_pips == 2, "permanent sources")
	_terrain(N[3],"oasis")
	var preview := Sim.preview_extractor(B,C)
	check(preview.source_count == 2 and preview.life_pips == 2 and preview.ember_pips == 1 and preview.impurity_pips == 7, "mixed vein and shallow mean")
	_terrain(N[0],"oasis")
	Sim.skip_cycle()
	check(Sim.latest_canister().life_pips == 3 and Sim.latest_canister().ember_pips == 2, "contamination preserved")
	_board("sand","oasis")
	Land.restore_terrain({Land.parcel_key(B,N[0]):"vein_spring"})
	_frame(C,["silence","eternity"])
	_terrain(Vector2i(5,3),"sand")
	_frame(Vector2i(5,3),["silence","eternity"])
	Sim.skip_cycle()
	check(Sim.canister_records.size() == 1 and Sim.latest_canister().cell == [5,5], "same spring cannot be drawn twice")
	Sim.skip_cycle()
	check(Sim.canister_records.size() == 1, "cooling spring alone gives no canister")

# Keep actual placement, timing and lock rules. Only the chosen site geometry is fixed.
func _site(kind: String) -> Dictionary:
	Sim.new_game(2026)
	Land.attachments.clear()
	var terrain := {}
	for y in range(1,10):
		for x in range(1,10): terrain[Land.parcel_key(D, Vector2i(x,y))] = "sheet_sand"
	var cluster: Array[Vector2i] = [C+Vector2i(1,1),C+Vector2i(2,1)]
	terrain[Land.parcel_key(D,cluster[0])] = "vein_spring"
	terrain[Land.parcel_key(D,cluster[1])] = "vein_rich"
	Land.restore_terrain(terrain)
	var site := {"type":kind,"cell":C,"biome":D,"cluster":cluster,"radius":int(Data.attachments[kind].radius),
		"stage":1,"tamed":false,"tame_progress":0,"dismantling":false,"shot_clock":0}
	Land.attachments[Land.parcel_key(D,C)] = site
	Land.rebuild_effects([])
	check(Sim.can_place_frame(D,C) != "" and Sim.can_plant_cultivation("life",D,C) != "" and not Land.clear_attachment(D,C), "attachment body protected")
	for cell: Vector2i in cluster:
		check(Land.get_parcel(D,cell).locked and not Sim.energy_at(D,cell).valid and Sim.can_place_frame(D,cell) == "", "bound cluster lock")
	return site

func _build(cell: Vector2i, kind := "collector") -> Dictionary:
	check(Sim.place_machine_frame(D,cell) == "", "site frame " + str(cell))
	for item: String in ["eternity","silence"]:
		if Data.machines[kind].deployment[item] > 0: check(Sim.inject_frame(D,cell,item) == "", "recipe " + item)
	Sim._tick_machine_frames(10)
	return Sim.machine_at(D,cell)

func _crop(cell: Vector2i, species: String) -> void:
	Land.restore_terrain({Land.parcel_key(D,cell):"sheet_grass"})
	check(Sim.plant_cultivation("life",D,cell) == "", "sow in influence")
	Sim.cultivation_at(D,cell).merge({"level":3,"species":species,"status":"maxed"},true)

func _save_reload() -> void:
	var path := "res://.godot/attachments-%d.json" % OS.get_process_id()
	var snapshot := Land.save_state()
	var machines := Sim.machines.duplicate(true)
	var records := Sim.canister_records.duplicate(true)
	var ticks := Sim.cycle
	check(Sim.save_game(path), "save attachment state")
	Sim.new_game(88)
	check(Sim.load_game(path), "load attachment state")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	check(Land.save_state() == snapshot and Sim.cycle == ticks, "identical sites, radii, cooldowns and warning cells")
	check(Sim.machines == machines and Sim.canister_records == records, "machine state and pips restored")

func _thorns() -> void:
	var a := _site("seabuckthorn")
	check(Land.influence(a).size() == 8 and Sim.preview_extractor(D,N[2]).source_count == 0, "wild radius one")
	check(Land.is_stabilized(D,N[0]) and not Land.seed_plot(D,N[0]), "rooted ground cannot advance")
	var one := _build(N[4])
	var two := _build(N[1])
	check(not Sim.start_dismantle(D,C), "adjacent collectors fail")
	Sim.remove_machine(two.uid)
	two = _build(N[6])
	Sim.skip_cycle()
	check(a.stage == 1 and Sim.start_dismantle(D,one.cell), "manual start at participating collector")
	one.paralyzed_cycles = 1
	Sim.skip_cycle()
	check(a.stage == 1 and a.dismantling, "paralysis pauses dismantling")
	Sim.skip_cycle()
	check(a.stage == 2 and a.radius == 2 and Land.influence(a).size() == 24, "thorn stress")
	for n in Land.influence(a):
		check(Land.get_parcel(D,n).locked and Land.is_stabilized(D,n), "spread")
	var life := Sim.count("life")
	Sim.skip_cycle()
	check(Land.attachments.is_empty() and Sim.count("life") == life+4, "shrub removal reward")
	check(Sim.energy_at(D,a.cluster[1]).valid and not Land.get_parcel(D,N[0]).locked, "shrub releases whole cluster")
	a = _site("seabuckthorn")
	one = _build(N[1])
	_build(N[2])
	# Prepare the outer ring before the second lock. Harvest a valid offering from a live vein.
	var ring := [Vector2i(3,3),Vector2i(4,3),Vector2i(5,3),Vector2i(6,3)]
	for cell: Vector2i in ring:
		Land.seed_plot(D,cell)
		Land.seed_plot(D,cell)
	Land.restore_terrain({"desert:1:2":"vein_rich","desert:2:1":"vein_spring"})
	_build(Vector2i(1,1),"extractor")
	check(Sim.start_dismantle(D,C), "start on body")
	Sim.skip_cycle()
	Sim.remove_machine(one.uid)
	check(not a.dismantling and a.stage == 2 and a.radius == 2, "crew lost, stressed radius retained")
	Sim.step(40.0)
	check(a.stage == 2 and not a.tamed and Sim.canister_records.size() == 3, "half dismantle holds")
	_save_reload()
	a = Land.attachment_at(D,C)
	check(a.radius == 2 and not a.dismantling and not Sim.tame_seabuckthorn(D,C), "cancelled state saved, incomplete offer rejected")
	var replacement := _build(N[1])
	for cell: Vector2i in ring:
		check(Sim.plant_cultivation("life",D,cell) == "", "plant on locked grass")
	Sim.skip_cycle()
	check(Sim.attachment_info(a).ready and not a.dismantling and Land.attachment_at(D,C) == a, "new pair cannot restart dismantling")
	check(Sim.attachment_info(a).yield_count == 4, "four differentiated yield plants")
	life = Sim.count("life")
	var cans := Sim.count("life_canister")
	var records := Sim.canister_records
	Sim.canister_records = [{"type":"life_canister","life_pips":1}]
	check(not Sim.tame_seabuckthorn(D,C) and Sim.count("life") == life, "one green cannot tame")
	Sim.canister_records = records
	Sim.inventory.life = 3
	check(not Sim.tame_seabuckthorn(D,C) and Sim.canister_records.size() == cans, "no canister lost if short on points")
	Sim.inventory.life = life
	check(Sim.tame_seabuckthorn(D,C) and not Sim.tame_seabuckthorn(D,C), "half dismantle to tame only once")
	check(Sim.count("life") == life-4 and Sim.count("life_canister") == cans-1 and Sim.canister_records.size() == cans-1, "consume offering")
	check(Sim.energy_at(D,C).life_pips == 5 and Sim.energy_at(D,C).valid and not Land.get_parcel(D,C).locked, "tamed energy")
	for cell: Vector2i in a.cluster:
		check(Land.get_parcel(D,cell).occupied and not Land.get_parcel(D,cell).locked and not Sim.energy_at(D,cell).valid and Sim.can_place_frame(D,cell) == "", "occupied but buildable")
	check(Land.is_stabilized(D,Vector2i(1,1)) and Land.is_stabilized(D,Vector2i(1,2)), "global aura")
	var extra := _build(Vector2i(8,8))
	check(Land.is_stabilized(D,Vector2i(8,7)), "aura follows new machine")
	Sim.remove_machine(extra.uid)
	check(not Land.is_stabilized(D,Vector2i(8,7)), "aura removed with machine")
	Sim.remove_machine(replacement.uid)
	_build(N[1],"extractor")
	check(Sim.preview_extractor(D,N[1]).life_pips == 5, "tamed shrub is directly extractable")
	_save_reload()
	check(Land.get_parcel(D,Vector2i(6,6)).occupied and Land.is_stabilized(D,Vector2i(1,2)), "loaded occupation and aura")

func _pods() -> void:
	var a := _site("crystalline_pod")
	var hit := _build(N[2])
	Sim.skip_cycle()
	check(not hit.was_paralyzed, "wild waits one cycle")
	Sim.skip_cycle()
	check(hit.was_paralyzed, "wild fires on second cycle")
	Sim.skip_cycle()
	check(not hit.was_paralyzed, "normal recovery after one cycle")
	a = _site("crystalline_pod")
	var west := C+Vector2i.LEFT*2
	var east := C+Vector2i.RIGHT*2
	var m := _build(west)
	var e := _build(east)
	var north := _build(C+Vector2i.UP*2)
	check(Land.influence(a).size() == 8 and north.cell not in Sim.attachment_info(a).collectors, "opposite arms only")
	_crop(N[0],"life_yield_herb")
	check(Sim.start_dismantle(D,C), "pod starts")
	Sim.skip_cycle()
	check(a.stage == 2 and not e.was_paralyzed, "pod stress")
	check(Sim.cancel_dismantle(D,C) and not a.dismantling and a.stage == 2, "cancel preserves pod stress")
	Sim.remove_machine(e.uid)
	e = _build(east)
	check(Sim.start_dismantle(D,east), "pod restarts only by hand")
	Sim.remove_machine(e.uid)
	check(not a.dismantling and a.stage == 2, "broken pair cancels pod removal")
	e = _build(east)
	Sim.skip_cycle()
	check(not a.dismantling and e.was_paralyzed and m.was_paralyzed, "rebuilding keeps pod enraged without restarting")
	check(Sim.start_dismantle(D,C), "resume enraged pod")
	var shield := _build(N[1])
	Sim.skip_cycle()
	check(a.stage == 2 and a.dismantling and shield.was_paralyzed and not m.was_paralyzed and e.was_paralyzed and north.was_paralyzed, "first machine stops ray, plants do not")
	check(Sim.place_machine_frame(D,N[2]) == "", "frame shield")
	var life := Sim.count("life")
	Sim.skip_cycle()
	check(north.was_paralyzed and shield.was_paralyzed and not e.was_paralyzed and Sim.frame_at(D,N[2]).stage == "empty", "angry pod fires every cycle, frame unharmed")
	check(Land.attachments.is_empty() and Sim.count("life") == life+6 and Sim.global_boost, "pod reward")
	check(Sim.energy_at(D,a.cluster[0]).valid and m.efficiency_mult == 2, "freed cluster and global boost")
	var prop := _build(Vector2i(8,8),"propagator")
	_save_reload()
	check(Sim.global_boost and Sim.machines[prop.uid].efficiency_mult == 2, "boost survives save")
	Sim.skip_cycle()
	var ground := Land.get_parcel(D,Vector2i(8,7))
	check(ground.land == "sheet_grass" and ground.stabilized and Sim.machines[north.uid].last_output.life == 8, "global double propagation and collection")
	check(not Sim.global_boost and Sim.machines[m.uid].efficiency_mult == 1, "boost expires")
	a = _site("crystalline_pod")
	_crop(N[0],"life_crown_tree")
	Land.seed_plot(D,N[0])
	Sim.step(40)
	check(a.tame_progress == 0 and not a.tamed, "one dual plant cannot count twice")
	_crop(N[3],"life_power_fern")
	Sim.skip_cycle()
	check(a.tame_progress == 1, "pod progress")
	Sim.remove_cultivation(D,N[3])
	check(a.tame_progress == 0, "uproot immediately breaks continuity")
	Sim.skip_cycle()
	check(a.tame_progress == 0, "broken streak resets")
	_crop(N[3],"life_power_fern")
	Sim.skip_cycle()
	_save_reload()
	a = Land.attachment_at(D,C)
	Sim.skip_cycle()
	check(a.tame_progress == 2 and a.tamed, "two consecutive cycles tame pod")
	for cell: Vector2i in a.cluster:
		var plot := Land.get_parcel(D,cell)
		check(plot.locked and not plot.occupied and not Sim.energy_at(D,cell).valid, "tamed pod keeps whole cluster locked")
	_save_reload()
	check(Land.get_parcel(D,a.cluster[1]).locked and not Sim.energy_at(D,a.cluster[1]).valid, "pod lock survives reload")
	north = _build(C+Vector2i.UP*2)
	e = _build(east)
	check(Sim.place_machine_frame(D,N[2]) == "", "friendly frame intercept")
	Sim.skip_cycle()
	check(north.last_output.life == 3, "friendly interval")
	Sim.skip_cycle()
	check(north.last_output.life == 6 and not north.was_paralyzed and e.last_efficiency == 1, "friendly boosts first hit only")
	Sim.skip_cycle()
	check(north.last_output.life == 3, "friendly bonus expires")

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
	Sim.skip_cycle()
	var machines := Sim.machines.duplicate(true)
	var records := Sim.canister_records.duplicate(true)
	var latest := Sim.latest_canister().duplicate(true)
	check(machines[1].cell == Vector2i(8,8) and machines[2].cell == Vector2i(2,2), "UIDs follow placement")
	check(records.size() == 2 and records[0].type == "life_canister" and latest.type == "ember_canister", "production follows UID")
	check(Sim.load_game(path), "resume simultaneous formation")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	Sim.step(3.75)
	Sim.skip_cycle()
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
	Sim.step(55)
	_frame(N[4],["silence"])
	_frame(N[5],["eternity","silence"])
	_plant(N[6],"life")
	Sim.active_biome = B
	Sim.camera_state = {"pan":[2.5,1.25],"zoom":12.0,"yaw":135.0,"top_down":true,"overlay":"power"}
	Sim.step(1.375)
	Sim.paused = true
	Sim.time_scale = 2.0
	var path := "res://.godot/sim-%d.json" % OS.get_process_id()
	var inventory := Sim.inventory.duplicate()
	var crops := Sim.cultivations.duplicate(true)
	var cans := Sim.canister_records.duplicate(true)
	var frames := Sim.machine_frames.duplicate(true)
	var wave := Land.tide_targets.duplicate(true)
	var machines := Sim.machines.duplicate(true)
	check(Sim.save_game(path), "save during warning")
	Sim.step(65)
	var reference := Land.save_state()
	var produced := Sim.canister_records.duplicate(true)
	Sim.new_game(7)
	check(Sim.load_game(path), "load")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	check(Sim.active_biome == B and Sim.inventory == inventory and Sim.canister_records == cans and Sim.canister_records[0].life_pips == 4, "inventory and exact contents")
	check(Sim.machine_frames == frames and Land.is_stabilized(B,N[6]), "frames and host stability")
	check(Sim.cultivations == crops and Sim.machines == machines and Land.tide_targets == wave, "occupants, timers, UID and warning")
	check(Sim.cycle == 4 and Sim.cycle_elapsed == 1.375 and Sim.time_scale == 2 and Sim.paused and Sim.camera_state.top_down, "clock and camera")
	Sim.step(3.625)
	check(Sim.frame_at(B,N[4]).stage == "forming" and Sim.machine_at(B,N[5]).type == "extractor", "both frame phases resume")
	Sim.step(61.375)
	check(Land.save_state() == reference and Sim.canister_records == produced and Sim.machines[m.uid].cycles == 6, "replay across forecast tide")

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
	check(not Land.has_attachment(B,Vector2i(3,2)) and not Land.is_stabilized(B,Vector2i(2,2)), "legacy bud does not grant stability")

	# Read older canisters once. Subsequent saves must only contain the seven current fields.
	old.version = 5
	old.canister_records = [{"item":"life_canister","life_pct":37.5,"ember_pct":12.5,"tide":9,"biome":B,"cell":[3,2]}]
	old.inventory.life_canister = 1
	file = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(old))
	file.close()
	check(Sim.load_game(path) and Sim.save_game(path), "upgrade existing inventory")
	var fresh: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	check(fresh.canister_records.size() == 1 and Sim.latest_canister() == {
		"type":"life_canister", "life_pips":4, "ember_pips":1, "impurity_pips":5, "biome":B, "cell":[3,2], "cycle":9
	}, "v5 canister now only has ten-slot data")
