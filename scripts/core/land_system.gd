extends Node
## One terrain model for the active board and background biomes.
## Base terrain, permanent work and temporary attachment effects are independent.

signal tide_started(edge: int)
signal cells_changed(biome: String, cells: Array)
signal parcels_changed(biome: String)

const DesertGenerator := preload("res://scripts/core/desert_generator.gd")
const GRID := 11
const GENERATOR_VERSION := 3
const TIDE_INTERVAL := 6
const TIDE_WARNING := 3
const GLOBAL_EVENTS := {"tide": {"interval": TIDE_INTERVAL, "warning": TIDE_WARNING}}

var world_seed := 0
var generation_version := GENERATOR_VERSION
var start_oasis := Vector2i.ZERO
var river_mouths := {}
var _base := {} # biome -> row-major array of {cell, land}
var _cache := {}
var cleared := {}
var stabilized_cells := {}
var terrain_overrides := {}
var attachments := {}
var _effects := {}
var _uses := {}
var _cooldowns := {}
var _dirty := {}
var _batch_depth := 0
var tide_targets := {} # biome -> fixed Array[Vector2i] for the pending event
var tide_remaining := 0
var tide_count := 0

func generate(seed_value: int, version: int = GENERATOR_VERSION) -> void:
	world_seed = seed_value
	generation_version = version
	for table: Dictionary in [_base, _cache, _dirty, river_mouths, cleared, stabilized_cells,
			terrain_overrides, attachments, _effects, _uses, _cooldowns, tide_targets]:
		table.clear()
	tide_remaining = 0
	tide_count = 0
	for biome: String in Data.biome_order:
		if biome == "desert" and version >= 3:
			_generate_desert()
		else:
			_generate_valley(biome)
	# No view has an incremental update to perform on a freshly generated board.
	_effects = _attachment_effects([])
	for biome: String in Data.biome_order:
		parcels_changed.emit(biome)

