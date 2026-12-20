extends Node
const B := "forest"
const CENTER := Vector2i(5,5)

func _ready() -> void:
	Settings.autosave_seconds = 0
	Settings.tide_seconds = 0
	Sim.new_game(2026)
	Sim.paused = true
	var terrain := {}
	var cells := Land.machine_neighbors(CENTER,"surrounding")
	for cell: Vector2i in cells + [CENTER]:
		terrain[Land.parcel_key(B, cell)] = "sheet_burnt"
	Land.restore_terrain(terrain)
	var game: Node = preload("res://scenes/game.tscn").instantiate()
	add_child(game)
	var view: Node3D = game.view
	assert(game.hud._inventory_rows.size() == 8)
	assert(Sim.place_machine_frame(B,CENTER) == "")
	assert(Sim.inject_frame(B,CENTER,"silence") == "")
	assert(view._frame_nodes.has(CENTER))
	Sim.step(2)
	game._open_pause()
	var before := Sim.game_time
	await get_tree().create_timer(.15).timeout
	assert(Sim.game_time == before and Sim.frame_at(B,CENTER).remaining == 3.0)
	game.pause_menu.open_codex()
	assert(game.pause_menu._machine_buttons.size() == 3)
	game.pause_menu.close()
	assert(Sim.inject_frame(B,CENTER,"eternity") == "")
	Sim.step(5)
	assert(Sim.frame_at(B,CENTER).is_empty() and not view._frame_nodes.has(CENTER))
	var i := 0
	for species: String in Data.cultivation_order:
		var cell := cells[i]
		var key := Land.parcel_key(B,cell)
		var line: String = Data.cultivations[species].line
		assert(Sim.plant_cultivation(line,B,cell) == "")
		view.select_cell(cell)
		game.hud._refresh_inspector()
		assert(view._growth_nodes[key].model.name == line)
		var g := Sim.cultivation_at(B,cell)
		g.species = species
		var previous := 0.0
		for level in range(1,4):
			g.level = level
			g.status = ["seedling","growing","stagnant","maxed"][level]
			Sim.cultivations_changed.emit(B)
			game.hud._refresh_inspector()
			var nodes: Dictionary = view._growth_nodes[key]
			assert(nodes.model.name == species and nodes.model.get_aabb().size.y > 0)
			assert(nodes.model.scale.x > previous)
			previous = nodes.model.scale.x
			assert(nodes.label.text.contains(str(level)))
			if level == 2: assert(nodes.label.text.contains(tr("Stagnant")))
		i += 1
	view.select_cell(CENTER)
	game.hud._refresh_inspector()
	Land.start_tide()
	Sim.step(Land.TIDE_ROW_SECONDS * Land.GRID)
	await get_tree().process_frame
	await get_tree().process_frame
	assert(Sim.canister_records.size() == 1)
	assert(game.hud._canister_preview.text.contains(Data.item_name(Sim.latest_canister().item)))
	for cell in cells:
		Sim.remove_cultivation(B,cell)
	assert(view._growth_nodes.is_empty())
	assert(not Sim.preview_extractor(B,CENTER).active)
	print("GROWTH VIEW OK: seedlings, six models, level scale, status, preview, pause and codex")
	get_tree().quit()
