extends Node
## Loads the title and all four playable regions. Run with the headless or desktop renderer.

const FloraFixture := preload("res://tests/flora_scene_fixture.gd")

func _ready() -> void:
	Settings.autosave_seconds = 0
	Settings.tide_seconds = 0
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
	for biome: String in Data.biome_order:
		if game.biome != biome: await game.travel(biome)
		assert(game.biome == biome and game.view.biome == biome)
		var placements := FloraFixture.grow_starters(biome)
		assert(Sim.machines_in(biome).size() == 3)
		for mode: String in ["cultivation", "power", "support", "none"]:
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
	print("SMOKE DONE: reproducible seed, four regions, twelve assembled machines, overlays, F9 and HUD during both travel phases, temporary save round-trip")
	get_tree().quit()

func _press_key(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	get_viewport().push_input(event)
	event.pressed = false
	get_viewport().push_input(event)

func _load_during_travel(game: Node) -> void:
	game.save_path = "res://.godot/travel-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	assert(game.biome == "forest")
	_press_key(KEY_F5)
	assert(FileAccess.file_exists(game.save_path))
	for delay: float in [0.1, 0.45]:
		for via_hud: bool in [false, true]:
			Sim.take_items({"life": 1})
			game.travel("desert")
			await get_tree().create_timer(delay).timeout
			assert(game._travelling and game.biome == ("forest" if delay < 0.25 else "desert"))
			if via_hud:
				game.hud._tool_buttons["load"].pressed.emit()
			else:
				_press_key(KEY_F9)
			assert(not game._travelling and is_zero_approx(game._fade.color.a))
			assert(Sim.count("life") == 12 and Sim.active_biome == "forest")
			assert(game.biome == Sim.active_biome and game.view.biome == Sim.active_biome)
			await get_tree().create_timer(0.8).timeout
			assert(not game._travelling and Sim.active_biome == "forest")
			assert(game.biome == "forest" and game.view.biome == "forest")
			assert(game.get_node("BiomeView_forest") == game.view and not game.has_node("BiomeView_desert"))
			assert(game.hud.view == game.view and game.hud.biome == Sim.active_biome)
			Sim.paused = true
	DirAccess.remove_absolute(ProjectSettings.globalize_path(game.save_path))
