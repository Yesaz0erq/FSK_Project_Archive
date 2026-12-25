extends Node
## Project plot centers back through the actual, moving orthographic camera.

const B := "desert"
const CELL := Vector2i(3, 4)
var game: Node
var view: Node3D

func _ready() -> void:
	get_window().size = Vector2i(1600, 960)
	get_tree().create_timer(20).timeout.connect(func() -> void: get_tree().quit(1))
	Settings.autosave_seconds = 0
	Sim.new_game(2026)
	Sim.paused = true
	game = preload("res://scenes/game.tscn").instantiate()
	add_child(game)
	view = game.view
	assert(view.biome == B and view._tiles.size() == 121)
	assert(view._tiles[Vector2i.ZERO].position.y < view._tile_heights[Vector2i.ZERO] - .6)
	_check_mouths()
	_check_relief()
	await get_tree().process_frame
	view._process(1.7)
	var rest: float = view._tiles[CELL].position.y
	view.select_cell(CELL)
	view._process(.5)
	assert(view._tiles[CELL].position.y > rest + .3)
	assert(view._tile_mats[CELL].emission_enabled)
	_check_pick()
	view.select_cell(Vector2i(-1, -1))
	view._process(.5)
	assert(absf(view._tiles[CELL].position.y - rest) < .02)
	_check_camera()
	for pass_index in 2:
		for index in 6:
			_key(KEY_1 + index)
			assert(view.overlay == ["none", "terrain", "power", "attachments", "tide", "grid"][index])
			assert(view._machine_root.visible == (index != 5))
			assert(view._props_root.visible == (index != 5))
			if index == 2: assert(view._marks._energy.size() == 121)
			if index == 3: assert(view._marks._sites.size() == Land.attachments.size())
			await get_tree().process_frame
			_check_pick()
		_key(KEY_TAB)
		view._process(.07)
		assert(view._pitch > 33 and view._pitch < 78)
		_check_pick()
		view._process(1.85)
		assert(view.top_down == (pass_index == 0))
	_check_effects()
	await get_tree().create_timer(view.WAVE_SECONDS + .2).timeout
	assert(not view._wave.visible and view._marks._shots.is_empty())
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("res://docs/board-motion-preview.png")
	print("BOARD CHECK OK · relief, 121 plots, static rivers, WASD, orbit, projection, overhead, 6 layers, shields, rays, tidal sweep")
	get_tree().quit()

func _key(code: int) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.pressed = true
	game._unhandled_key_input(key)

func _check_pick() -> void:
	var screen: Vector2 = view.camera.unproject_position(view._tiles[CELL].global_position + Vector3.UP * .31)
	assert(view._pick(screen) == CELL)

func _check_camera() -> void:
	_key(KEY_E)
	view._process(.075)
	assert(view._yaw > 45 and view._yaw < 135)
	_check_pick()
	var axes := {KEY_W: Vector2.UP, KEY_A: Vector2.LEFT, KEY_S: Vector2.DOWN, KEY_D: Vector2.RIGHT}
	for code: int in axes:
		var key := InputEventKey.new()
		key.keycode = code
		key.pressed = true
		Input.parse_input_event(key)
		Input.flush_buffered_events()
		var before: Vector3 = view._pan
		game._process(.05)
		var offset: Vector3 = view._pivot.global_basis.inverse() * (view._pan - before)
		assert(Vector2(offset.x, offset.z).normalized().is_equal_approx(axes[code]))
		key = key.duplicate()
		key.pressed = false
		Input.parse_input_event(key)
		Input.flush_buffered_events()
	view._process(2.0)
	assert(is_equal_approx(view._yaw, 135))
	_key(KEY_Q)
	view._process(2.0)
	assert(is_equal_approx(view._yaw, 45))
	view.pan_keys(Vector2.RIGHT, 4.0)
	assert(view._pan.abs() == view.PAN_LIMIT)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	view._unhandled_input(wheel)
	assert(view._zoom_target < view.PLAY_ZOOM)
	_key(KEY_TAB)
	_key(KEY_5)
	var saved: Dictionary = view.camera_state()
	_key(KEY_HOME)
	view.set_overlay("none")
	view.restore_camera(JSON.parse_string(JSON.stringify(saved)))
	assert(view.camera_state() == saved)
	view.reset_view()
	view._process(2.0)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_MIDDLE
	press.pressed = true
	view._unhandled_input(press)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(45, 25)
	view._unhandled_input(motion)
	assert(view._dragging and not view._pan.is_zero_approx())
	press.pressed = false
	view._input(press)
	assert(not view._dragging)
	view.reset_view()
	view._process(2.0)

