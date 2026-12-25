extends Node
## World time is sliced at frame deadlines and at the shared cycle boundary.

signal saving
signal cycle_finished(number: int)
signal pod_fired(origin: Vector2i, ends: Array, boost: bool)
signal cultivations_changed(biome: String)
signal frames_changed(biome: String)
signal inventory_changed
signal stats_changed
signal machines_changed(biome: String)
signal machines_worked(uids: Array)
signal toast(text: String, color: Color)

const SAVE_PATH: String = "user://neo_currency_save.json"
const SAVE_VERSION: int = 6
const CYCLE_SECONDS := 20.0
const TUTORIAL_SEED := 2026
const TIME_EPSILON := 0.000000001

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
var active_biome: String = "desert"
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
var cycle := 1
var cycle_elapsed := 0.0
var global_boost := false
var camera_state: Dictionary = {}

# ================================================================ lifecycle
func configure_loadout(loadout: Dictionary) -> void:
	external_loadout = loadout.duplicate(true)

func clear_loadout() -> void:
	external_loadout.clear()

func start_tutorial() -> void:
	new_game(TUTORIAL_SEED, true)

func new_game(seed_in: int, tutorial: bool = false, loadout: Dictionary = {}) -> void:
	tutorial_session = tutorial
	active_biome = "desert"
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
	cycle = 1
	cycle_elapsed = 0.0
	global_boost = false
	camera_state = {}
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
	for uid: int in machines:
		var m: Dictionary = machines[uid]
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

func _plot_block_reason(biome: String, cell: Vector2i) -> String:
	if not Data.biomes.has(biome) or not Land.in_grid(cell): return tr("Choose a plot")
	if not machine_at(biome, cell).is_empty(): return tr("This plot already has a machine")
	if not frame_at(biome, cell).is_empty(): return tr("This plot already has a machine frame")
	if not cultivation_at(biome, cell).is_empty(): return tr("This plot already has a cultivation")
	if Land.has_attachment(biome, cell): return tr("Clear wild attachment first")
	return ""

# ================================================================ natural cultivation
func can_plant_cultivation(line: String, biome: String, cell: Vector2i) -> String:
	if biome == "desert" and (line != "life" or not Land.is_cultivable_land(biome, cell)):
		return tr("Desert needs Life on Grass")
	if not Data.seedlings.has(line): return tr("Invalid machine site")
	var blocked := _plot_block_reason(biome, cell)
	if blocked != "": return blocked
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
	_erase_cultivation(key)
	_refresh_machine_statuses()
	cultivations_changed.emit(biome)
	toast.emit(tr("Uprooted cultivation"), Color("d9c9a0"))
	return true

func _erase_cultivation(key: String) -> void:
	var crop: Dictionary = cultivations[key]
	var cell := Vector2i(crop.cell[0], crop.cell[1])
	cultivations.erase(key)
	# A broken pair cannot be replaced between settlements to preserve a streak.
	for a: Dictionary in Land.attachments.values():
		if a.biome != crop.biome or a.tamed or a.tame_progress == 0: continue
		if cell in Land.influence(a) and not attachment_info(a).can_tame:
			a.tame_progress = 0
			Land.mark_dirty(a.biome, a.cell)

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

func _plant_value(c: Dictionary, field: String) -> int:
	var level := int(c.get("level", 0))
	if level < 1: return 0
	var table: Array = Data.cultivations.get(c.species, {}).get(field, [])
	return int(table[level - 1]) if level <= table.size() else 0

func cultivation_point_yield(c: Dictionary) -> int:
	return _plant_value(c, "point_yield")

func _resolve_cultivations() -> Dictionary:
	var seedlings := {}
	var adults: Array[Dictionary] = []
	var changed := {}
	# All seedlings see the same adult population, independent of planting or save order.
	for key: String in cultivations:
		var c: Dictionary = cultivations[key]
		if c.level == 0:
			seedlings[key] = predict_differentiation(c.line, c.biome, Vector2i(c.cell[0], c.cell[1]))
		elif c.status != "maxed":
			adults.append(c)
	for key: String in seedlings:
		var c: Dictionary = cultivations[key]
		c.species = seedlings[key]
		c.level = 1
		c.status = "growing"
		changed[c.biome] = true
	for c in adults:
		if cultivation_next_condition_met(c):
			c.level += 1
			c.status = "maxed" if c.level >= Data.cultivations[c.species].max_level else "growing"
		elif c.status != "stagnant":
			c.status = "stagnant"
		else:
			continue
		changed[c.biome] = true
	return changed

