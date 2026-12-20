extends Node
## Global simulation: natural cultivation (plants/ores), machine frames (Eternity/Silence injection),
## four-neighbor tidal machines, energy canister purity records, and save/load.

signal cultivations_changed(biome: String)
signal frames_changed(biome: String)
signal inventory_changed
signal stats_changed
signal machines_changed(biome: String)
signal machine_cycled(uid: int)
signal toast(text: String, color: Color)

const SAVE_PATH: String = "user://neo_currency_save.json"
const SAVE_VERSION: int = 5
const TUTORIAL_SEED := 2026
const TIME_EPSILON := 0.000000001

## Test-phase switch: stabilize the host plot when planting a cultivation so sand<->grass flips don't interrupt testing.
const AUTO_STABILIZE_CULTIVATION_HOST: bool = true

const FRAME_WINDOW_SECONDS: float = 5.0
const FRAME_FORM_SECONDS: float = 5.0

const DEFAULT_STARTING_INVENTORY := {
	"life": 12,
	"ember": 12,
	"eternity": 8,
	"silence": 8,
	"machine_frame": 6,
}

var running: bool = false
var tutorial_session := false
var active_biome: String = "forest"
var paused: bool = false
var time_scale: float = 1.0
var game_time: float = 0.0
var seed_value: int = 0

## Optional meta-progression starting loadout override (e.g. extra machine_frame brought into a run).
var external_loadout: Dictionary = {}

var inventory: Dictionary = {}
var cultivations: Dictionary = {}    # parcel_key -> Dictionary
var machine_frames: Dictionary = {}  # parcel_key -> Dictionary
var machines: Dictionary = {}        # uid -> Dictionary
var canister_records: Array = []     # Array[Dictionary]
var next_uid: int = 1
var _rate_time: float = 0.0

func _ready() -> void:
	Land.tide_finished.connect(_on_tide_finished)
	Land.riverbed_flooded.connect(_on_riverbed_flooded)

# ================================================================ lifecycle
func configure_loadout(loadout: Dictionary) -> void:
	external_loadout = loadout.duplicate(true)

func clear_loadout() -> void:
	external_loadout.clear()

func start_tutorial() -> void:
	new_game(TUTORIAL_SEED, true)

func new_game(seed_in: int, tutorial: bool = false, loadout: Dictionary = {}) -> void:
	tutorial_session = tutorial
	active_biome = "forest"
	seed_value = seed_in
	cultivations.clear()
	machine_frames.clear()
	machines.clear()
	canister_records.clear()
	Land.generate(seed_in)
	inventory = DEFAULT_STARTING_INVENTORY.duplicate()
	for source: Dictionary in [{} if tutorial else external_loadout, loadout]:
		for item_id: Variant in source:
			var id := str(item_id)
			if not DEFAULT_STARTING_INVENTORY.has(id): continue
			var amount := int(source[item_id])
			if amount > 0:
				inventory[id] = amount
			else:
				inventory.erase(id)
	next_uid = 1
	game_time = 0.0
	_rate_time = 0.0
	paused = false
	time_scale = 1.0
	running = true
	_emit_all()

func _emit_all() -> void:
	_refresh_machine_statuses()
	inventory_changed.emit()
	stats_changed.emit()
	for b: String in Data.biome_order:
		cultivations_changed.emit(b)
		frames_changed.emit(b)
		machines_changed.emit(b)

# ================================================================ helpers
func count(item: String) -> int:
	return int(inventory.get(item, 0))

func take_items(needs: Dictionary) -> void:
	for id: String in needs:
		inventory[id] = count(id) - int(needs[id])
		if int(inventory[id]) <= 0: inventory.erase(id)
	inventory_changed.emit()

func give_items(items_in: Dictionary) -> void:
	for id: String in items_in:
		if int(items_in[id]) <= 0: continue
		inventory[id] = count(id) + int(items_in[id])
	inventory_changed.emit()

func machine_at(biome: String, cell: Vector2i) -> Dictionary:
	for m: Dictionary in machines.values():
		if m.biome == biome and m.cell == cell: return m
	return {}

func machines_in(biome: String) -> Array:
	return machines.values().filter(func(m: Dictionary) -> bool: return m.biome == biome)

func cultivation_at(biome: String, cell: Vector2i) -> Dictionary:
	return cultivations.get(Land.parcel_key(biome, cell), {})

func frame_at(biome: String, cell: Vector2i) -> Dictionary:
	return machine_frames.get(Land.parcel_key(biome, cell), {})

func frames_in(biome: String) -> Array:
	return machine_frames.values().filter(func(f: Dictionary) -> bool: return str(f.biome) == biome)

func is_cell_occupied(biome: String, cell: Vector2i) -> bool:
	return not machine_at(biome, cell).is_empty() or not frame_at(biome, cell).is_empty() or not cultivation_at(biome, cell).is_empty()