static func in_grid(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < GRID and cell.y < GRID

static func machine_neighbors(cell: Vector2i, area: String) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if area == "self":
		if in_grid(cell): result.append(cell)
		return result
	for y in range(-1, 2):
		for x in range(-1, 2):
			if x == 0 and y == 0: continue
			if area == "adjacent" and x != 0 and y != 0: continue
			var neighbor := cell + Vector2i(x, y)
			if in_grid(neighbor): result.append(neighbor)
	return result

static func is_river_terrain(land_id: String) -> bool:
	return land_id in ["sheet_river", "sheet_river_low", "sheet_riverbed"]

static func is_water_terrain(land_id: String) -> bool:
	return land_id in ["sheet_river", "sheet_river_low", "sheet_oasis"]

func _rng_for(biome: String, salt: String = "") -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d|%s|%s" % [world_seed, biome, salt])
	return rng

func _generate_desert() -> void:
	var recipe := DesertGenerator.new()
	recipe.build()
	start_oasis = recipe.oases[0]
	river_mouths.desert = []
	var cells := []
	for y in GRID:
		for x in GRID:
			var c := Vector2i(x, y)
			cells.append({"cell": c, "land": recipe.terrain.get(c, "sheet_sand")})
	_base.desert = cells
	for a: Dictionary in recipe.sites:
		a.merge({"biome": "desert", "radius": int(Data.attachments[a.type].radius),
			"stage": 1, "dismantling": false, "tamed": false, "tame_progress": 0, "shot_clock": 0})
		attachments[parcel_key("desert", a.cell)] = a
	attachments.sort() # Match the order of site keys in JSON saves.

func _generate_valley(biome: String) -> void:
	var water := {}
	var mouths: Array[Dictionary] = []
	var route := _rng_for(biome, "river-course")
	var across := route.randi_range(0, 1) == 1
	var center := route.randi_range(2, GRID - 3)
	var target := center
	var shelf_side := -1 if route.randi_range(0, 1) == 0 else 1
	for row in GRID:
		var previous := center
		if row % 4 == 0:
			target = route.randi_range(2, GRID - 3)
			if target != previous: shelf_side = signi(target - previous)
		center += signi(target - center)
		var first := mini(previous, center)
		var last := maxi(previous, center)
		if row == 0 or row == GRID - 1 or route.randf() < 0.70:
			if shelf_side < 0: first -= 1
			else: last += 1
		for column in range(first, last + 1):
			var cell := Vector2i(row, column) if across else Vector2i(column, row)
			water[cell] = true
		if row == 0 or row == GRID - 1:
			var edge := (0 if across else 2) + (1 if row == GRID - 1 else 0)
			mouths.append({"edge": edge, "first": first, "last": last})
	river_mouths[biome] = mouths
	var cells := []
	var dry: Array[Vector2i] = []
	var rng := _rng_for(biome)
	for y in GRID:
		for x in GRID:
			# Advance the existing valley generator's isolated oasis stream.
			rng.randi_range(-7, 7)
			rng.randi_range(-7, 7)
			rng.randi_range(0, 999)
			var cell := Vector2i(x, y)
			var land := "sheet_sand"
			if water.has(cell): land = "sheet_river"
			elif machine_neighbors(cell, "surrounding").any(func(n: Vector2i) -> bool: return water.has(n)): land = "sheet_grass"
			else: dry.append(cell)
			cells.append({"cell": cell, "land": land})
	var oasis := Vector2i(rng.randi_range(0, 1), rng.randi_range(1, GRID - 2))
	if not dry.has(oasis) and not dry.is_empty():
		oasis = dry[rng.randi_range(0, dry.size() - 1)]
	if biome == "desert": start_oasis = oasis
	cells[oasis.y * GRID + oasis.x].land = "sheet_oasis"
	for n in machine_neighbors(oasis, "surrounding"):
		if not water.has(n): cells[n.y * GRID + n.x].land = "sheet_grass"
	_base[biome] = cells

func begin_batch() -> void:
	_batch_depth += 1

func end_batch() -> void:
	_batch_depth -= 1
	if _batch_depth > 0: return
	var changed := _dirty
	_dirty = {}
	for biome: String in changed:
		cells_changed.emit(biome, changed[biome].keys())

func mark_dirty(biome: String, cell: Vector2i) -> void:
	if _cache.has(biome): _cache[biome][cell.y * GRID + cell.x] = null
	if _batch_depth == 0:
		cells_changed.emit(biome, [cell])
	else:
		_dirty.get_or_add(biome, {})[cell] = true

func parcel_key(biome: String, cell: Vector2i) -> String:
	return "%s:%d:%d" % [biome, cell.x, cell.y]

func _cell_from_key(key: String) -> Vector2i:
	var fields := key.split(":")
	return Vector2i(int(fields[1]), int(fields[2]))

func get_parcel(biome: String, cell: Vector2i) -> Dictionary:
	if not _base.has(biome) or not in_grid(cell): return {}
	if not _cache.has(biome):
		var cells := []
		cells.resize(GRID * GRID)
		_cache[biome] = cells
	var idx := cell.y * GRID + cell.x
	if _cache[biome][idx] == null:
		_cache[biome][idx] = _compute(biome, _base[biome][idx])
	return _cache[biome][idx]

func _compute(biome: String, base: Dictionary) -> Dictionary:
	var land: Dictionary = Data.land_types[base.land]
	var sheet: Dictionary = land.sheet
	var key := parcel_key(biome, base.cell)
	var effect: Dictionary = _effects.get(key, {})
	var attachment := str(attachments.get(key, {}).get("type", ""))
	if biome != "desert" and not cleared.has(key) and attachment.is_empty():
		attachment = str(sheet.get("attachment", ""))
	var life := int(sheet.get("life_pips", 0))
	var ember := int(sheet.get("ember_pips", 0))
	if attachment == "seabuckthorn" and attachments[key].tamed:
		life = int(Data.attachments[attachment].life_pips)
	return {
		"land": base.land, "land_name": land.name, "height": float(land.height),
		"support": int(sheet.support), "attachment": attachment, "flip_to": str(sheet.get("flip_to", "")),
		"locked": effect.has("locked"), "occupied": effect.has("occupied"),
		"stabilized": stabilized_cells.has(key) or effect.has("stable"),
		"life_pips": life, "ember_pips": ember, "impurity_pips": maxi(0, 10 - life - ember),
		"remaining": int(_uses.get(key, sheet.get("uses", 0))), "cooldown": int(_cooldowns.get(key, 0))
	}

func is_stabilized(biome: String, cell: Vector2i) -> bool:
	return bool(get_parcel(biome, cell).get("stabilized", false))

func set_stabilized(biome: String, cell: Vector2i, value: bool = true) -> void:
	if not _base.has(biome) or not in_grid(cell): return
	var key := parcel_key(biome, cell)
	if stabilized_cells.has(key) == value: return
	if value: stabilized_cells[key] = true
	else: stabilized_cells.erase(key)
	mark_dirty(biome, cell)

func is_modifiable_land(biome: String, cell: Vector2i) -> bool:
	var p := get_parcel(biome, cell)
	return not p.is_empty() and not p.locked and p.flip_to != "" and attachment_at(biome, cell).is_empty()

func is_cultivable_land(biome: String, cell: Vector2i) -> bool:
	var p := get_parcel(biome, cell)
	if p.is_empty() or not attachment_at(biome, cell).is_empty(): return false
	return p.land == "sheet_grass" if biome == "desert" else p.support >= 1

func is_machine_site_terrain(biome: String, cell: Vector2i, min_support: int = 1) -> bool:
	var p := get_parcel(biome, cell)
	return not p.is_empty() and p.support >= min_support and attachment_at(biome, cell).is_empty()

func can_seed_plot(biome: String, cell: Vector2i) -> bool:
	if not is_modifiable_land(biome, cell): return false
	var p := get_parcel(biome, cell)
	var to := "sheet_dirt" if p.land == "sheet_sand" else "sheet_grass"
	return to != p.land or not stabilized_cells.has(parcel_key(biome, cell))

func seed_plot(biome: String, cell: Vector2i) -> bool:
	if not can_seed_plot(biome, cell): return false
	var p := get_parcel(biome, cell)
	var to := "sheet_dirt" if p.land == "sheet_sand" else "sheet_grass"
	begin_batch()
	_replace_land(biome, cell, to)
	if to == "sheet_grass": set_stabilized(biome, cell)
	end_batch()
	return true

func _replace_land(biome: String, cell: Vector2i, next_id: String) -> void:
	var base: Dictionary = _base[biome][cell.y * GRID + cell.x]
	if base.land == next_id: return
	var key := parcel_key(biome, cell)
	_uses.erase(key)
	_cooldowns.erase(key)
	base.land = next_id
	terrain_overrides[key] = next_id
	mark_dirty(biome, cell)

func consume_vein(biome: String, cell: Vector2i) -> void:
	var p := get_parcel(biome, cell)
	if p.is_empty() or p.locked or p.occupied or p.cooldown > 0: return
	var key := parcel_key(biome, cell)
	if p.land == "vein_rich":
		if p.remaining <= 1:
			_replace_land(biome, cell, "sheet_sand")
			return
		_uses[key] = p.remaining - 1
	elif p.land == "vein_spring":
		_cooldowns[key] = int(Data.land_types[p.land].sheet.cooldown)
	else:
		return
	mark_dirty(biome, cell)

func tick_cooldowns(skip: Dictionary = {}) -> void:
	for key: String in _cooldowns.keys():
		if skip.has(key): continue
		_cooldowns[key] -= 1
		if _cooldowns[key] <= 0: _cooldowns.erase(key)
		mark_dirty(key.get_slice(":", 0), _cell_from_key(key))

func has_attachment(biome: String, cell: Vector2i) -> bool:
	return get_parcel(biome, cell).get("attachment", "") != ""

func clear_attachment(biome: String, cell: Vector2i) -> bool:
	if biome == "desert" or not has_attachment(biome, cell) or not attachment_at(biome, cell).is_empty(): return false
	cleared[parcel_key(biome, cell)] = true
	mark_dirty(biome, cell)
	return true

func attachment_at(biome: String, cell: Vector2i) -> Dictionary:
	return attachments.get(parcel_key(biome, cell), {})

func influence(a: Dictionary) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var radius := int(a.radius)
	for y in range(-radius, radius + 1):
		for x in range(-radius, radius + 1):
			if x == 0 and y == 0: continue
			if a.type == "crystalline_pod" and x != 0 and y != 0: continue
			var cell: Vector2i = a.cell + Vector2i(x, y)
			if in_grid(cell): result.append(cell)
	return result

func has_tamed_seabuckthorn() -> bool:
	for a: Dictionary in attachments.values():
		if a.tamed and a.type == "seabuckthorn": return true
	return false

func aura_cells_for(machines: Array, biome_filter: String = "") -> Dictionary:
	var cells := {}
	if not has_tamed_seabuckthorn(): return cells
	for m: Dictionary in machines:
		if biome_filter != "" and m.biome != biome_filter: continue
		var area := machine_neighbors(m.cell, "adjacent")
		area.append(m.cell)
		for c: Vector2i in area:
			cells[c if biome_filter != "" else parcel_key(m.biome, c)] = true
	return cells

func _attachment_effects(machines: Array) -> Dictionary:
	var effects := {}
	for key: String in attachments:
		var a: Dictionary = attachments[key]
		var thorn: bool = a.type == "seabuckthorn"
		var body: Dictionary = effects.get_or_add(key, {})
		body.state = [a.type, a.stage, a.tamed, a.tame_progress, a.dismantling]
		if not a.tamed:
			body.locked = true
			if thorn:
				body.stable = true
				for c in influence(a):
					var field: Dictionary = effects.get_or_add(parcel_key(a.biome, c), {})
					field.locked = true
					field.stable = true
		for c: Vector2i in a.cluster:
			effects.get_or_add(parcel_key(a.biome, c), {})["occupied" if thorn and a.tamed else "locked"] = true
	for key: String in aura_cells_for(machines):
		effects.get_or_add(key, {}).stable = true
	return effects

func rebuild_effects(machines: Array) -> void:
	var previous := _effects
	_effects = _attachment_effects(machines)
	begin_batch()
	var affected := previous.duplicate()
	affected.merge(_effects)
	for key: String in affected:
		if previous.get(key) != _effects.get(key):
			mark_dirty(key.get_slice(":", 0), _cell_from_key(key))
	end_batch()

func tide_immune(biome: String, cell: Vector2i) -> bool:
	if not is_modifiable_land(biome, cell) or is_stabilized(biome, cell): return true
	for n in machine_neighbors(cell, "adjacent"):
		if get_parcel(biome, n).land == "sheet_oasis": return true
	return false

# Global events run at this boundary, after production and before the next cycle.
func finish_cycle(cycle: int) -> Array[String]:
	var lost_grass: Array[String] = []
	for kind: String in GLOBAL_EVENTS:
		var event: Dictionary = GLOBAL_EVENTS[kind]
		var remaining := posmod(-cycle, int(event.interval))
		if remaining > event.warning: continue
		match kind:
			"tide":
				if remaining == 0: lost_grass = _resolve_tide()
				else:
					tide_remaining = remaining
					if tide_remaining == event.warning: _forecast_tide(cycle + tide_remaining)
	return lost_grass

func _forecast_tide(due_cycle: int) -> void:
	for biome: String in Data.biome_order:
		var rng := _rng_for(biome, "tide:%d" % due_cycle)
		var pool: Array[Vector2i] = []
		for p: Dictionary in _base[biome]:
			if not tide_immune(biome, p.cell): pool.append(p.cell)
		# Sample one quarter without replacement, once, never re-roll protected targets.
		var targets: Array[Vector2i] = []
		for i in ceili(pool.size() * 0.25):
			targets.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)))
		tide_targets[biome] = targets

