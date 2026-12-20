extends Node
## The purified land system: terrain types, support, wild attachments, stability, and tides.
## Parcels no longer hold element concentrations.

signal tide_tile_changed(biome: String, cell: Vector2i, old_land: String, new_land: String, edge: int)
signal tide_tile_transformed(biome: String, cell: Vector2i, old_land: String, new_land: String, edge: int)
signal tide_started(edge: int)
signal tide_tiles_settled
signal tide_finished
signal riverbed_flooded(biome: String, cell: Vector2i)
signal parcels_changed(biome: String)

const GRID: int = 11
const GENERATOR_VERSION := 2
const TIDE_ROW_SECONDS: float = 0.5

## Test-phase toggle: keep river / river_low / riverbed static during tides when false.
const ENABLE_RIVER_TIDE_FLOW: bool = false

var world_seed: int = 0
var generation_version: int = GENERATOR_VERSION
var cleared: Dictionary = {}
var stabilized_cells: Dictionary = {}
var terrain_overrides: Dictionary = {}
var tide_state: Dictionary = {}
var tide_elapsed: float = 0.0
var tide_count: int = 0
var _base: Dictionary = {}       # biome -> Array[Dictionary] (index = y * GRID + x)
var _cache: Dictionary = {}      # biome -> Array (computed parcels) ; missing = dirty
var river_mouths: Dictionary = {}  # Original bank intervals by biome, inclusive along each edge.
var _deep_channels: Dictionary = {}  # River cells that retain water at ebb.

func generate(seed_value: int, version: int = GENERATOR_VERSION) -> void:
	world_seed = seed_value
	generation_version = version
	river_mouths.clear()
	_deep_channels.clear()
	cleared.clear()
	stabilized_cells.clear()
	terrain_overrides.clear()
	tide_state.clear()
	tide_elapsed = 0.0
	tide_count = 0
	_base.clear()
	_cache.clear()
	for biome: String in Data.biome_order:
		_generate_biome(biome)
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

func _carve_river(biome: String, terrain_rng: RandomNumberGenerator) -> Dictionary:
	var water := {}
	var deep := {}
	var mouths: Array[Dictionary] = []
	var legacy := generation_version == 1
	var route := _rng_for(biome, "river-course")
	var across := not legacy and route.randi_range(0, 1) == 1
	var center := 5 if legacy else route.randi_range(2, GRID - 3)
	var target := center
	var shelf_side := -1 if route.randi_range(0, 1) == 0 else 1
	for row in GRID:
		var previous := center
		if legacy:
			center = clampi(previous + terrain_rng.randi_range(-1, 1), 4, 6)
		else:
			if row % 4 == 0:
				target = route.randi_range(2, GRID - 3)
				if target != previous: shelf_side = signi(target - previous)
			center += signi(target - center)
		var first := mini(previous, center)
		var last := maxi(previous, center)
		for column in range(first, last + 1):
			var cell := Vector2i(row, column) if across else Vector2i(column, row)
			water[cell] = true
			if not legacy: deep[cell] = true
		if not legacy and (row == 0 or row == GRID - 1 or route.randf() < 0.70):
			var shelf := first - 1 if shelf_side < 0 else last + 1
			var cell := Vector2i(row, shelf) if across else Vector2i(shelf, row)
			water[cell] = true
			first = mini(first, shelf)
			last = maxi(last, shelf)
		if row == 0 or row == GRID - 1:
			var edge := (0 if across else 2) + (1 if row == GRID - 1 else 0)
			mouths.append({"edge": edge, "first": first, "last": last})
	if legacy:
		var column := int(mouths[0].first)
		for row in GRID:
			deep[Vector2i(column, row)] = true
			if row < GRID - 1 and not water.has(Vector2i(column, row + 1)):
				column += 1 if water.has(Vector2i(column + 1, row)) else -1
				deep[Vector2i(column, row)] = true
	river_mouths[biome] = mouths
	_deep_channels[biome] = deep
	return water