# ================================================================ machine frames
func frame_target_for(eternity_pts: int, silence_pts: int) -> String:
	for id: String in Data.machine_order:
		var recipe: Dictionary = Data.machines[id].deployment
		if recipe.eternity == eternity_pts and recipe.silence == silence_pts: return id
	return ""

func can_place_frame(biome: String, cell: Vector2i) -> String:
	var blocked := _plot_block_reason(biome, cell)
	if blocked != "": return blocked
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
	var changed := {}
	var formed := {}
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
				changed[f.biome] = true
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
					changed[f.biome] = true
				break
			machine_frames.erase(key)
			var m := _make_machine(target, str(f.biome), cell, next_uid)
			next_uid += 1
			machines[m.uid] = m
			formed[f.biome] = true
			changed[f.biome] = true
			break
	if not formed.is_empty():
		Land.rebuild_effects(machines.values())
		_refresh_machine_statuses()
	for b: String in formed: machines_changed.emit(b)
	for b: String in changed: frames_changed.emit(b)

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
		"status": tr("Waiting for cycle"),
		"paralyzed_cycles": 0,
		"efficiency_mult": 2 if global_boost else 1,
		"was_paralyzed": false,
		"last_efficiency": 1,
		"cycles": 0,
		"last_output": {},
		"last_canister": {},
	}

func _sync_dismantle_crew(m: Dictionary) -> void:
	if m.type != "collector": return
	for a: Dictionary in Land.attachments.values():
		if a.biome != m.biome or not a.dismantling or m.cell not in Land.influence(a): continue
		if not attachment_info(a, true).ready: a.dismantling = false

func remove_machine(uid: int) -> void:
	if not machines.has(uid): return
	var m: Dictionary = machines[uid]
	var def: Dictionary = Data.machines[m.type]
	machines.erase(uid)
	_sync_dismantle_crew(m)
	Land.rebuild_effects(machines.values())
	give_items({"machine_frame": 1})
	toast.emit(tr("Dismantled %s (+1 Machine Frame)") % def.name, Color("d9c9a0"))
	stats_changed.emit()
	machines_changed.emit(m.biome)

func toggle_enabled(uid: int) -> void:
	if not machines.has(uid): return
	var m: Dictionary = machines[uid]
	m.enabled = not m.enabled
	if not m.enabled:
		_sync_dismantle_crew(m)
		Land.rebuild_effects(machines.values())
	_refresh_machine_statuses()
	machines_changed.emit(m.biome)

func preview_propagator(biome: String, cell: Vector2i) -> Dictionary:
	var neighbors := Land.machine_neighbors(cell, "adjacent")
	var modifiable := 0
	for n: Vector2i in neighbors:
		if Land.can_seed_plot(biome, n):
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

# Energy is measured in ten slots. A lock affects a vein, never a plant on top of soil.
func _pips(life: int, ember: int) -> Dictionary:
	var total := life + ember
	if total > 10:
		life = roundi(10.0 * life / total)
		ember = 10 - life
	return {"life_pips": life, "ember_pips": ember, "impurity_pips": maxi(0, 10 - life - ember)}

func energy_at(biome: String, cell: Vector2i) -> Dictionary:
	var p := Land.get_parcel(biome, cell)
	var c := cultivation_at(biome, cell)
	var energy: Dictionary
	var available := true
	if not c.is_empty():
		energy = _pips(_plant_value(c, "life_pips"), _plant_value(c, "ember_pips"))
	else:
		energy = _pips(p.get("life_pips", 0), p.get("ember_pips", 0))
		available = not p.is_empty() and not p.locked and not p.occupied and p.cooldown == 0
		if p.get("land") == "vein_rich" and p.remaining <= 0: available = false
	energy.valid = available and (energy.life_pips > 0 or energy.ember_pips > 0)
	return energy

func preview_extractor(biome: String, cell: Vector2i) -> Dictionary:
	var sources: Array[Vector2i] = []
	var life := 0
	var ember := 0
	for n in Land.machine_neighbors(cell, "adjacent"):
		var energy := energy_at(biome, n)
		if not energy.valid: continue
		sources.append(n)
		life += energy.life_pips
		ember += energy.ember_pips
	var divisor := float(maxi(1, sources.size()))
	var result := _pips(floori(life / divisor), floori(ember / divisor))
	result.valid_sources = sources
	result.source_count = sources.size()
	result.canister_id = ""
	if result.life_pips > result.ember_pips:
		result.canister_id = "life_canister"
	elif result.ember_pips > result.life_pips:
		result.canister_id = "ember_canister"
	elif result.life_pips > 0:
		result.canister_id = "mixed_canister"
	result.active = result.canister_id != ""
	return result