func latest_canister() -> Dictionary:
	return {} if canister_records.is_empty() else canister_records[canister_records.size() - 1]

# ================================================================ natural cultivation
func can_plant_cultivation(line: String, biome: String, cell: Vector2i) -> String:
	if not Data.seedlings.has(line): return tr("Invalid machine site")
	if not Data.biomes.has(biome) or not Land.in_grid(cell): return tr("Choose a plot")
	if not machine_at(biome, cell).is_empty(): return tr("This plot already has a machine")
	if not frame_at(biome, cell).is_empty(): return tr("This plot already has a machine frame")
	if not cultivation_at(biome, cell).is_empty(): return tr("This plot already has a cultivation")
	if Land.has_attachment(biome, cell): return tr("Clear wild attachment first")
	if not Land.is_cultivable_land(biome, cell): return tr("Cannot cultivate on water or obstacle plots")
	var cost_item := str(Data.seedlings[line].get("cost_item", line))
	var cost_amount := int(Data.seedlings[line].get("cost_amount", 1))
	if count(cost_item) < cost_amount:
		return tr("Not enough Life points") if cost_item == "life" else tr("Not enough Ember points")
	return ""

func plant_cultivation(line: String, biome: String, cell: Vector2i) -> String:
	var reason := can_plant_cultivation(line, biome, cell)
	if reason != "": return reason
	var cost_item := str(Data.seedlings[line].get("cost_item", line))
	var cost_amount := int(Data.seedlings[line].get("cost_amount", 1))
	take_items({cost_item: cost_amount})
	var key := Land.parcel_key(biome, cell)
	Land.cleared[key] = true
	if AUTO_STABILIZE_CULTIVATION_HOST:
		Land.set_stabilized(biome, cell, true)
	cultivations[key] = {
		"biome": biome,
		"cell": [cell.x, cell.y],
		"line": line,
		"species": "",
		"level": 0,
		"status": "seedling",
	}
	_refresh_machine_statuses()
	cultivations_changed.emit(biome)
	return ""

func remove_cultivation(biome: String, cell: Vector2i) -> bool:
	var key := Land.parcel_key(biome, cell)
	if not cultivations.has(key): return false
	cultivations.erase(key)
	_refresh_machine_statuses()
	cultivations_changed.emit(biome)
	toast.emit(tr("Uprooted cultivation"), Color("d9c9a0"))
	return true

func evaluate_condition(cond: Dictionary, biome: String, cell: Vector2i, area: String) -> bool:
	if cond.is_empty(): return false
	if bool(cond.get("always", false)): return true
	if cond.has("all_of"):
		for sub: Variant in cond.all_of:
			if sub is Dictionary and not evaluate_condition(sub, biome, cell, area):
				return false
		return true
	if cond.has("any_of"):
		for sub: Variant in cond.any_of:
			if sub is Dictionary and evaluate_condition(sub, biome, cell, area):
				return true
		return false
	if cond.has("self_lands"):
		var p := Land.get_parcel(biome, cell)
		if p.is_empty(): return false
		var allowed: Array = cond.self_lands
		if not allowed.has(str(p.land)): return false
		if bool(cond.get("require_stabilized", false)) and not bool(p.stabilized): return false
		return true
	var neighbors := Land.machine_neighbors(cell, area)
	if cond.has("min_lands"):
		var spec: Dictionary = cond.min_lands
		var lands: Array = spec.get("lands", [])
		var need := int(spec.get("count", 1))
		var matched := 0
		for n: Vector2i in neighbors:
			var np := Land.get_parcel(biome, n)
			if not np.is_empty() and lands.has(str(np.land)):
				matched += 1
		return matched >= need
	if cond.has("min_attachment"):
		var spec: Dictionary = cond.min_attachment
		var att_name := str(spec.get("name", ""))
		var need := int(spec.get("count", 1))
		var matched := 0
		for n: Vector2i in neighbors:
			var np := Land.get_parcel(biome, n)
			if not np.is_empty() and str(np.get("attachment", "")) == att_name:
				matched += 1
		return matched >= need
	if cond.has("min_differentiated_line"):
		var spec: Dictionary = cond.min_differentiated_line
		var target_line := str(spec.get("line", ""))
		var need := int(spec.get("count", 1))
		var matched := 0
		for n: Vector2i in neighbors:
			var nc := cultivation_at(biome, n)
			if not nc.is_empty() and str(nc.get("line", "")) == target_line and int(nc.get("level", 0)) >= 1 and str(nc.get("species", "")) != "":
				matched += 1
		return matched >= need
	return false

func predict_differentiation(line: String, biome: String, cell: Vector2i) -> String:
	var candidates := Data.cultivations_for_line(line)
	for species_id: String in candidates:
		var def: Dictionary = Data.cultivations[species_id]
		var cond: Dictionary = def.get("conditions", {}).get("1", {})
		if evaluate_condition(cond, biome, cell, str(def.get("area", "self"))):
			return species_id
	return candidates[candidates.size() - 1] if not candidates.is_empty() else ""