func _generate_biome(biome: String) -> void:
	var rng := _rng_for(biome)
	var cells: Array = []
	cells.resize(GRID * GRID)
	for y in range(GRID):
		for x in range(GRID):
			# Preserve the terrain RNG sequence of the original v1/v2 generators.
			rng.randi_range(-7, 7)
			rng.randi_range(-7, 7)
			rng.randi_range(0, 999)
			cells[y * GRID + x] = {"cell": Vector2i(x, y), "land": "sheet_sand"}
	# Connected river, adjoining grass, dry sand beyond.
	var river_cells := _carve_river(biome, rng)
	for y in range(GRID):
		for x in range(GRID):
			var cell := Vector2i(x, y)
			var near_water: bool = false
			for yy in range(maxi(0, y - 1), mini(GRID, y + 2)):
				for xx in range(maxi(0, x - 1), mini(GRID, x + 2)):
					if river_cells.has(Vector2i(xx, yy)): near_water = true
			cells[y * GRID + x].land = "sheet_river" if river_cells.has(cell) else ("sheet_grass" if near_water else "sheet_sand")
	# Isolated oasis is water: convert its neighbors to grass as well.
	var oasis := Vector2i(rng.randi_range(0, 1), rng.randi_range(1, GRID - 2))
	if generation_version != 1 and cells[oasis.y * GRID + oasis.x].land != "sheet_sand":
		var dry: Array[Vector2i] = []
		for parcel: Dictionary in cells:
			if parcel.land == "sheet_sand": dry.append(parcel.cell)
		if not dry.is_empty():
			oasis = dry[rng.randi_range(0, dry.size() - 1)]
	cells[oasis.y * GRID + oasis.x].land = "sheet_oasis"
	for yy in range(maxi(0, oasis.y - 1), mini(GRID, oasis.y + 2)):
		for xx in range(maxi(0, oasis.x - 1), mini(GRID, oasis.x + 2)):
			if Vector2i(xx, yy) != oasis and cells[yy * GRID + xx].land == "sheet_sand":
				cells[yy * GRID + xx].land = "sheet_grass"
	_base[biome] = cells

## Waves use real seconds. Advance gameplay only in the gaps between waves.
func tick(delta: float, rate: float = 1.0, advance_world: Callable = Callable()) -> void:
	var remaining := delta
	while remaining > 0.0:
		if not tide_state.is_empty():
			remaining = _advance_wave(remaining)
			continue
		if rate <= 0.0: return
		var world_seconds := remaining * rate
		var starts_wave := false
		if Settings.tide_seconds > 0.0:
			var until_wave := maxf(0.0, Settings.tide_seconds - tide_elapsed)
			if world_seconds + 0.000000001 >= until_wave:
				world_seconds = until_wave
				starts_wave = true
			tide_elapsed += world_seconds
		if world_seconds > 0.0:
			if advance_world.is_valid(): advance_world.call(world_seconds)
		if not starts_wave: return
		remaining = maxf(0.0, remaining - world_seconds / rate)
		start_tide()

func _invalidate(biome: String) -> void:
	_cache.erase(biome)
	parcels_changed.emit(biome)

# ---------------------------------------------------------------- parcel attributes
func get_parcel(biome: String, cell: Vector2i) -> Dictionary:
	if not _base.has(biome) or not in_grid(cell): return {}
	if not _cache.has(biome):
		var arr: Array = []
		arr.resize(GRID * GRID)
		_cache[biome] = arr
	var arr2: Array = _cache[biome]
	var idx: int = cell.y * GRID + cell.x
	if arr2[idx] == null:
		arr2[idx] = _compute(biome, _base[biome][idx])
	return arr2[idx]

func _compute(biome: String, base: Dictionary) -> Dictionary:
	var land: Dictionary = Data.land_types[base.land]
	var sheet: Dictionary = land.get("sheet", {})
	var key: String = parcel_key(biome, base.cell)
	return {
		"land": base.land,
		"land_name": land.name,
		"height": float(land.height),
		"support": int(sheet.support),
		"attachment": "" if cleared.has(key) or sheet.attachment == "/" else sheet.attachment,
		"flip_to": str(sheet.get("flip_to", "")),
		"stabilized": stabilized_cells.has(key),
	}

func parcel_key(biome: String, cell: Vector2i) -> String:
	return "%s:%d:%d" % [biome, cell.x, cell.y]

func is_stabilized(biome: String, cell: Vector2i) -> bool:
	return stabilized_cells.has(parcel_key(biome, cell))

func set_stabilized(biome: String, cell: Vector2i, value: bool = true) -> void:
	if not _base.has(biome) or not in_grid(cell): return
	var key := parcel_key(biome, cell)
	var had := stabilized_cells.has(key)
	if value:
		stabilized_cells[key] = true
	else:
		stabilized_cells.erase(key)
	if had != value:
		_invalidate(biome)

func has_attachment(biome: String, cell: Vector2i) -> bool:
	var p := get_parcel(biome, cell)
	return not p.is_empty() and str(p.get("attachment", "")) != ""

func is_modifiable_land(biome: String, cell: Vector2i) -> bool:
	var p := get_parcel(biome, cell)
	if p.is_empty(): return false
	if is_river_terrain(str(p.land)) or str(p.land) == "sheet_oasis": return false
	return p.support >= 1

func is_cultivable_land(biome: String, cell: Vector2i) -> bool:
	return is_modifiable_land(biome, cell)

func is_machine_site_terrain(biome: String, cell: Vector2i, min_support: int = 1) -> bool:
	return is_modifiable_land(biome, cell) and get_parcel(biome, cell).support >= min_support