func _refresh_machine_statuses() -> void:
	for m: Dictionary in machines.values():
		if not m.enabled: m.status = tr("Paused")
		elif m.paralyzed_cycles > 0: m.status = tr("Paralyzed")
		elif m.type == "extractor" and not preview_extractor(m.biome, m.cell).active: m.status = tr("Standby")
		else: m.status = tr("Waiting for cycle")

# ================================================================ attachments
func _offering_index() -> int:
	for i in canister_records.size():
		if canister_records[i].life_pips >= Data.attachments.seabuckthorn.canister_life:
			return i
	return -1

func attachment_info(a: Dictionary, include_paralyzed := false) -> Dictionary:
	var candidates: Array[Vector2i] = []
	var paired: Array[Vector2i] = []
	var yields := 0
	var power := 0
	var plants := 0
	for cell in Land.influence(a):
		var m := machine_at(a.biome, cell)
		if m.get("type") == "collector" and m.enabled and (include_paralyzed or m.paralyzed_cycles == 0):
			candidates.append(cell)
		var c := cultivation_at(a.biome, cell)
		if c.get("line") != "life" or c.level < 1: continue
		if cultivation_point_yield(c) > 0: yields += 1
		if _plant_value(c, "life_pips") > 0: power += 1
		plants += 1
	for first in candidates:
		for other in candidates:
			var offset := (first - other).abs()
			var valid := offset == Vector2i(2, 0) or offset == Vector2i(0, 2)
			if a.type == "crystalline_pod":
				valid = Vector2(first - a.cell).dot(Vector2(other - a.cell)) < 0
			if valid:
				paired.append(first)
				break
	var shrub: Dictionary = Data.attachments.seabuckthorn
	var offering: bool = a.type == "seabuckthorn" and _offering_index() >= 0
	var can_tame: bool = (yields >= shrub.yield_plants and offering and count("life") >= shrub.cost
		if a.type == "seabuckthorn" else power > 0 and yields > 0 and plants >= 2)
	return {"ready": not a.tamed and not paired.is_empty(), "collectors": paired,
		"yield_count": yields, "power_count": power, "canister": offering, "can_tame": not a.tamed and can_tame}

func dismantle_target(biome: String, cell: Vector2i) -> Dictionary:
	var is_collector: bool = machine_at(biome, cell).get("type", "") == "collector"
	var candidate := {}
	for a: Dictionary in Land.attachments.values():
		if a.biome != biome or a.tamed: continue
		if a.dismantling:
			if a.cell == cell or (is_collector and cell in Land.influence(a)):
				return {"site": a, "info": attachment_info(a)}
		elif candidate.is_empty():
			var info := attachment_info(a)
			if a.cell == cell or (is_collector and cell in info.collectors):
				candidate = {"site": a, "info": info}
	return candidate

func start_dismantle(biome: String, cell: Vector2i) -> bool:
	return _set_dismantling(biome, cell, true)

func cancel_dismantle(biome: String, cell: Vector2i) -> bool:
	return _set_dismantling(biome, cell, false)

func _set_dismantling(biome: String, cell: Vector2i, start: bool) -> bool:
	var hit := dismantle_target(biome, cell)
	if hit.is_empty(): return false
	var a: Dictionary = hit.site
	if a.dismantling == start or (start and not hit.info.ready): return false
	a.dismantling = start
	Land.rebuild_effects(machines.values())
	stats_changed.emit()
	return true

func tame_seabuckthorn(biome: String, cell: Vector2i) -> bool:
	var a := Land.attachment_at(biome, cell)
	if a.get("type") != "seabuckthorn" or not attachment_info(a).can_tame: return false
	var record: Dictionary = canister_records.pop_at(_offering_index())
	take_items({"life": int(Data.attachments.seabuckthorn.cost), record.type: 1})
	_tame(a)
	Land.rebuild_effects(machines.values())
	_refresh_machine_statuses()
	stats_changed.emit()
	return true