func _resolve_tide() -> Array[String]:
	var lost_grass: Array[String] = []
	begin_batch()
	for biome: String in Data.biome_order:
		for cell: Vector2i in tide_targets.get(biome, []):
			if tide_immune(biome, cell): continue
			var next_land: String = get_parcel(biome, cell).flip_to
			_replace_land(biome, cell, next_land)
			if next_land == "sheet_sand": lost_grass.append(parcel_key(biome, cell))
	tide_targets.clear()
	tide_remaining = 0
	tide_count += 1
	tide_started.emit(_rng_for("tide", str(tide_count)).randi_range(0, 3))
	end_batch()
	return lost_grass

func restore_terrain(saved: Dictionary) -> void:
	begin_batch()
	for key: String in saved:
		var biome := key.get_slice(":", 0)
		if not _base.has(biome) or key.count(":") != 2 or not Data.land_types.has(saved[key]): continue
		var cell := _cell_from_key(key)
		if not in_grid(cell): continue
		_replace_land(biome, cell, str(saved[key]))
		# A plot may have cycled back to its original terrain since generation.
		terrain_overrides[key] = saved[key]
	end_batch()

# Compact row-major indices keep the JSON arrays independent of Vector2i formatting.
func _indices(cells: Array) -> Array:
	return cells.map(func(c: Vector2i) -> int: return c.y * GRID + c.x)

