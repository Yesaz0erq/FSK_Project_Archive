extends Node2D
## One projected drawing surface above the world grade and below the HUD.
## The orthographic basis follows the live camera, including partial turns.

const MODES := ["none", "terrain", "power", "attachments", "tide", "grid"]
const INK := Color("101e30")
const GOLD := Color("ffdc85")
const JADE := Color("74ffcf")
const CORAL := Color("ff9279")
const DIRECTIONS := [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]
const SYMBOLS := {
	"sheet_sand": ["沙","S"], "sheet_dirt": ["土","D"], "sheet_grass": ["草","G"],
	"sheet_oasis": ["泉","O"], "sheet_river": ["河","R"], "sheet_river_low": ["浅","R"],
	"sheet_riverbed": ["床","B"], "sheet_burnt": ["焦","A"],
	"vein_shallow": ["浅","1"], "vein_rich": ["丰","3"], "vein_spring": ["涌","↻"],
	"vein_ember_mix": ["混","3+2"], "propagator": ["播","P"], "collector": ["收","C"],
	"extractor": ["提","E"], "machine_frame": ["框","F"]
}
var view: Node3D
var _centers := {}
var _corners := PackedVector2Array()
var _tile_px := 60.0
var _size := 14
var _units := {}
var _plants := {}
var _energy := {}
var _preview := {}
var _targets := {}
var _immune := {}
var _sites := []
var _aura := {}
var _shots := []

func refresh(cells: Array = []) -> void:
	queue_redraw()
	if view.overlay != "power": _energy.clear()
	if view.overlay == "none": return
	if view.overlay == "tide":
		_refresh_tide(cells)
		return
	_units.clear()
	for machine: Dictionary in view._machine_nodes.values():
		_units[machine.cell] = machine.type
	for cell: Vector2i in view._frame_nodes: _units[cell] = "machine_frame"
	# Only plots with changed ground or plants can change their pip slots.
	var changed := _plants.duplicate()
	_plants.clear()
	for plant: Dictionary in Sim.cultivations.values():
		if plant.biome != view.biome: continue
		var c := Vector2i(plant.cell[0], plant.cell[1])
		_plants[c] = plant.line
		changed[c] = true
	match view.overlay:
		"power":
			for c: Vector2i in cells: changed[c] = true
			for c: Vector2i in (view._tiles if _energy.is_empty() else changed):
				_energy[c] = Sim.energy_at(view.biome, c)
			var selected: Vector2i = view.selected_cell
			_preview = Sim.preview_extractor(view.biome, selected) if _units.get(selected) == "extractor" else {}
		"attachments":
			_sites.clear()
			_aura = Land.aura_cells_for(Sim.machines.values(), view.biome)
			for a: Dictionary in Land.attachments.values():
				if a.biome != view.biome: continue
				var ends: Array = Sim.pod_rays(a) if a.type == "crystalline_pod" else []
				_sites.append({"a": a, "info": Sim.attachment_info(a), "area": Land.influence(a), "ends": ends})

func _refresh_tide(cells: Array) -> void:
	# Oasis locations are fixed. Recheck protection only where the ground changed.
	for cell: Vector2i in cells:
		if Land.get_parcel(view.biome, cell).flip_to != "" and Land.tide_immune(view.biome, cell):
			_immune[cell] = true
		else:
			_immune.erase(cell)
	_targets.clear()
	for cell: Vector2i in Land.tide_targets.get(view.biome, []):
		if not _immune.has(cell): _targets[cell] = true

func fire(origin: Vector2i, ends: Array, boost: bool) -> void:
	var shot := {"origin": origin, "ends": ends, "boost": boost, "time": 0.0}
	_shots.append(shot)
	var tween := create_tween()
	tween.tween_method(func(t: float) -> void:
		shot.time = t
		queue_redraw(), 0.0, 1.0, .58)
	tween.tween_callback(func() -> void:
		_shots.erase(shot)
		queue_redraw())