func _tame(a: Dictionary) -> void:
	a.tamed = true
	a.dismantling = false
	a.shot_clock = 0
	if a.biome == active_biome: toast.emit(tr("Tamed %s") % Data.attachments[a.type].name, Color("94dc7e"))

func pod_rays(a: Dictionary) -> Array[Vector2i]:
	var ends: Array[Vector2i] = []
	for direction: Vector2i in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
		var cursor: Vector2i = a.cell
		for i in int(a.radius):
			if not Land.in_grid(cursor + direction): break
			cursor += direction
			if not machine_at(a.biome, cursor).is_empty() or not frame_at(a.biome, cursor).is_empty(): break
		if cursor != a.cell: ends.append(cursor)
	return ends

func _fire_pods() -> void:
	var cfg: Dictionary = Data.attachments.crystalline_pod
	for a: Dictionary in Land.attachments.values():
		if a.type != "crystalline_pod": continue
		a.shot_clock += 1
		if a.shot_clock < (cfg.stress_interval if a.stage == 2 and not a.tamed else cfg.shot_interval): continue
		a.shot_clock = 0
		var ends := pod_rays(a)
		for cell in ends:
			var m := machine_at(a.biome, cell)
			if m.is_empty(): continue
			if a.tamed: m.efficiency_mult = 2
			else: m.paralyzed_cycles = maxi(1, m.paralyzed_cycles)
		if a.biome == active_biome: pod_fired.emit(a.cell, ends, a.tamed)

func _resolve_attachments() -> int:
	var reward := 0
	var changed := false
	for key: String in Land.attachments.keys():
		var a: Dictionary = Land.attachments[key]
		if a.tamed or (a.type == "seabuckthorn" and not a.dismantling): continue
		var cfg: Dictionary = Data.attachments[a.type]
		var info := attachment_info(a)
		if a.type == "crystalline_pod":
			if info.can_tame or a.tame_progress != 0: changed = true
			a.tame_progress = a.tame_progress + 1 if info.can_tame else 0
			if a.tame_progress >= cfg.tame_cycles:
				_tame(a)
				changed = true
				continue
		if not a.dismantling or not info.ready: continue
		changed = true
		if a.stage == 1:
			a.stage = 2
			if a.type == "seabuckthorn": a.radius = int(cfg.stress_radius)
		else:
			Land.attachments.erase(key)
			reward += int(cfg.reward)
			if a.type == "crystalline_pod": global_boost = true
			if a.biome == active_biome:
				toast.emit(tr("Dismantled %s · +%d Life") % [cfg.name, cfg.reward], Color("f5d693"))
	if changed: Land.rebuild_effects(machines.values())
	return reward

# ================================================================ cycle clock
func _process(delta: float) -> void:
	if running and not paused: step(delta, time_scale)

func skip_cycle() -> void:
	if running: step(CYCLE_SECONDS - cycle_elapsed)

func step(delta: float, rate: float = 1.0) -> void:
	var remaining := delta * rate
	while remaining > 0.0:
		var boundary := CYCLE_SECONDS - cycle_elapsed
		var interval := minf(boundary, remaining)
		# A frame completed exactly on the boundary participates in this settlement.
		for f: Dictionary in machine_frames.values():
			if f.remaining > TIME_EPSILON: interval = minf(interval, f.remaining)
		game_time += interval
		cycle_elapsed += interval
		remaining = maxf(0, remaining - interval)
		if not machine_frames.is_empty(): _tick_machine_frames(interval)
		if boundary - interval <= TIME_EPSILON:
			_settle_cycle()