func _coordinates(indices: Array) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for idx: Variant in indices:
		if int(idx) >= 0 and int(idx) < GRID * GRID:
			cells.append(Vector2i(int(idx) % GRID, floori(float(idx) / GRID)))
	return cells

func save_state() -> Dictionary:
	var sites := {}
	for key: String in attachments:
		var a: Dictionary = attachments[key].duplicate()
		a.erase("cell")
		a.cluster = _indices(a.cluster)
		sites[key] = a
	var targets := {}
	for biome: String in tide_targets: targets[biome] = _indices(tide_targets[biome])
	return {
		"terrain_overrides": terrain_overrides.duplicate(), "stabilized_cells": stabilized_cells.duplicate(),
		"cleared_attachments": cleared.duplicate(), "attachments": sites, "uses": _uses.duplicate(),
		"cooldowns": _cooldowns.duplicate(), "tide_targets": targets,
		"tide_count": tide_count, "tide_remaining": tide_remaining,
	}

func restore_state(saved: Dictionary) -> void:
	begin_batch()
	_uses.clear()
	_cooldowns.clear()
	tide_targets.clear()
	restore_terrain(saved.get("terrain_overrides", {}))
	stabilized_cells = saved.get("stabilized_cells", {}).duplicate()
	cleared = saved.get("cleared_attachments", {}).duplicate()
	for key: String in saved.get("uses", {}): _uses[key] = int(saved.uses[key])
	for key: String in saved.get("cooldowns", {}): _cooldowns[key] = int(saved.cooldowns[key])
	if saved.has("attachments"):
		attachments.clear()
		for key: String in saved.attachments:
			var a: Dictionary = saved.attachments[key].duplicate()
			a.cell = _cell_from_key(key)
			a.cluster = _coordinates(a.cluster)
			for field: String in ["radius", "stage", "tame_progress", "shot_clock"]:
				a[field] = int(a.get(field, 0))
			attachments[key] = a
	for biome: String in saved.get("tide_targets", {}):
		tide_targets[biome] = _coordinates(saved.tide_targets[biome])
	tide_count = int(saved.get("tide_count", 0))
	tide_remaining = int(saved.get("tide_remaining", 0))
	_cache.clear()
	rebuild_effects([])
	end_batch()
