extends Node
var game: Node
const CELL := Vector2i(5, 5)
const OTHER := Vector2i(4, 5)
var buttons := 0
var uid: int
func _ready() -> void:
	get_window().size = Vector2i(1600,960)
	Settings.autosave_seconds = 0
	Sim.new_game(2026)
	Sim.active_biome = "forest"
	Sim.paused = true
	for id: String in Data.items: Sim.inventory[id] = 100
	Land.restore_terrain({Land.parcel_key("forest", CELL): "sheet_grass", Land.parcel_key("forest", OTHER): "sheet_grass"})
	game = load("res://scenes/game.tscn").instantiate()
	add_child(game)
	get_tree().create_timer(30).timeout.connect(func() -> void: get_tree().quit(1))
	await get_tree().create_timer(1.7).timeout
	_open()
	assert(game.radial.options.size() == 5)
	_choose("plant_life",false)
	assert(Sim.cultivation_at("forest",CELL).is_empty())
	_open()
	_choose("clear")
	_open()
	_choose("place_frame")
	assert(Sim.frame_at("forest",CELL).stage == "empty")
	_open()
	_choose("inject_eternity")
	_open()
	_choose("inject_eternity",false)
	assert(Sim.count("eternity") == 99)
	Sim.step(10.0)
	uid = int(Sim.machine_at("forest", CELL).uid)
	_open()
	assert(game.radial.active)
	assert(game._context_uid == uid)
	_click(game.hud._speed_buttons[2.0].get_global_rect().get_center())
	assert(not Sim.paused and Sim.time_scale == 2.0 and game.radial.active)
	_click(game.hud._speed_buttons[0.0].get_global_rect().get_center())
	assert(Sim.paused and game.radial.active)
	_click(game.hud._speed_buttons[1.0].get_global_rect().get_center())
	assert(not Sim.paused and Sim.time_scale == 1.0 and game.radial.active)
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	space.pressed = true
	get_viewport().push_input(space, true)
	space.pressed = false
	get_viewport().push_input(space, true)
	assert(Sim.paused and game.radial.active)
	_click(_point(OTHER))
	assert(game.view.selected_cell == CELL and game.radial.active, "The open wheel must intercept board clicks")
	_drag(Vector2.UP * 90)
	_release(Vector2.UP * 90)
	assert(not game.radial.active and game.hud._tabs.current_tab == 0)
	_open()
	_release(Vector2.ZERO)
	assert(Sim.machines[uid].enabled)
	_open()
	_drag(Vector2.LEFT * 90)
	_release(Vector2.LEFT * 90)
	assert(not Sim.machines[uid].enabled)
	_open()
	_drag(Vector2.RIGHT * 90)
	_release(Vector2.RIGHT * 90)
	assert(game.pause_menu.active and game.pause_menu._preview_id == "propagator")
	game.pause_menu.close()
	_open()
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	get_viewport().push_input(escape, true)
	assert(not game.radial.active)
	_release(Vector2.ZERO)
	assert(Sim.machines.has(uid))
	var before_dismantle := Sim.count("machine_frame")
	_open()
	_drag(Vector2.DOWN * 90)
	_release(Vector2.DOWN * 90)
	assert(not Sim.machines.has(uid))
	assert(Sim.count("machine_frame") == before_dismantle + 1)
	_open()
	_release(Vector2.RIGHT*170)
	assert(Sim.cultivation_at("forest",CELL).is_empty())
	for line: String in ["life","ember"]:
		var before := Sim.count(line)
		_open()
		_choose("plant_" + line)
		assert(Sim.cultivation_at("forest",CELL).level == 0 and Sim.count(line) == before - 1)
		_open()
		assert(game.radial.options.size() == 2)
		_choose("uproot")
		assert(Sim.cultivation_at("forest",CELL).is_empty())
	_open()
	_choose("place_frame")
	_open()
	_choose("inject_silence")
	_open()
	_choose("dismantle_frame")
	assert(Sim.frame_at("forest",CELL).is_empty() and Sim.count("silence") == 100)
	game.hud.plot_action_requested.emit("plant_ember",CELL)
	assert(Sim.cultivation_at("forest",CELL).line == "ember")
	game.queue_free()
	await get_tree().process_frame
	await _desert_wheel()
	print("RADIAL CHECK OK: wheel, cancel, sow, inject, refund, codex, speed, forecast, pips, camera, cancellation, stress, collector replacement and taming")
	get_tree().quit()