func seed_plot(biome: String, cell: Vector2i) -> bool:
	if not is_modifiable_land(biome, cell): return false
	var p: Dictionary = get_parcel(biome, cell)
	if p.land != "sheet_grass":
		_replace_land(biome, cell, "sheet_grass", false, 0)
	set_stabilized(biome, cell, true)
	return true

func clear_attachment(biome: String, cell: Vector2i) -> bool:
	var p: Dictionary = get_parcel(biome, cell)
	if p.is_empty() or p.attachment == "": return false
	cleared[parcel_key(biome, cell)] = true
	_invalidate(biome)
	return true

# Edges: west, east, north, south. One front crosses every biome.
func start_tide() -> void:
	if not tide_state.is_empty(): return
	var rng := _rng_for("tide", str(tide_count))
	tide_count += 1
	tide_elapsed = 0.0
	var edge: int = rng.randi_range(0, 3)
	tide_state = {"edge": edge, "row": 0, "elapsed": 0.0}
	tide_started.emit(edge)
	_apply_wave_row()

func _advance_wave(delta: float) -> float:
	var remaining := delta
	if int(tide_state.row) == 0: _apply_wave_row()
	while not tide_state.is_empty():
		var until_row := maxf(0.0, TIDE_ROW_SECONDS - float(tide_state.elapsed))
		if remaining + 0.000000001 < until_row:
			tide_state.elapsed = float(tide_state.elapsed) + remaining
			return 0.0
		remaining = maxf(0.0, remaining - until_row)
		tide_state.elapsed = 0.0
		if int(tide_state.row) >= GRID:
			tide_state.clear()
			tide_tiles_settled.emit()
			tide_finished.emit()
			break
		_apply_wave_row()
	return remaining

func _apply_wave_row() -> void:
	var row := int(tide_state.row)
	var edge := int(tide_state.edge)
	for biome: String in Data.biome_order:
		for i in range(GRID):
			var cell := Vector2i(row if edge == 0 else GRID - 1 - row, i) if edge < 2 else Vector2i(i, row if edge == 2 else GRID - 1 - row)
			_tide_replace(biome, cell, edge)
	tide_state.row = row + 1
	if int(tide_state.row) == GRID:
		_water_oasis_neighbors(edge)

# Step 2 of tide resolution: oasis converts its 4 non-stabilized land neighbors to grass.
func _water_oasis_neighbors(edge: int) -> void:
	for biome: String in Data.biome_order:
		for base: Dictionary in _base[biome]:
			if base.land != "sheet_oasis": continue
			for cell in machine_neighbors(base.cell, "adjacent"):
				var p: Dictionary = get_parcel(biome, cell)
				if p.support >= 1 and p.land != "sheet_grass" and not p.stabilized:
					_replace_land(biome, cell, "sheet_grass", false, edge)

# Step 1 of tide resolution: non-stabilized land flips (sand <-> grass).
func _tide_replace(biome: String, cell: Vector2i, edge: int) -> void:
	var base: Dictionary = _base[biome][cell.y * GRID + cell.x]
	var old_id: String = str(base.land)
	var rule: Dictionary = Data.land_types[old_id].get("sheet", {})
	if is_stabilized(biome, cell): return
	if is_river_terrain(old_id):
		if not ENABLE_RIVER_TIDE_FLOW: return
		if old_id == "sheet_river_low":
			_replace_land(biome, cell, "sheet_river", false, edge)
			return
		if old_id == "sheet_river" and _deep_channels[biome].has(cell):
			_replace_land(biome, cell, "sheet_river_low", false, edge)
			return
		if old_id == "sheet_riverbed":
			riverbed_flooded.emit(biome, cell)
	var next_id := str(rule.get("flip_to", ""))
	if not Data.land_types.has(next_id): return
	_replace_land(biome, cell, next_id, not is_river_terrain(old_id), edge)

func _replace_land(biome: String, cell: Vector2i, next_id: String, flip: bool, edge: int) -> void:
	var base: Dictionary = _base[biome][cell.y * GRID + cell.x]
	var old_id: String = base.land
	if old_id == next_id: return
	var key: String = parcel_key(biome, cell)
	# A cleared plot stays bare across flips, even after dismantling.
	if Data.land_types[old_id].sheet.attachment == "/":
		cleared[key] = true
	base.land = next_id
	terrain_overrides[key] = next_id
	_invalidate(biome)
	if flip: tide_tile_changed.emit(biome, cell, old_id, next_id, edge)
	else: tide_tile_transformed.emit(biome, cell, old_id, next_id, edge)

func restore_terrain(saved: Dictionary) -> void:
	terrain_overrides.merge(saved, true)
	for b: String in Data.biome_order:
		for y in range(GRID):
			for x in range(GRID):
				var key: String = parcel_key(b, Vector2i(x, y))
				var id: String = str(saved.get(key, ""))
				if Data.land_types.has(id): _base[b][y * GRID + x].land = id
		_cache.erase(b)
	for b: String in Data.biome_order:
		parcels_changed.emit(b)