func _settle_cycle() -> void:
	Land.begin_batch()
	var growth := _resolve_cultivations()
	_fire_pods()
	var payout := {}
	var springs := {}
	var worked: Array[int] = []
	var active_machines := false
	var uids := machines.keys()
	uids.sort()
	for kind: String in Data.machine_order:
		for uid: int in uids:
			var m: Dictionary = machines[uid]
			if m.type != kind: continue
			if m.biome == active_biome: active_machines = true
			m.last_output = {}
			m.was_paralyzed = m.paralyzed_cycles > 0
			m.last_efficiency = m.efficiency_mult
			if not m.enabled or m.was_paralyzed: continue
			if _activate_machine(m, springs):
				if m.biome == active_biome: worked.append(uid)
				for item: String in m.last_output:
					payout[item] = int(payout.get(item, 0)) + m.last_output[item]
	Land.tick_cooldowns(springs)
	# Dismantling uses the same paralysis snapshot as production. Rewards start next cycle.
	global_boost = false
	var reward := _resolve_attachments()
	if reward > 0: payout.life = int(payout.get("life", 0)) + reward
	for m: Dictionary in machines.values():
		m.paralyzed_cycles = maxi(0, m.paralyzed_cycles - 1)
		m.efficiency_mult = 2 if global_boost else 1
	for item: String in payout: inventory[item] = count(item) + payout[item]
	var withered := 0
	for key: String in Land.finish_cycle(cycle):
		var crop: Dictionary = cultivations.get(key, {})
		if crop.get("line") != "life": continue
		_erase_cultivation(key)
		growth[crop.biome] = true
		if crop.biome == active_biome: withered += 1
	cycle += 1
	cycle_elapsed = 0.0
	_refresh_machine_statuses()
	Land.end_batch()
	if not payout.is_empty(): inventory_changed.emit()
	if growth.has(active_biome): cultivations_changed.emit(active_biome)
	if withered > 0: toast.emit(tr("Tide · Plants lost ×%d") % withered, Color("e49478"))
	if active_machines: machines_changed.emit(active_biome)
	if not worked.is_empty(): machines_worked.emit(worked)
	stats_changed.emit()
	cycle_finished.emit(cycle - 1)

func _activate_machine(m: Dictionary, springs: Dictionary) -> bool:
	var factor := int(m.efficiency_mult)
	match m.type:
		"propagator":
			var seeded := 0
			for cell in Land.machine_neighbors(m.cell, "adjacent"):
				for i in factor:
					if not Land.seed_plot(m.biome, cell): break
					seeded += 1
			if seeded == 0: return false
		"collector":
			var output := preview_collector(m.biome, m.cell)
			if output.sources == 0: return false
			for item: String in ["life", "ember"]:
				if output[item] > 0: m.last_output[item] = output[item] * factor
		"extractor":
			var preview := preview_extractor(m.biome, m.cell)
			if not preview.active: return false
			m.last_canister = {
				"type": preview.canister_id, "cycle": cycle, "biome": m.biome, "cell": [m.cell.x, m.cell.y],
				"life_pips": preview.life_pips, "ember_pips": preview.ember_pips, "impurity_pips": preview.impurity_pips,
			}
			m.last_output[preview.canister_id] = factor
			for i in factor: canister_records.append(m.last_canister.duplicate(true))
			# One draw per extractor, even at double output. Later UIDs see the spent source.
			for cell: Vector2i in preview.valid_sources:
				var land: String = Land.get_parcel(m.biome, cell).land
				if land == "vein_spring": springs[Land.parcel_key(m.biome, cell)] = true
				if land in ["vein_spring", "vein_rich"]: Land.consume_vein(m.biome, cell)
	m.cycles += 1
	return true