func cultivation_next_condition_met(c: Dictionary) -> bool:
	if c.is_empty(): return false
	var species_id := str(c.get("species", ""))
	if species_id == "" or not Data.cultivations.has(species_id): return false
	var def: Dictionary = Data.cultivations[species_id]
	var level := int(c.get("level", 0))
	var max_lv := int(def.get("max_level", Data.cultivation_max_level))
	if level < 1 or level >= max_lv: return false
	var cond: Dictionary = def.get("conditions", {}).get(str(level + 1), {})
	var cell := Vector2i(int(c.cell[0]), int(c.cell[1]))
	return evaluate_condition(cond, str(c.biome), cell, str(def.get("area", "self")))

func cultivation_point_yield(c: Dictionary) -> int:
	if c.is_empty(): return 0
	var level := int(c.get("level", 0))
	var species_id := str(c.get("species", ""))
	if level < 1 or not Data.cultivations.has(species_id): return 0
	var table: Array = Data.cultivations[species_id].get("point_yield", [])
	if table.is_empty(): return 0
	return int(table[clampi(level - 1, 0, table.size() - 1)])

func cultivation_power_pct(c: Dictionary) -> float:
	if c.is_empty(): return 0.0
	var level := int(c.get("level", 0))
	var species_id := str(c.get("species", ""))
	if level < 1 or not Data.cultivations.has(species_id): return 0.0
	var table: Array = Data.cultivations[species_id].get("power_pct", [])
	if table.is_empty(): return 0.0
	return float(table[clampi(level - 1, 0, table.size() - 1)])

func _sorted_cultivation_keys() -> Array[String]:
	var result: Array[String] = []
	for b: String in Data.biome_order:
		for y in range(Land.GRID):
			for x in range(Land.GRID):
				var key := Land.parcel_key(b, Vector2i(x, y))
				if cultivations.has(key):
					result.append(key)
	return result

func _resolve_cultivations_on_tide() -> void:
	var ordered := _sorted_cultivation_keys()
	var seedlings_to_differentiate: Array[String] = []
	var adults_to_evaluate: Array[String] = []
	for key: String in ordered:
		var c: Dictionary = cultivations[key]
		if int(c.get("level", 0)) <= 0 or str(c.get("species", "")) == "":
			seedlings_to_differentiate.append(key)
		else:
			adults_to_evaluate.append(key)
	var touched: Dictionary = {}
	# Pass 3a: Lv.0 undifferentiated seedlings/germs differentiate to Lv.1.
	for key: String in seedlings_to_differentiate:
		var c: Dictionary = cultivations[key]
		var cell := Vector2i(int(c.cell[0]), int(c.cell[1]))
		var species_id := predict_differentiation(str(c.line), str(c.biome), cell)
		if species_id == "": continue
		c.species = species_id
		c.level = 1
		c.status = "growing"
		touched[str(c.biome)] = true
	# Pass 3b: Existing Lv.1+ differentiated cultivations evaluate next-level condition.
	for key: String in adults_to_evaluate:
		var c: Dictionary = cultivations[key]
		var species_id := str(c.get("species", ""))
		if not Data.cultivations.has(species_id): continue
		var def: Dictionary = Data.cultivations[species_id]
		var max_lv := int(def.get("max_level", Data.cultivation_max_level))
		var level := int(c.get("level", 1))
		if level >= max_lv:
			c.status = "maxed"
			continue
		if cultivation_next_condition_met(c):
			c.level = level + 1
			c.status = "maxed" if int(c.level) >= max_lv else "growing"
		else:
			c.status = "stagnant"
		touched[str(c.biome)] = true
	for b: String in touched:
		cultivations_changed.emit(b)

# ================================================================ machine frames
func frame_target_for(eternity_pts: int, silence_pts: int) -> String:
	for id: String in Data.machine_order:
		var recipe: Dictionary = Data.machines[id].deployment
		if recipe.eternity == eternity_pts and recipe.silence == silence_pts: return id
	return ""

func can_place_frame(biome: String, cell: Vector2i) -> String:
	if not Data.biomes.has(biome) or not Land.in_grid(cell): return tr("Choose a plot")
	if not machine_at(biome, cell).is_empty(): return tr("This plot already has a machine")
	if not frame_at(biome, cell).is_empty(): return tr("This plot already has a machine frame")
	if not cultivation_at(biome, cell).is_empty(): return tr("This plot already has a cultivation")
	if Land.has_attachment(biome, cell): return tr("Clear wild attachment first")
	if not Land.is_machine_site_terrain(biome, cell, 1):
		var p := Land.get_parcel(biome, cell)
		if p.is_empty(): return tr("Invalid machine site")
		if Land.is_river_terrain(str(p.land)) or str(p.land) == "sheet_oasis":
			return tr("Cannot place frame on water or obstacle plots")
		return tr("Requires ground support %d") % 1
	if count("machine_frame") < 1: return tr("Not enough Machine Frames")
	return ""

