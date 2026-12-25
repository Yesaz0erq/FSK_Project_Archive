extends Node
## Captures every screen of the archive-cabinet interface for review:
## title, HUD with a machine and a cultivation, the radial wheel, a toast,
## a tide surge, the pause menu, the codex, and the snow district.

const Flora := preload("res://tests/flora_scene_fixture.gd")
var _out := "res://docs/ui"

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var path := _out.path_join(name + ".png")
	assert(get_viewport().get_texture().get_image().save_png(path) == OK, "Cannot save " + path)

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output-dir="): _out = arg.trim_prefix("--output-dir=")
	DirAccess.make_dir_recursive_absolute(_out)
	Settings.autosave_seconds = 0
	Settings.pixel_scale = 2
	get_window().size = Vector2i(1600, 960)
	var title: Node = load("res://scenes/title.tscn").instantiate()
	add_child(title)
	await get_tree().create_timer(1.6).timeout
	await _shot("title")
	title.queue_free()
	await get_tree().process_frame

	Sim.new_game(2026)
	var placements: Dictionary = Flora.grow_starters("forest")
	Sim.paused = true
	var game: Node = load("res://scenes/game.tscn").instantiate()
	add_child(game)
	var growth := Vector2i(-1, -1)
	for y in range(2, 9):
		for x in range(2, 9):
			var cell := Vector2i(x, y)
			if growth.x < 0 and not Sim.is_cell_occupied("forest", cell) and Land.get_parcel("forest", cell).support >= 1:
				Land.clear_attachment("forest", cell)
				if Sim.can_plant_cultivation("life", "forest", cell) == "": growth = cell
	if growth.x >= 0: Sim.plant_cultivation("life", "forest", growth)
	game.view.select_cell(placements["extractor"])
	game.hud.show_inspector()
	await get_tree().create_timer(2.2).timeout
	Sim.inventory[ "life"] = Sim.count("life") + 3
	Sim.inventory_changed.emit()
	await get_tree().create_timer(0.12).timeout
	await _shot("hud-machine")
	game.view.select_cell(growth)
	game.hud._refresh_inspector()
	game.hud.show_toast(tr("Tide arriving: %s") % tr("West"), UITheme.BRASS)
	await get_tree().create_timer(0.5).timeout
	await _shot("hud-cultivation")
	var empty := Vector2i(1, 1)
	game.view.select_cell(empty)
	game._open_context(empty, game.view.camera.unproject_position(game.view._tiles[empty].global_position))
	await get_tree().create_timer(0.25).timeout
	var radial: Control = game.radial
	radial._update_selection(radial.center + radial.sector_direction(1) * 85.0)
	await get_tree().create_timer(0.35).timeout
	await _shot("radial")
	radial.cancel()
	game.hud.set_view_mode("cultivation")
	Sim.paused = false
	Land.start_tide()
	await get_tree().create_timer(2.4).timeout
	await _shot("tide-surge")
	Sim.paused = true
	game.hud.set_view_mode("none")
	game._open_pause()
	await get_tree().create_timer(0.4).timeout
	await _shot("pause")
	game.pause_menu.open_codex()
	game.pause_menu._show_machine("collector")
	await get_tree().create_timer(0.4).timeout
	await _shot("codex")
	game.pause_menu.close()
	Settings.open()
	await get_tree().create_timer(0.4).timeout
	await _shot("settings")
	Settings.dialog.close_requested.emit()
	await get_tree().process_frame
	await game.travel("snow")
	await get_tree().create_timer(1.0).timeout
	await _shot("snow")
	print("UI PREVIEW OK · ", _out)
	get_tree().quit()