func _desert_wheel() -> void:
	Sim.new_game(2026)
	Sim.paused = true
	game = preload("res://scenes/game.tscn").instantiate()
	game.save_path = "res://.godot/radial-camera-%d.json" % OS.get_process_id()
	add_child(game)
	await get_tree().process_frame
	await get_tree().process_frame
	var hud: CanvasLayer = game.hud
	assert(hud._view_buttons.size() == 6 and hud._speed_buttons.size() == 3)
	assert(hud._stats_panel.get_global_rect().end.x < hud._tools_panel.get_global_rect().position.x)
	_click(hud._hint_toggle.get_global_rect().get_center())
	assert(not hud._hint.visible)
	_click(hud._hint_toggle.get_global_rect().get_center())
	assert(hud._hint.visible)
	var grass := Vector2i(-1, -1)
	for cell in Land.machine_neighbors(Land.start_oasis, "adjacent"):
		if Land.is_cultivable_land("desert", cell): grass = cell
	assert(Land.in_grid(grass))
	game._open_context(grass, _point(grass))
	assert(game.radial.options.size() == 3)
	for option: Dictionary in game.radial.options:
		assert(option.action not in ["plant_ember", "clear"])
	_choose("plant_life")
	assert(Sim.cultivation_at("desert", grass).line == "life")
	for i in 3: _click(hud._skip_button.get_global_rect().get_center())
	assert(Sim.paused and Sim.cycle == 4 and hud._tide_text.text.contains("3"))
	assert(Sim.cultivation_at("desert", grass).level >= 1)
	hud._refresh_inspector()
	var pips: HBoxContainer = hud._inspect_box.get_node("Pips")
	assert(pips.get_child_count() == 10 and pips.get_child(0).color != pips.get_child(9).color)
	var modes := ["none", "terrain", "power", "attachments", "tide", "grid"]
	for i in modes.size():
		_key(KEY_1 + i)
		assert(game.view.overlay == modes[i] and hud._view_buttons[modes[i]].button_pressed)
	_key(KEY_TAB)
	assert(game.view.top_down and hud._camera_button.button_pressed)
	_key(KEY_Q)
	_click(hud._view_buttons.tide.get_global_rect().get_center())
	assert(game.view.overlay == "tide")
	var old_camera: Dictionary = game.view.camera_state()
	game._save()
	_key(KEY_HOME)
	_key(KEY_1)
	assert(not game.view.top_down and game.view.overlay == "none")
	game._load_save()
	assert(game.view.camera_state() == old_camera and hud._camera_button.button_pressed)
	assert(hud._view_buttons.tide.button_pressed and game.biome == "desert")
	assert(Sim.cycle == 4 and Land.tide_remaining == 3)
	var thorn := {}
	var mixed := Vector2i(-1, -1)
	for site: Dictionary in Land.attachments.values():
		if site.type == "seabuckthorn": thorn = site
		for vein: Vector2i in site.cluster:
			if Land.get_parcel("desert", vein).land == "vein_ember_mix": mixed = vein
		game._open_context(site.cell, _point(site.cell))
		assert(game.radial.options.size() == (3 if site.type == "seabuckthorn" else 2))
		_choose("start_dismantle", false)
		assert(not site.dismantling)
		hud._refresh_inspector()
		var heading: Label = hud._inspect_box.get_child(0).get_child(1)
		assert(heading.text == ("野生 阶段 1/2" if Settings.language == "zh_CN" else "Wild Stage 1/2"))
		assert(hud._inspect_box.get_child(2).text.ends_with("0/2"))
		if site.type == "seabuckthorn": continue
		var pair := _pair(site)
		_install_collectors(pair)
		game._open_context(site.cell, _point(site.cell))
		_choose("start_dismantle")
		assert(site.dismantling)
		game._open_context(pair[0], _point(pair[0]))
		_choose("cancel_dismantle")
		assert(not site.dismantling)
		for cell: Vector2i in pair: Sim.remove_machine(int(Sim.machine_at("desert", cell).uid))
	game.view.select_cell(mixed)
	hud._refresh_inspector()
	pips = hud._inspect_box.get_node("Pips")
	assert(pips.get_child_count() == 10)
	for i in 10:
		var expected := Color("69dc9a") if i < 3 else (Color("ff9351") if i < 5 else Color("697886"))
		assert(pips.get_child(i).color == expected)
	_switch_to_taming(thorn, grass)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(game.save_path))
	game.queue_free()
	await get_tree().process_frame