func place_machine_frame(biome: String, cell: Vector2i) -> String:
	var reason := can_place_frame(biome, cell)
	if reason != "": return reason
	take_items({"machine_frame": 1})
	var key := Land.parcel_key(biome, cell)
	Land.cleared[key] = true
	machine_frames[key] = {
		"biome": biome,
		"cell": [cell.x, cell.y],
		"eternity": 0,
		"silence": 0,
		"stage": "empty",
		"remaining": 0.0,
		"target": "",
	}
	frames_changed.emit(biome)
	return ""

func can_inject_frame(biome: String, cell: Vector2i, tech: String) -> String:
	if tech not in ["eternity", "silence"]: return tr("Invalid machine site")
	if not Data.biomes.has(biome) or not Land.in_grid(cell): return tr("Choose a plot")
	var f := frame_at(biome, cell)
	if f.is_empty(): return tr("No machine frame on this plot")
	if str(f.get("stage", "")) == "forming": return tr("Machine frame is already forming")
	if int(f.get(tech, 0)) >= 1: return tr("This technology has already been injected")
	if count(tech) < 1:
		return tr("Not enough Eternity points") if tech == "eternity" else tr("Not enough Silence points")
	return ""

func inject_frame(biome: String, cell: Vector2i, tech: String) -> String:
	var reason := can_inject_frame(biome, cell, tech)
	if reason != "": return reason
	var key := Land.parcel_key(biome, cell)
	var f: Dictionary = machine_frames[key]
	take_items({tech: 1})
	f[tech] = int(f.get(tech, 0)) + 1
	f.target = frame_target_for(int(f.eternity), int(f.silence))
	f.erase("blocked")
	if int(f.eternity) >= 1 and int(f.silence) >= 1:
		f.stage = "forming"
		f.remaining = FRAME_FORM_SECONDS
	else:
		f.stage = "window"
		f.remaining = FRAME_WINDOW_SECONDS
	frames_changed.emit(biome)
	return ""

func remove_machine_frame(biome: String, cell: Vector2i) -> bool:
	var key := Land.parcel_key(biome, cell)
	if not machine_frames.has(key): return false
	var f: Dictionary = machine_frames[key]
	machine_frames.erase(key)
	var refund: Dictionary = {"machine_frame": 1}
	if int(f.get("eternity", 0)) > 0:
		refund["eternity"] = int(f.eternity)
	if int(f.get("silence", 0)) > 0:
		refund["silence"] = int(f.silence)
	give_items(refund)
	toast.emit(tr("Dismantled frame (refunded %s)") % Data.counts_text(refund), Color("d9c9a0"))
	stats_changed.emit()
	frames_changed.emit(biome)
	return true

func _tick_machine_frames(dt: float) -> void:
	if dt < 0.0: return
	for key: String in machine_frames.keys():
		if not machine_frames.has(key): continue
		var f: Dictionary = machine_frames[key]
		if str(f.stage) == "empty": continue
		var budget := dt
		while true:
			var remaining := float(f.remaining)
			if remaining - budget > TIME_EPSILON:
				f.remaining = remaining - budget
				break
			budget = maxf(0.0, budget - remaining)
			if str(f.stage) == "window":
				f.stage = "forming"
				f.remaining = FRAME_FORM_SECONDS
				f.target = frame_target_for(int(f.eternity), int(f.silence))
				frames_changed.emit(str(f.biome))
				continue
			# stage == "forming"
			var cell := Vector2i(int(f.cell[0]), int(f.cell[1]))
			var target := str(f.target)
			var blocked := machine_site_reason(target, str(f.biome), cell)
			if not machine_at(str(f.biome), cell).is_empty():
				blocked = tr("This plot already has a machine")
			if blocked != "":
				f.remaining = 0.0
				if str(f.get("blocked", "")) != blocked:
					f.blocked = blocked
					frames_changed.emit(str(f.biome))
				break
			machine_frames.erase(key)
			var m := _make_machine(target, str(f.biome), cell, next_uid)
			next_uid += 1
			machines[m.uid] = m
			_refresh_machine_statuses()
			machines_changed.emit(str(f.biome))
			frames_changed.emit(str(f.biome))
			break

func frame_text(f: Dictionary) -> String:
	var zh := Settings.language == "zh_CN"
	var stage := str(f.get("stage", "empty"))
	var rem := float(f.get("remaining", 0.0))
	var target := str(f.get("target", ""))
	var target_name := str(Data.machines.get(target, {}).get("name", target))
	if f.has("blocked"):
		return ("%s待落成 · %s" if zh else "%s ready · %s") % [target_name, str(f.blocked)]
	match stage:
		"empty":
			return "机器框架 · 待注入永恒/静默" if zh else "Machine Frame · Ready for Eternity/Silence"
		"window":
			return ("追加窗口 %.1fs · 预计→%s" if zh else "Window %.1fs · -> %s") % [rem, target_name]
		"forming":
			return ("成型读条 %.1fs · %s" if zh else "Forming %.1fs · %s") % [rem, target_name]
	return ""

