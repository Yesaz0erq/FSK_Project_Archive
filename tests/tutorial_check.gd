extends Node

func _ready() -> void:
	get_tree().create_timer(30).timeout.connect(func() -> void: get_tree().quit(1))
	Settings.autosave_seconds = 0.0
	var game: Node = preload("res://scenes/tutorial.tscn").instantiate()
	add_child(game)
	await get_tree().create_timer(1.6).timeout
	var director: Node = game.tutorial
	assert(Sim.tutorial_session and Sim.paused and not Sim.save_game("res://.godot/tutorial-test.json"))
	assert(game.biome == "desert" and director.action == "plant_life")
	assert(director.target in Land.machine_neighbors(Land.start_oasis, "adjacent"))
	assert(Land.get_parcel("desert", director.target).land == "sheet_grass")
	game._open_context(Vector2i(-1,-1),Vector2.ZERO)
	assert(not game.radial.active)
	var cards := []
	for i in 32:
		if director.is_complete(): break
		var cell: Vector2i = director.target
		match director.action:
			"wait":
				assert(not Sim.paused)
				Sim.step(10.0)
			"card":
				assert(Sim.paused and game.tutorial_overlay._card.visible)
				cards.append(Sim.machine_at(game.biome, cell).type)
				var click := InputEventMouseButton.new()
				click.button_index = MOUSE_BUTTON_LEFT
				click.pressed = true
				game.tutorial_overlay._on_card_input(click)
			_:
				var point: Vector2 = game.view.camera.unproject_position(game.view._tiles[cell].global_position + Vector3.UP * .31)
				assert(game.view._pick(point) == cell)
				game._open_context(cell,point)
				assert(game.radial.active)
				if i == 0:
					game.radial.cancel()
					game._open_context(cell,point)
				var enabled := 0
				var sector := -1
				for j in game.radial.options.size():
					var entry: Dictionary = game.radial.options[j]
					assert(entry.action not in ["plant_ember", "clear"])
					if entry.enabled:
						assert(entry.action == director.action)
						enabled += 1
						sector = j
				assert(enabled == 1)
				var release := InputEventMouseButton.new()
				release.button_index = MOUSE_BUTTON_RIGHT
				release.position = game.radial.center + game.radial.sector_direction(sector) * 80
				get_viewport().push_input(release, true)
				assert(not game.radial.active)
		await get_tree().process_frame
		await get_tree().process_frame
	assert(director.is_complete() and cards == Data.machine_order)
	assert(not Sim.paused and Sim.machines.size() == 3 and Sim.machine_frames.is_empty())
	assert(Sim.cultivations.size() == 1 and Sim.cultivations.values()[0].level >= 1 and Sim.cycle >= 2)
	assert(Sim.count("machine_frame") == 3 and Sim.count("eternity") == 6 and Sim.count("silence") == 6)
	assert(game.hud._skip_button.visible and not game.hud._tool_buttons.save.visible)
	await game.travel("forest")
	assert(game.biome == "forest")
	game.queue_free()
	await get_tree().process_frame
	assert(not Sim.tutorial_session and not Sim.running)
	var quick: Node = preload("res://scenes/tutorial.tscn").instantiate()
	add_child(quick)
	quick.hud._hint_toggle.pressed.emit()
	assert(quick.tutorial.is_complete() and not Sim.paused and not quick._guiding())
	await get_tree().create_timer(1.5).timeout
	assert(not quick._guiding() and Sim.machines.is_empty() and Sim.cycle == 1)
	quick.queue_free()
	await get_tree().process_frame
	print("TUTORIAL OK: grass by oasis, Life wheel, all recipes, cards, cycle, travel and skip")
	get_tree().quit()