func _install_collectors(cells: Array) -> void:
	for cell: Vector2i in cells:
		assert(Sim.place_machine_frame("desert", cell) == "")
		assert(Sim.inject_frame("desert", cell, "silence") == "")
	Sim.step(10.0)

func _switch_to_taming(thorn: Dictionary, grass: Vector2i) -> void:
	var hud: CanvasLayer = game.hud
	# Draw the offering from the starter plant, then prepare four outer plots before stress.
	for cell in Land.machine_neighbors(grass, "adjacent"):
		if Sim.can_place_frame("desert", cell) != "" or Sim.preview_extractor("desert", cell).life_pips < 2: continue
		assert(Sim.place_machine_frame("desert", cell) == "")
		assert(Sim.inject_frame("desert", cell, "eternity") == "")
		assert(Sim.inject_frame("desert", cell, "silence") == "")
		Sim.skip_cycle()
		Sim.remove_machine(int(Sim.machine_at("desert", cell).uid))
		break
	assert(Sim.canister_records.size() == 1 and Sim.latest_canister().life_pips >= 2)
	var outer := Land.influence({"type": thorn.type, "cell": thorn.cell, "radius": 2})
	var plots: Array[Vector2i] = []
	for cell in outer:
		if cell in Land.influence(thorn) or not Land.is_modifiable_land("desert", cell): continue
		if Sim.predict_differentiation("life", "desert", cell) == "life_power_fern": continue
		plots.append(cell)
		if plots.size() == 4: break
	assert(plots.size() == 4)
	for cell in plots:
		for neighbor in Land.machine_neighbors(cell, "adjacent"):
			if Sim.can_place_frame("desert", neighbor) != "": continue
			assert(Sim.place_machine_frame("desert", neighbor) == "")
			assert(Sim.inject_frame("desert", neighbor, "eternity") == "")
			break
	for i in 4: Sim.skip_cycle()
	for machine: Dictionary in Sim.machines_in("desert"): Sim.remove_machine(machine.uid)
	for cell in plots: assert(Land.get_parcel("desert", cell).land == "sheet_grass")
	var pair := _pair(thorn)
	_install_collectors(pair)
	game._open_context(pair[0], _point(pair[0]))
	_choose("start_dismantle")
	assert(thorn.dismantling and thorn.stage == 1)
	game._open_context(thorn.cell, _point(thorn.cell))
	assert(game.radial.options.size() == 2)
	_choose("cancel_dismantle")
	assert(not thorn.dismantling and thorn.stage == 1)
	# Both inspector entry points use the same cancel action as the wheel.
	for source: Vector2i in [pair[0], thorn.cell]:
		game._open_context(thorn.cell, _point(thorn.cell))
		_choose("start_dismantle")
		game.view.select_cell(source)
		hud._refresh_inspector()
		var cancel: Button = hud._inspect_box.get_child(-1)
		assert(hud.attachment_actions(source).size() == 1 and not cancel.disabled)
		cancel.pressed.emit()
		assert(not thorn.dismantling and thorn.stage == 1)
	game._open_context(thorn.cell, _point(thorn.cell))
	_choose("start_dismantle")
	Sim.skip_cycle()
	assert(thorn.dismantling and thorn.stage == 2 and thorn.radius == 2)
	game._open_context(pair[0], _point(pair[0]))
	_choose("dismantle")
	assert(not thorn.dismantling and thorn.stage == 2 and thorn.radius == 2)
	game.view.select_cell(thorn.cell)
	hud._refresh_inspector()
	var heading: Label = hud._inspect_box.get_child(0).get_child(1)
	assert(heading.text == ("应激 阶段 2/2" if Settings.language == "zh_CN" else "Stressed Stage 2/2"))
	assert(hud._inspect_box.get_child(2).text.ends_with("1/2"))
	_install_collectors([pair[0]])
	assert(Sim.attachment_info(thorn).ready and not thorn.dismantling)
	Sim.skip_cycle()
	assert(Land.attachment_at("desert", thorn.cell) == thorn and thorn.radius == 2 and thorn.stage == 2)
	for cell in plots:
		assert(Land.get_parcel("desert", cell).locked)
		assert(Sim.plant_cultivation("life", "desert", cell) == "")
	Sim.skip_cycle()
	assert(Sim.attachment_info(thorn).can_tame and not thorn.dismantling)
	hud._refresh_inspector()
	var submit: Button = hud._inspect_box.get_child(-1)
	assert(not submit.disabled)
	var points := Sim.count("life")
	submit.pressed.emit()
	assert(thorn.tamed and not thorn.dismantling and Sim.count("life") == points - 4)
	assert(Sim.canister_records.is_empty() and Sim.count("life_canister") == 0)
	hud._refresh_inspector()
	assert(hud._inspect_box.get_node("Pips").get_child_count() == 10)