# ================================================================ machines
func machine_site_reason(id: String, biome: String, cell: Vector2i) -> String:
	var p := Land.get_parcel(biome, cell)
	var def: Dictionary = Data.machines.get(id, {})
	if p.is_empty() or def.is_empty(): return tr("Invalid machine site")
	var min_support := int(def.get("support", 1))
	if not Land.is_machine_site_terrain(biome, cell, min_support):
		if Land.is_river_terrain(str(p.land)) or str(p.land) == "sheet_oasis":
			return tr("Cannot place frame on water or obstacle plots")
		return tr("Requires ground support %d") % min_support
	return ""

func _make_machine(machine_id: String, biome: String, cell: Vector2i, uid: int) -> Dictionary:
	return {
		"uid": uid,
		"type": machine_id,
		"biome": biome,
		"cell": cell,
		"enabled": true,
		"status": tr("Waiting for tide"),
		"cycles": 0,
		"last_output": {},
		"last_canister": {},
	}

func remove_machine(uid: int) -> void:
	if not machines.has(uid): return
	var m: Dictionary = machines[uid]
	var def: Dictionary = Data.machines[m.type]
	machines.erase(uid)
	give_items({"machine_frame": 1})
	toast.emit(tr("Dismantled %s (+1 Machine Frame)") % def.name, Color("d9c9a0"))
	stats_changed.emit()
	machines_changed.emit(m.biome)

func toggle_enabled(uid: int) -> void:
	if machines.has(uid):
		machines[uid].enabled = not machines[uid].enabled
		_refresh_machine_statuses()
		machines_changed.emit(machines[uid].biome)

func _on_riverbed_flooded(biome: String, cell: Vector2i) -> void:
	if not Land.ENABLE_RIVER_TIDE_FLOW: return
	var m := machine_at(biome, cell)
	if not m.is_empty():
		machines.erase(m.uid)
		machines_changed.emit(biome)
	var key := Land.parcel_key(biome, cell)
	if machine_frames.has(key):
		machine_frames.erase(key)
		frames_changed.emit(biome)

func preview_propagator(biome: String, cell: Vector2i) -> Dictionary:
	var neighbors := Land.machine_neighbors(cell, "adjacent")
	var modifiable := 0
	for n: Vector2i in neighbors:
		if Land.is_modifiable_land(biome, n):
			modifiable += 1
	return {"modifiable": modifiable, "total_neighbors": neighbors.size()}

func preview_collector(biome: String, cell: Vector2i) -> Dictionary:
	var neighbors := Land.machine_neighbors(cell, "adjacent")
	var life_gain := 0
	var ember_gain := 0
	var sources := 0
	for n: Vector2i in neighbors:
		var c := cultivation_at(biome, n)
		var amount := cultivation_point_yield(c)
		if amount <= 0: continue
		sources += 1
		if str(c.line) == "life":
			life_gain += amount
		elif str(c.line) == "ember":
			ember_gain += amount
	return {"life": life_gain, "ember": ember_gain, "sources": sources}

func preview_extractor(biome: String, cell: Vector2i) -> Dictionary:
	var neighbors := Land.machine_neighbors(cell, "adjacent")
	var source_count := 0
	var life_sources := 0
	var ember_sources := 0
	var raw_life := 0.0
	var raw_ember := 0.0
	for n: Vector2i in neighbors:
		var c := cultivation_at(biome, n)
		var pct := cultivation_power_pct(c)
		if pct <= 0.0: continue
		source_count += 1
		if str(c.line) == "life":
			life_sources += 1
			raw_life += pct
		elif str(c.line) == "ember":
			ember_sources += 1
			raw_ember += pct
	var active := source_count >= 2
	var penalty := 0.5 * minf(raw_life, raw_ember)
	var life_pct := maxf(0.0, raw_life - penalty)
	var ember_pct := maxf(0.0, raw_ember - penalty)
	var impurity_pct := maxf(0.0, 100.0 - life_pct - ember_pct)
	var canister_id := "mixed_canister"
	if life_pct > ember_pct:
		canister_id = "life_canister"
	elif ember_pct > life_pct:
		canister_id = "ember_canister"
	return {
		"source_count": source_count,
		"life_sources": life_sources,
		"ember_sources": ember_sources,
		"raw_life": raw_life,
		"raw_ember": raw_ember,
		"penalty": penalty,
		"life_pct": life_pct,
		"ember_pct": ember_pct,
		"impurity_pct": impurity_pct,
		"active": active,
		"canister_id": canister_id,
		"canister_name": Data.item_name(canister_id),
	}