func _draw() -> void:
	if view.overlay == "none" and _shots.is_empty(): return
	var camera: Camera3D = view.camera
	var center := camera.unproject_position(Vector3.ZERO)
	var dx := (camera.unproject_position(Vector3.RIGHT * view.TILE) - center) * .5
	var dy := (camera.unproject_position(Vector3.BACK * view.TILE) - center) * .5
	_corners = PackedVector2Array([-dx-dy, dx-dy, dx+dy, -dx+dy, -dx-dy])
	_tile_px = get_viewport_rect().size.y * view.TILE / camera.size
	_size = clampi(roundi(_tile_px * .235), 14, 20)
	for cell: Vector2i in view._tiles:
		_centers[cell] = camera.unproject_position(view._tiles[cell].global_position + Vector3.UP * .32)
	match view.overlay:
		"terrain": _terrain()
		"power": _power()
		"attachments": _attachments()
		"tide": _tide()
		"grid": _grid()
	if view.overlay != "none":
		if _centers.has(view.hover_cell): _tile(view.hover_cell, Color.TRANSPARENT, Color.WHITE, 1.5)
		if _centers.has(view.selected_cell): _tile(view.selected_cell, Color.TRANSPARENT, GOLD, 2.8)
	for shot: Dictionary in _shots:
		var start: Vector2 = _centers[shot.origin]
		for endpoint: Vector2i in shot.ends:
			var end: Vector2 = _centers[endpoint]
			var t := float(shot.time)
			var head := start.lerp(end, minf(1, t * 1.5))
			var tail := start.lerp(end, maxf(0, t * 1.7 - .7))
			var hue := Color(JADE if shot.boost else CORAL, 1.0 - smoothstep(.7, 1, t))
			draw_line(tail, head, Color(hue, hue.a * .42), 9, true)
			draw_line(tail, head, hue, 2.5, true)
			draw_circle(head, 5, hue)
			draw_arc(head, 5 + 56 * maxf(0, t - .64), 0, TAU, 16, hue, 2)

func _symbol(id: String) -> String:
	return SYMBOLS.get(id, ["·", "·"])[0 if Settings.language == "zh_CN" else 1]

func _label(point: Vector2, caption: String, hue: Color, size: int = _size) -> void:
	var font: Font = view._label_font
	var bounds := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, size)
	var at := (point + Vector2(-bounds.x * .5, font.get_ascent(size) - bounds.y * .5)).round()
	draw_string_outline(font, at, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, INK)
	draw_string(font, at, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, size, hue)

func _icon(point: Vector2, id: String, hue: Color) -> void:
	draw_circle(point, _size * .53, INK)
	var extent := Vector2(_size, _size * .82)
	draw_texture_rect(UITheme.icon(id, hue), Rect2(point - extent * .5, extent), false)

func _tile(c: Vector2i, fill: Color, outline := Color.TRANSPARENT, width := 1.0) -> void:
	var points := _corners.duplicate()
	for i in points.size(): points[i] += Vector2(_centers[c])
	if fill.a > 0: draw_colored_polygon(points.slice(0, 4), fill)
	if outline.a > 0: draw_polyline(points, outline, width, true)

func _terrain() -> void:
	for c: Vector2i in _centers:
		var p := Land.get_parcel(view.biome, c)
		_tile(c, Color(Color(str(Data.land_types[p.land].color)), .83), Color(INK, .58))
	for c: Vector2i in _centers:
		var p := Land.get_parcel(view.biome, c)
		var point: Vector2 = _centers[c]
		_label(point, _symbol(p.land), Color.WHITE if p.land != "sheet_sand" else Color("ffe4bd"))
		var side := Vector2.RIGHT * _size * 1.04
		if p.locked: _icon(point - side, "locked", GOLD)
		elif p.occupied: _icon(point - side, "dismantle", CORAL)
		if p.stabilized: _icon(point + side, "stable", JADE)
		if p.attachment == "" and not _units.has(c) and not _plants.has(c) and Land.is_cultivable_land(view.biome, c):
			_icon(point + Vector2.DOWN * _size * .82, "sprout", Color("a4ff7a"))

func _power() -> void:
	var step := clampf(_tile_px * .063, 3, 7)
	for c: Vector2i in _centers:
		var chosen: bool = not _preview.is_empty() and c == view.selected_cell
		var source: bool = c in _preview.get("valid_sources", [])
		var energy: Dictionary = _preview if chosen else _energy[c]
		var valid: bool = energy.get("valid", false)
		var border := GOLD if chosen else (JADE if source else Color.TRANSPARENT)
		_tile(c, Color(INK, .28 if valid else .45), border, 2.5)
		if not chosen and energy.life_pips + energy.ember_pips == 0: continue
		var point: Vector2 = _centers[c]
		var band := Rect2(point - Vector2(5 * step + 2, 6), Vector2(step * 10 + 4, 12))
		draw_rect(band, INK)
		if chosen or source: draw_rect(band, border, false, 1.6)
		for i in 10:
			var color := Color("697886")
			if i < int(energy.life_pips): color = Color("69dc9a")
			elif i < int(energy.life_pips) + int(energy.ember_pips): color = Color("ff9351")
			var start := band.position + Vector2(i * step + 2, 2)
			draw_rect(Rect2(start, Vector2(step - 1, 8)), color)
		if chosen: _icon(point + Vector2.LEFT * (step * 5 + _size * .6), "canister", GOLD)
		elif not valid:
			var p := Land.get_parcel(view.biome, c)
			var mark := point + Vector2.UP * _size
			if p.cooldown > 0: _label(mark, "↻%d" % p.cooldown, UITheme.MUTED)
			elif p.locked: _icon(mark, "locked", GOLD)
			elif p.occupied: _icon(mark, "dismantle", CORAL)