func _pair(site: Dictionary) -> Array:
	for a in Land.influence(site):
		if Sim.can_place_frame("desert", a) != "": continue
		for b in Land.influence(site):
			if Sim.can_place_frame("desert", b) != "": continue
			if site.type == "crystalline_pod":
				if Vector2(a - site.cell).dot(Vector2(b - site.cell)) < 0: return [a, b]
			elif (a - b).length_squared() == 4: return [a, b]
	assert(false, "No collector pair for generated attachment")
	return []

func _key(code: int) -> void:
	var event := InputEventKey.new()
	event.keycode = code as Key
	event.pressed = true
	get_viewport().push_input(event, true)
	event.pressed = false
	get_viewport().push_input(event, true)

func _choose(action: String, enabled := true) -> void:
	for i in game.radial.options.size():
		var entry: Dictionary = game.radial.options[i]
		if entry.action != action: continue
		assert(entry.enabled == enabled)
		var offset: Vector2 = game.radial.sector_direction(i) * 85.0
		_drag(offset)
		assert(game.radial.selected == i)
		_release(offset)
		return
	push_error("Missing action " + action)
	get_tree().quit(1)

func _open() -> void:
	_button(MOUSE_BUTTON_RIGHT, true, _point(CELL))

func _point(cell: Vector2i) -> Vector2:
	return game.view.camera.unproject_position(game.view._tiles[cell].global_position + Vector3(0,0.31,0))

func _button(button: MouseButton, pressed: bool, point: Vector2) -> void:
	var bit := 1 << (button - 1)
	buttons = (buttons | bit) if pressed else (buttons & ~bit)
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.button_mask = buttons as MouseButtonMask
	event.pressed = pressed
	event.position = point
	event.global_position = point
	get_viewport().push_input(event, true)

func _click(point: Vector2) -> void:
	_button(MOUSE_BUTTON_LEFT, true, point)
	_button(MOUSE_BUTTON_LEFT, false, point)

func _drag(offset: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = game.radial.center + offset
	event.global_position = event.position
	event.button_mask = buttons as MouseButtonMask
	get_viewport().push_input(event, true)

func _release(offset: Vector2) -> void:
	_button(MOUSE_BUTTON_RIGHT, false, game.radial.center + offset)