func _refresh_machine_statuses() -> void:
	for m: Dictionary in machines.values():
		if not bool(m.enabled):
			m.status = tr("Paused")
			continue
		if str(m.type) == "extractor":
			var preview := preview_extractor(str(m.biome), m.cell)
			m.status = tr("Waiting for tide") if bool(preview.active) else tr("Standby (need ≥2 power sources)")
		else:
			m.status = tr("Waiting for tide")

# ================================================================ tick & tide resolution
func _process(delta: float) -> void:
	if not running or paused: return
	step(delta, time_scale)

func step(delta: float, rate: float = 1.0) -> void:
	Land.tick(delta, rate, _advance_world)

func _advance_world(dt: float) -> void:
	# Slice at frame phase transitions so large steps match per-frame ticking.
	var remaining := dt
	while remaining > 0.0:
		var interval := remaining
		for key: String in machine_frames:
			var f: Dictionary = machine_frames[key]
			if str(f.stage) == "empty": continue
			var phase_left := float(f.remaining)
			if phase_left > TIME_EPSILON:
				interval = minf(interval, phase_left)
		game_time += interval
		_tick_machine_frames(interval)
		_rate_time += interval
		if _rate_time >= 1.0:
			_rate_time = fmod(_rate_time, 1.0)
			stats_changed.emit()
		remaining = maxf(0.0, remaining - interval)

func _on_tide_finished() -> void:
	# Exact post-tide order after Land Steps 1 (flips) & 2 (oasis watering):
	# Step 3: Cultivations differentiate (Lv.0 -> Lv.1) and upgrade/stagnate (Lv.1+ -> Lv.3).
	_resolve_cultivations_on_tide()
	# Step 4: Machines settle once in deterministic order: propagator -> collector -> extractor (UID asc).
	_resolve_machines_on_tide()
	_refresh_machine_statuses()
	stats_changed.emit()

func _resolve_machines_on_tide() -> void:
	for machine_type: String in Data.machine_order:
		var uids: Array[int] = []
		for uid: int in machines:
			var m: Dictionary = machines[uid]
			if bool(m.enabled) and str(m.type) == machine_type:
				uids.append(uid)
		uids.sort()
		for uid: int in uids:
			if machines.has(uid):
				_activate_machine(machines[uid])

func _activate_machine(m: Dictionary) -> void:
	m.last_output = {}
	match str(m.type):
		"propagator":
			var neighbors := Land.machine_neighbors(m.cell, "adjacent")
			var seeded := 0
			for cell: Vector2i in neighbors:
				if Land.seed_plot(str(m.biome), cell):
					seeded += 1
			m.cycles = int(m.cycles) + seeded
			if seeded > 0:
				machine_cycled.emit(int(m.uid))
		"collector":
			var preview := preview_collector(str(m.biome), m.cell)
			var out: Dictionary = {}
			if int(preview.life) > 0: out["life"] = int(preview.life)
			if int(preview.ember) > 0: out["ember"] = int(preview.ember)
			if not out.is_empty():
				var total := int(preview.life) + int(preview.ember)
				m.cycles = int(m.cycles) + total
				m.last_output = out
				give_items(out)
				machine_cycled.emit(int(m.uid))
		"extractor":
			var preview := preview_extractor(str(m.biome), m.cell)
			if not bool(preview.active):
				m.status = tr("Standby (need ≥2 power sources)")
				machines_changed.emit(str(m.biome))
				return
			var canister_id := str(preview.canister_id)
			var record := {
				"item": canister_id,
				"name": Data.item_name(canister_id),
				"life_pct": float(preview.life_pct),
				"ember_pct": float(preview.ember_pct),
				"impurity_pct": float(preview.impurity_pct),
				"biome": str(m.biome),
				"cell": [m.cell.x, m.cell.y],
				"uid": int(m.uid),
				"tide": Land.tide_count,
			}
			m.last_canister = record
			canister_records.append(record)
			m.cycles = int(m.cycles) + 1
			m.last_output = {canister_id: 1}
			give_items(m.last_output)
			machine_cycled.emit(int(m.uid))
	machines_changed.emit(str(m.biome))