func _check_relief() -> void:
	assert(not view.scenery.has_node("UpstreamCrossing"))
	var relief := {}
	for c: Vector2i in view._tiles:
		var tile: MeshInstance3D = view._tiles[c]
		var p := Land.get_parcel(B, c)
		if p.land == "sheet_dirt" or p.land.begins_with("vein_"):
			relief[p.land] = tile.get_node("Deposit").mesh
		if p.locked: assert(tile.has_node("Binding"))
		if not p.attachment.is_empty(): assert(tile.get_node("Wild").mesh.get_surface_count() == 1)
	assert(relief.size() == 5)
	for mesh: ArrayMesh in relief.values(): assert(mesh.get_aabb().size.y > 0)
	for kind: String in Data.attachments:
		var base: Mesh = view._specimens.plot_mesh(kind)
		assert(base != view._specimens.plot_mesh(kind + "_angry"))
		assert(base != view._specimens.plot_mesh(kind + "_tamed"))

func _check_effects() -> void:
	var shallow: Vector2i
	for c: Vector2i in view._tiles:
		if Land.get_parcel(B, c).land == "vein_shallow":
			shallow = c
			break
	var spots := Land.machine_neighbors(shallow, "adjacent").filter(func(c: Vector2i) -> bool: return Sim.can_place_frame(B, c) == "")
	var selected: Vector2i = spots[0]
	assert(Sim.place_machine_frame(B, selected) == "")
	assert(Sim.inject_frame(B, selected, "eternity") == "")
	assert(Sim.inject_frame(B, selected, "silence") == "")
	Sim.step(5.0)
	view.select_cell(selected)
	_key(KEY_3)
	assert(shallow in view._marks._preview.valid_sources)
	assert(view._marks._preview.life_pips == 1 and view._marks._preview.impurity_pips == 9)
	_key(KEY_6)
	assert(view._marks._units[selected] == "extractor")
	var pod: Dictionary = Land.attachments.values().filter(func(a: Dictionary) -> bool: return a.type == "crystalline_pod")[0]
	var blocker: Vector2i = pod.cell + Vector2i.UP
	assert(Sim.place_machine_frame(B, blocker) == "")
	_key(KEY_4)
	var site: Dictionary = view._marks._sites.filter(func(s: Dictionary) -> bool: return s.a.cell == pod.cell)[0]
	assert(blocker in site.ends and pod.cell + Vector2i.UP * 2 not in site.ends)
	Sim.skip_cycle()
	Sim.skip_cycle()
	assert(not view._marks._shots.is_empty())
	_key(KEY_5)
	Sim.skip_cycle()
	assert(view._marks._targets.size() == Land.tide_targets[B].size())
	var shield: Vector2i = Land.tide_targets[B][0]
	var material: Material = view._tile_mats[Land.start_oasis]
	Land.set_stabilized(B, shield)
	assert(view._tile_mats[Land.start_oasis] == material)
	assert(shield in view._marks._immune and shield not in view._marks._targets)
	for i in 3: Sim.skip_cycle()
	assert(view._wave.visible and view._marks._targets.is_empty())
	for c: Vector2i in view._tiles:
		assert(view._tiles[c].get_meta("land_id") == Land.get_parcel(B, c).land)
	var shrub: Dictionary = Land.attachments.values().filter(func(a: Dictionary) -> bool: return a.type == "seabuckthorn")[0]
	_key(KEY_4)
	shrub.stage = 2
	shrub.radius = 2
	Land.rebuild_effects(Sim.machines.values())
	assert(view._tiles[shrub.cell].get_node("Wild").get_meta("kind") == "seabuckthorn_angry")
	shrub.tamed = true
	Land.rebuild_effects(Sim.machines.values())
	assert(view._tiles[shrub.cell].get_node("Wild").get_meta("kind") == "seabuckthorn_tamed")
	assert(selected in view._marks._aura and view._marks._aura.size() == 5)
	for c: Vector2i in shrub.cluster:
		assert(view._tiles[c].get_node("Binding").get_meta("kind") == "occupied")

func _check_mouths() -> void:
	for b: String in Data.biome_order:
		var river := {}
		for y in Land.GRID:
			for x in Land.GRID:
				var c := Vector2i(x, y)
				if Land.get_parcel(b, c).land == "sheet_river": river[c] = true
		var mouths: Array = Land.river_mouths[b]
		if b == B:
			assert(river.is_empty() and mouths.is_empty())
			continue
		assert(mouths.size() == 2)
		for mouth: Dictionary in mouths:
			var border := 0 if mouth.edge in [0, 2] else Land.GRID - 1
			for index in range(mouth.first, mouth.last + 1):
				var c := Vector2i(border, index) if mouth.edge < 2 else Vector2i(index, border)
				assert(river.has(c))
		var pending := [river.keys()[0]]
		var visited := {}
		while not pending.is_empty():
			var c: Vector2i = pending.pop_back()
			if visited.has(c): continue
			visited[c] = true
			for next in Land.machine_neighbors(c, "adjacent"):
				if river.has(next) and not visited.has(next): pending.append(next)
		assert(visited.size() == river.size())
