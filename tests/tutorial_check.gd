extends Node

func _ready() -> void:
	Settings.tide_seconds = 0.0
	Settings.autosave_seconds = 0.0
	var game: Node = preload("res://scenes/tutorial.tscn").instantiate()
	add_child(game)
	await get_tree().create_timer(1.6).timeout
	var director: Node = game.tutorial
	assert(Sim.tutorial_session and Sim.paused and not Sim.save_game("res://.godot/tutorial-test.json"))
	assert(director.action == "clear")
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
			"tide":
				assert(not Land.tide_state.is_empty())
				Sim.step(Land.TIDE_ROW_SECONDS * Land.GRID)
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
	assert(Sim.cultivations.size() == 1 and Sim.cultivations.values()[0].level == 1)
	assert(Sim.count("machine_frame") == 3 and Sim.count("eternity") == 6 and Sim.count("silence") == 6)
	await game.travel("desert")
	assert(game.biome == "desert")
	game.queue_free()
	await get_tree().process_frame
	assert(not Sim.tutorial_session and not Sim.running)
	print("TUTORIAL OK: guided wheel, all recipes, cards, tide, free travel")
	get_tree().quit()