# ================================================================ save / load
func save_game(path: String = SAVE_PATH) -> bool:
	if tutorial_session: return false
	var ms: Array = []
	for m: Dictionary in machines.values():
		ms.append({
			"uid": int(m.uid),
			"type": str(m.type),
			"biome": str(m.biome),
			"cell": [m.cell.x, m.cell.y],
			"enabled": bool(m.enabled),
			"cycles": int(m.cycles),
			"last_output": m.get("last_output", {}),
			"last_canister": m.get("last_canister", {}),
		})
	var data: Dictionary = {
		"version": SAVE_VERSION,
		"seed": str(seed_value),
		"terrain_generator": Land.generation_version,
		"time": game_time,
		"active_biome": active_biome,
		"inventory": inventory,
		"cultivations": cultivations,
		# Equal completion times use placement order. JSON object keys are sorted.
		"machine_frames": machine_frames.values(),
		"machines": ms,
		"canister_records": canister_records,
		"next_uid": next_uid,
		"stabilized_cells": Land.stabilized_cells,
		"terrain_overrides": Land.terrain_overrides,
		"tide_state": Land.tide_state,
		"tide_elapsed": Land.tide_elapsed,
		"tide_count": Land.tide_count,
		"cleared_attachments": Land.cleared,
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null: return false
	f.store_string(JSON.stringify(data, "\t", true, true))
	f.close()
	toast.emit(tr("Game saved"), Color("b8e08a"))
	return true

static func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)

# JSON numbers parse as floats. Restore integer identity and coordinates too.
func _restore_canister(raw: Dictionary) -> Dictionary:
	if raw.is_empty(): return {}
	var result := raw.duplicate(true)
	for field: String in ["uid", "tide"]:
		if result.has(field): result[field] = int(result[field])
	if result.has("cell"): result.cell = [int(result.cell[0]), int(result.cell[1])]
	return result

func load_game(path: String = SAVE_PATH) -> bool:
	if tutorial_session: return false
	if not FileAccess.file_exists(path): return false
	var source := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(source)
	if not parsed is Dictionary: return false
	var d: Dictionary = parsed
	if not d.has("seed") or int(d.get("version", 1)) > SAVE_VERSION: return false
	if d.seed is float:
		# Legacy JSON numbers lose bits above 2^53. Read the original integer token.
		var token := RegEx.create_from_string(r'"seed"\s*:\s*(-?[0-9]+)(?:\.0+)?(?=\s*[,}])').search(source)
		if token == null: return false
		d.seed = token.get_string(1)
	if not d.seed is String or not d.seed.is_valid_int(): return false
	active_biome = d.get("active_biome", "forest")
	if not Data.biomes.has(active_biome): active_biome = "forest"
	seed_value = int(d.seed)
	Land.generate(seed_value, int(d.get("terrain_generator", Land.GENERATOR_VERSION)))
	Land.restore_terrain(d.get("terrain_overrides", {}))
	Land.stabilized_cells = {}
	var raw_stab: Variant = d.get("stabilized_cells", {})
	if raw_stab is Dictionary:
		for k: Variant in raw_stab:
			if bool(raw_stab[k]):
				Land.stabilized_cells[str(k)] = true
	Land.cleared = {}
	var raw_cleared: Variant = d.get("cleared_attachments", {})
	if raw_cleared is Dictionary:
		for k: Variant in raw_cleared:
			if bool(raw_cleared[k]):
				Land.cleared[str(k)] = true
	Land.tide_state = d.get("tide_state", {}).duplicate(true) if d.get("tide_state", {}) is Dictionary else {}
	Land.tide_elapsed = float(d.get("tide_elapsed", 0.0))
	if not Land.tide_state.is_empty():
		Land.tide_elapsed = 0.0
		Land.tide_state.row = int(Land.tide_state.row)
		Land.tide_state.edge = int(Land.tide_state.edge)
	Land.tide_count = int(d.get("tide_count", 0))
	Land._cache.clear()
	game_time = float(d.get("time", 0.0))
	_rate_time = 0.0
	inventory = {"machine_frame": 6, "silence": 8, "eternity": 8} if int(d.get("version", 1)) < SAVE_VERSION else {}
	var raw_inv: Variant = d.get("inventory", {})
	if raw_inv is Dictionary:
		for k: Variant in raw_inv:
			var id := str(k)
			if Data.items.has(id) and int(raw_inv[k]) > 0:
				inventory[id] = int(raw_inv[k])
	machines.clear()
	next_uid = maxi(1, int(d.get("next_uid", 1)))
	for raw: Variant in d.get("machines", []):
		if not raw is Dictionary: continue
		var mtype := str(raw.get("type", ""))
		var mbiome := str(raw.get("biome", ""))
		if not Data.machines.has(mtype) or not Data.biomes.has(mbiome): continue
		var coords: Variant = raw.get("cell", [])
		if not coords is Array or coords.size() != 2: continue
		var cell := Vector2i(int(coords[0]), int(coords[1]))
		var uid := int(raw.get("uid", 0))
		if not Land.is_machine_site_terrain(mbiome, cell) or uid < 1 or machines.has(uid) or not machine_at(mbiome, cell).is_empty(): continue
		var m := _make_machine(mtype, mbiome, cell, uid)
		next_uid = maxi(next_uid, uid + 1)
		m.enabled = bool(raw.get("enabled", true))
		m.cycles = int(raw.get("cycles", 0))
		if raw.get("last_output") is Dictionary:
			for id: String in raw.last_output: m.last_output[id] = int(raw.last_output[id])
		if raw.get("last_canister") is Dictionary: m.last_canister = _restore_canister(raw.last_canister)
		machines[m.uid] = m
		Land.cleared[Land.parcel_key(mbiome, cell)] = true
	var crops: Dictionary = d.get("cultivations", {})
	if int(d.get("version", 1)) < SAVE_VERSION:
		for bud: Dictionary in d.get("life_growth", {}).values():
			var coords: Array = bud.get("cell", [])
			if coords.size() != 2 or not Data.biomes.has(bud.get("biome")): continue
			var cell := Vector2i(int(coords[0]), int(coords[1]))
			if not Land.is_cultivable_land(bud.biome, cell) or not machine_at(bud.biome, cell).is_empty(): continue
			crops[Land.parcel_key(bud.biome, cell)] = {"cell": coords, "biome": bud.biome, "line": "life"}
			if AUTO_STABILIZE_CULTIVATION_HOST: Land.set_stabilized(bud.biome, cell)
	_restore_cultivations(crops)
	_restore_machine_frames(d.get("machine_frames", []))
	canister_records.clear()
	var raw_cans: Variant = d.get("canister_records", [])
	if raw_cans is Array:
		for entry: Variant in raw_cans:
			if entry is Dictionary and Data.items.has(str(entry.get("item", ""))):
				canister_records.append(_restore_canister(entry))
	Land._cache.clear()
	for b: String in Data.biome_order:
		Land.parcels_changed.emit(b)
	paused = false
	time_scale = 1.0
	running = true
	_emit_all()
	return true