func _arrow(a: Vector2, b: Vector2, hue: Color) -> void:
	var along := a.direction_to(b)
	var tip := b - along * 6
	var back := tip - along * 8
	var side := along.orthogonal() * 4
	draw_line(a, tip, INK, 4.5, true)
	draw_line(a, tip, hue, 2, true)
	draw_colored_polygon(PackedVector2Array([tip, back + side, back - side]), hue)

func _attachments() -> void:
	for c: Vector2i in _aura: _tile(c, Color(JADE, .25), JADE, 1.8)
	for site: Dictionary in _sites:
		var a: Dictionary = site.a
		var info: Dictionary = site.info
		var shrub: bool = a.type == "seabuckthorn"
		var hue := Color("ffab50") if shrub else Color("c096ff")
		var mid: Vector2 = _centers[a.cell]
		if not (a.tamed and shrub):
			for c: Vector2i in site.area:
				_tile(c, Color(hue, .39), Color(hue, .82))
				if not a.tamed:
					if c in info.collectors: _label(_centers[c], "✓", JADE)
					elif _units.get(c) == "collector": _label(_centers[c], "×", CORAL)
		for c: Vector2i in a.cluster:
			var at: Vector2 = _centers[c]
			for i in 4:
				if c + DIRECTIONS[i] in a.cluster: continue
				draw_line(at + _corners[i], at + _corners[i+1], GOLD, 3.0, true)
		for c: Vector2i in site.ends:
			_arrow(mid, _centers[c], JADE if a.tamed else CORAL)
			if _units.has(c): draw_circle(_centers[c], 8, GOLD, false, 2)
		var wide := (_size * 2.65 if shrub and not a.tamed else _size * 1.85)
		var tall := _size * (.74 if a.tamed else 1.22)
		var plate := Rect2(mid - Vector2(wide, tall), Vector2(wide, tall) * 2)
		draw_rect(plate, Color(INK, .92))
		draw_rect(plate, JADE if a.tamed else hue, false, 1.2)
		if a.tamed:
			_label(mid, "♥ %d" % Data.attachments.seabuckthorn.life_pips if shrub else "♥ 2/2", JADE)
			continue
		var stage := "S%d" % a.stage
		var crew := "✓" if info.ready else "×"
		_label(mid + Vector2.UP * _size * .53, ("▶ " if a.dismantling else "") + stage + " " + crew, hue)
		var needs := "♥ %d/2" % a.tame_progress
		if shrub:
			var offer: Dictionary = Data.attachments.seabuckthorn
			needs = "♥ %d/%d" % [mini(offer.yield_plants, info.yield_count), offer.yield_plants]
			var side := Vector2.RIGHT * _size * 1.88
			_icon(mid - side, "canister", JADE if info.canister else UITheme.MUTED)
			_icon(mid + side, "sprout", JADE if Sim.count("life") >= offer.cost else UITheme.MUTED)
		_label(mid + Vector2.DOWN * _size * .53, needs, JADE if info.can_tame else Color.WHITE)

func _tide() -> void:
	for c: Vector2i in _immune:
		_tile(c, Color(JADE, .17))
		_icon(_centers[c], "stable", JADE)
	for c: Vector2i in _targets:
		var p := Land.get_parcel(view.biome, c)
		_tile(c, Color(GOLD, .48), GOLD, 2)
		_label(_centers[c], _symbol(p.land) + "→" + _symbol(p.flip_to), GOLD)

func _grid() -> void:
	for c: Vector2i in _centers:
		var p := Land.get_parcel(view.biome, c)
		var blocked: bool = p.support == 0 or p.attachment != ""
		_tile(c, Color(INK, .79 if blocked else .56), Color("b1c9cdad"))
		if blocked: _label(_centers[c], "×", UITheme.MUTED)
	for c: Vector2i in _units:
		for neighbor in Land.machine_neighbors(c, "adjacent"):
			var at: Vector2 = _centers[neighbor]
			draw_line(_centers[c], at, JADE, 1.6, true)
			draw_circle(at, 3, JADE)
	for c: Vector2i in _plants: _icon(_centers[c], "sprout", Data.item_color(_plants[c]))
	for c: Vector2i in _units:
		draw_circle(_centers[c], _size * .88, INK)
		_label(_centers[c], _symbol(_units[c]), GOLD if _units[c] == "machine_frame" else JADE, _size + 2)
