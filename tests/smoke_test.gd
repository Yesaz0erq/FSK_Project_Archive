extends Node
## Loads the title and all four playable regions. Run with the headless or desktop renderer.

const FloraFixture := preload("res://tests/flora_scene_fixture.gd")

func _ready() -> void:
	Settings.autosave_seconds = 0
	var title: Node = load("res://scenes/title.tscn").instantiate()
	add_child(title)
	await get_tree().process_frame
	title.queue_free()
	Sim.new_game(2026, false, {"machine_frame": 12})
	var layout := Land._base.duplicate(true)
	Sim.new_game(2027)
	assert(Land._base != layout)
	Sim.new_game(2026, false, {"machine_frame": 12})
	assert(layout == Land._base)
	Sim.paused = true
	var game: Node = load("res://scenes/game.tscn").instantiate()
	add_child(game)
	await get_tree().process_frame
	await _load_during_travel(game)
	_pause_menu_save(game)
	_press_key(KEY_TAB)
	_press_key(KEY_E)
	_press_key(KEY_4)
	assert(game.view.top_down and game.view.overlay == "attachments")
	assert(game.view._yaw_target == 135.0)
	_press_key(KEY_HOME)
	_press_key(KEY_1)
	for biome: String in Data.biome_order:
		if game.biome != biome: await game.travel(biome)
		assert(game.biome == biome and game.view.biome == biome)
		var placements := FloraFixture.grow_starters(biome)
		assert(Sim.machines_in(biome).size() == 3)
		for mode: String in ["terrain", "power", "attachments", "tide", "grid", "none"]:
			game.hud.set_view_mode(mode)
			assert(game.view.overlay == mode)
		for cell: Vector2i in placements.values():
			game.view.select_cell(cell)
			game.view._set_hover(cell)
			await get_tree().process_frame
	assert(Sim.machines.size() == 12 and Sim.count("machine_frame") == 0 and Sim.count("life") == 12)
	var path := "res://.godot/smoke-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	assert(Sim.save_game(path))
	Sim.new_game(9801)
	assert(Sim.machines.is_empty())
	assert(Sim.load_game(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	for biome: String in Data.biome_order: assert(Sim.machines_in(biome).size() == 3)
	assert(Sim.seed_value == 2026 and Sim.count("machine_frame") == 0 and Sim.count("life") == 12)
	print("SMOKE DONE: reproducible seed, four regions, twelve assembled machines, overlays, F9 and HUD during both travel phases, pause menu saves while running and paused, temporary save round-trip")
	get_tree().quit()

func _pause_menu_save(game: Node) -> void:
	for was_paused: bool in [false, true]:
		Sim.paused = was_paused
		game._open_pause()
		assert(Sim.paused)
		for button: Button in game.pause_menu._menu.find_children("*", "Button", true, false):
			if button.text in ["保存游戏", "Save Game"]: button.pressed.emit()
		assert(FileAccess.file_exists(game.save_path) and Sim.paused and game.pause_menu.active)
		game.pause_menu.close()
		Sim.paused = not was_paused
		game._load_save()
		assert(Sim.paused == was_paused)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(game.save_path))

func _press_key(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	get_viewport().push_input(event)
	event.pressed = false
	get_viewport().push_input(event)

func _load_during_travel(game: Node) -> void:
	game.save_path = "res://.godot/travel-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	assert(game.biome == "desert")
	_press_key(KEY_F5)
	assert(FileAccess.file_exists(game.save_path))
	for delay: float in [0.1, 0.45]:
		for via_hud: bool in [false, true]:
			Sim.take_items({"life": 1})
			game.travel("forest")
			await get_tree().create_timer(delay).timeout
			assert(game._travelling and game.biome == ("desert" if delay < 0.25 else "forest"))
			if via_hud:
				game.hud._tool_buttons["load"].pressed.emit()
			else:
				_press_key(KEY_F9)
			assert(not game._travelling and is_zero_approx(game._fade.color.a))
			assert(Sim.count("life") == 12 and Sim.active_biome == "desert")
			assert(game.biome == Sim.active_biome and game.view.biome == Sim.active_biome)
			await get_tree().create_timer(0.8).timeout
			assert(not game._travelling and Sim.active_biome == "desert")
			assert(game.biome == "desert" and game.view.biome == "desert")
			assert(game.get_node("BiomeView_desert") == game.view and not game.has_node("BiomeView_forest"))
			assert(game.hud.view == game.view and game.hud.biome == Sim.active_biome)
			Sim.paused = true
	DirAccess.remove_absolute(ProjectSettings.globalize_path(game.save_path))