func _restore_cultivations(saved: Variant) -> void:
	cultivations.clear()
	if not saved is Dictionary: return
	for raw: Variant in saved.values():
		if not raw is Dictionary: continue
		var biome := str(raw.get("biome", ""))
		var coords: Variant = raw.get("cell", [])
		if not Data.biomes.has(biome) or not coords is Array or coords.size() != 2: continue
		var cell := Vector2i(int(coords[0]), int(coords[1]))
		if not Land.is_cultivable_land(biome, cell) or not machine_at(biome, cell).is_empty(): continue
		var line := str(raw.get("line", ""))
		if not Data.seedlings.has(line): continue
		var species := str(raw.get("species", ""))
		var level := int(raw.get("level", 0))
		if level > 0 and Data.cultivations.get(species, {}).get("line") != line: continue
		var max_lv := int(Data.cultivations.get(species, {}).get("max_level", Data.cultivation_max_level))
		level = clampi(level, 0, max_lv)
		var status := str(raw.get("status", "seedling" if level == 0 else ("maxed" if level >= max_lv else "growing")))
		if status not in ["seedling", "growing", "stagnant", "maxed"]:
			status = "seedling" if level == 0 else ("maxed" if level >= max_lv else "growing")
		var key := Land.parcel_key(biome, cell)
		cultivations[key] = {
			"biome": biome,
			"cell": [cell.x, cell.y],
			"line": line,
			"species": species if level > 0 else "",
			"level": level,
			"status": status,
		}
		Land.cleared[key] = true

func _restore_machine_frames(saved: Variant) -> void:
	machine_frames.clear()
	if saved is Dictionary: saved = saved.values() # Legacy saves kept a parcel map.
	if not saved is Array: return
	for raw: Variant in saved:
		if not raw is Dictionary: continue
		var biome := str(raw.get("biome", ""))
		var coords: Variant = raw.get("cell", [])
		if not Data.biomes.has(biome) or not coords is Array or coords.size() != 2: continue
		var cell := Vector2i(int(coords[0]), int(coords[1]))
		var key := Land.parcel_key(biome, cell)
		if not Land.is_machine_site_terrain(biome, cell) or not machine_at(biome, cell).is_empty() or cultivations.has(key): continue
		var et := clampi(int(raw.get("eternity", 0)), 0, 1)
		var si := clampi(int(raw.get("silence", 0)), 0, 1)
		var stage := str(raw.get("stage", "empty"))
		if stage not in ["empty", "window", "forming"]:
			stage = "empty" if (et == 0 and si == 0) else "forming"
		var max_time := FRAME_WINDOW_SECONDS if stage == "window" else (FRAME_FORM_SECONDS if stage == "forming" else 0.0)
		var rem := clampf(float(raw.get("remaining", 0.0)), 0.0, max_time)
		var target := frame_target_for(et, si)
		if stage != "empty" and target == "":
			stage = "empty"
			rem = 0.0
		var f := {
			"biome": biome,
			"cell": [cell.x, cell.y],
			"eternity": et,
			"silence": si,
			"stage": stage,
			"remaining": rem,
			"target": target,
		}
		if raw.has("blocked"):
			f["blocked"] = str(raw.blocked)
		machine_frames[key] = f
		Land.cleared[key] = true
	_tick_machine_frames(0.0)