# ================================================================ save / load
func save_game(path: String = SAVE_PATH) -> bool:
	if tutorial_session: return false
	saving.emit()
	var ms: Array = []
	for m: Dictionary in machines.values():
		var entry := m.duplicate()
		entry.cell = [m.cell.x, m.cell.y]
		entry.erase("status")
		ms.append(entry)
	var data: Dictionary = {
		"version": SAVE_VERSION,
		"seed": str(seed_value),
		"terrain_generator": Land.generation_version,
		"land": Land.save_state(),
		"camera": camera_state,
		"cycle": cycle,
		"cycle_elapsed": cycle_elapsed,
		"global_boost": global_boost,
		"paused": paused,
		"time_scale": time_scale,
		"time": game_time,
		"active_biome": active_biome,
		"inventory": inventory,
		"cultivations": cultivations,
		# Equal completion times use placement order. JSON object keys are sorted.
		"machine_frames": machine_frames.values(),
		"machines": ms,
		"canister_records": canister_records,
		"next_uid": next_uid,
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
	if not raw.has("cell") or not raw.cell is Array or raw.cell.size() != 2: return {}
	# v5 canisters enter the new inventory once, in whole pips. Only v6 is written.
	if raw.has("item"):
		raw = {"type": raw.item, "biome": raw.biome, "cell": raw.cell, "cycle": raw.get("tide", 0),
			"life_pips": roundi(float(raw.get("life_pct", 0)) / 10.0),
			"ember_pips": roundi(float(raw.get("ember_pct", 0)) / 10.0)}
	if Data.items.get(raw.get("type"), {}).get("category") != "canister": return {}
	var record := _pips(maxi(0, int(raw.get("life_pips", 0))), maxi(0, int(raw.get("ember_pips", 0))))
	record.merge({"type": raw.type, "biome": raw.biome, "cycle": int(raw.cycle),
		"cell": [int(raw.cell[0]), int(raw.cell[1])]})
	return record

func _parse_seed_string(d: Dictionary, source: String) -> String:
	if d.seed is float:
		# Legacy JSON numbers lose bits above 2^53. Read the original integer token.
		var token := RegEx.create_from_string(r'"seed"\s*:\s*(-?[0-9]+)(?:\.0+)?(?=\s*[,}])').search(source)
		return token.get_string(1) if token != null else ""
	return d.seed if d.seed is String else ""

func _migrate_legacy_crops(d: Dictionary) -> Dictionary:
	var crops: Dictionary = d.get("cultivations", {})
	if int(d.get("version", 1)) >= 5: return crops
	for bud: Dictionary in d.get("life_growth", {}).values():
		var coords: Array = bud.get("cell", [])
		if coords.size() != 2 or not Data.biomes.has(bud.get("biome")): continue
		var cell := Vector2i(int(coords[0]), int(coords[1]))
		if Land.is_cultivable_land(bud.biome, cell) and machine_at(bud.biome, cell).is_empty():
			crops[Land.parcel_key(bud.biome, cell)] = {"cell": coords, "biome": bud.biome, "line": "life"}
	return crops

func load_game(path: String = SAVE_PATH) -> bool:
	if tutorial_session or not FileAccess.file_exists(path): return false
	var source := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(source)
	if not parsed is Dictionary: return false
	var d: Dictionary = parsed
	if not d.has("seed") or int(d.get("version", 1)) > SAVE_VERSION: return false
	var seed_text := _parse_seed_string(d, source)
	if not seed_text.is_valid_int(): return false
	active_biome = d.get("active_biome", "desert")
	if not Data.biomes.has(active_biome): active_biome = "desert"
	seed_value = int(seed_text)
	Land.generate(seed_value, int(d.get("terrain_generator", Land.GENERATOR_VERSION)))
	if d.has("land"):
		Land.restore_state(d.land)
	else:
		Land.stabilized_cells = d.get("stabilized_cells", {})
		Land.cleared = d.get("cleared_attachments", {})
		Land.restore_terrain(d.get("terrain_overrides", {}))
	game_time = float(d.get("time", 0.0))
	cycle = maxi(1, int(d.get("cycle", 1)))
	cycle_elapsed = clampf(float(d.get("cycle_elapsed", 0.0)), 0, CYCLE_SECONDS)
	paused = bool(d.get("paused", false))
	time_scale = clampf(float(d.get("time_scale", 1.0)), 0, 2)
	camera_state = d.camera if d.get("camera") is Dictionary else {}
	global_boost = bool(d.get("global_boost", false))
	inventory = {"machine_frame": 6, "silence": 8, "eternity": 8} if int(d.get("version", 1)) < 5 else {}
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
		m.paralyzed_cycles = maxi(0, int(raw.get("paralyzed_cycles", 0)))
		m.efficiency_mult = clampi(int(raw.get("efficiency_mult", 1)), 1, 2)
		m.was_paralyzed = bool(raw.get("was_paralyzed", false))
		m.last_efficiency = clampi(int(raw.get("last_efficiency", 1)), 1, 2)
		if raw.get("last_output") is Dictionary:
			for id: String in raw.last_output: m.last_output[id] = int(raw.last_output[id])
		if raw.get("last_canister") is Dictionary: m.last_canister = _restore_canister(raw.last_canister)
		machines[m.uid] = m
		Land.cleared[Land.parcel_key(mbiome, cell)] = true
	_restore_cultivations(_migrate_legacy_crops(d))
	_restore_machine_frames(d.get("machine_frames", []))
	canister_records.clear()
	var raw_cans: Variant = d.get("canister_records", [])
	if raw_cans is Array:
		for entry: Variant in raw_cans:
			if not entry is Dictionary: continue
			var record := _restore_canister(entry)
			if not record.is_empty(): canister_records.append(record)
	Land._cache.clear()
	Land.rebuild_effects(machines.values())
	for b: String in Data.biome_order: Land.parcels_changed.emit(b)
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
		if not Land.is_machine_site_terrain(biome, cell) or not machine_at(biome, cell).is_empty(): continue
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
