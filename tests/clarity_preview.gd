extends Node

func _ready() -> void:
	var output_dir := "res://docs"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output-dir="): output_dir = arg.trim_prefix("--output-dir=")
	DirAccess.make_dir_recursive_absolute(output_dir)
	Settings.autosave_seconds = 0
	Settings.pixel_scale = 2
	get_window().size = Vector2i(1600, 960)
	var title: Node = load("res://scenes/title.tscn").instantiate()
	add_child(title)
	await get_tree().create_timer(1.8).timeout
	assert(title.get_child(1) is CanvasLayer)
	assert(title.get_child(1).layer == 5)
	var panel: Control = title.get_child(1).get_child(0).get_child(0)
	assert(panel.get_global_rect().end.y < get_viewport().get_visible_rect().size.y)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(output_dir.path_join("title-hd-clarity.png"))
	title.queue_free()
	await get_tree().process_frame
	Sim.new_game(2026)
	Sim.paused = true
	var game: Node = load("res://scenes/game.tscn").instantiate()
	add_child(game)
	game.view.select_cell(Vector2i(3, 4))
	await get_tree().create_timer(3.0).timeout
	assert(game.view._pixel_vp != null and game.view._pixel_vp.msaa_3d == Viewport.MSAA_DISABLED)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(output_dir.path_join("game-hd-clarity.png"))
	game.hud.hide()
	var view: Node3D = game.view
	view._label_layer.hide()
	# Include non-integer canvas stretch, an odd-sized window and a fractional
	# camera pan. Changing settings here is in-memory only.
	for sample in [[2, Vector2i(1600, 960)], [2, Vector2i(1440, 864)],
			[3, Vector2i(1373, 823)], [4, Vector2i(1600, 960)], [2, Vector2i(1920, 1080)]]:
		Settings.pixel_scale = sample[0]
		get_window().size = sample[1]
		Settings.display_style_changed.emit()
		await get_tree().process_frame
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		_check_pixels(view, get_viewport().get_texture().get_image())
		view._pan = Vector3(0.237, 0.0, -0.31)
		view._camera_pan = view._pan
		var cell := Vector2i(5, 5)
		var top: Vector3 = view._tiles[cell].global_position + Vector3.UP * 0.31
		assert(view._pick(view.camera.unproject_position(top)) == cell)
	view.select_cell(Vector2i(-1, -1))
	preload("res://tests/flora_scene_fixture.gd").grow_starters("forest")
	view._zoom_target = 10.5
	await get_tree().create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	assert(image.save_png(output_dir.path_join("machines.png")) == OK)
	view._pan = view.scenery.get_node("UpperArchive").position * 0.74
	view._pan.y = 0
	view.rotate_view(1)
	await get_tree().create_timer(1.25).timeout
	await RenderingServer.frame_post_draw
	image = get_viewport().get_texture().get_image()
	assert(image.save_png(output_dir.path_join("riverbank.png")) == OK)
	game._open_pause()
	game.pause_menu.open_codex()
	game.pause_menu._show_machine("extractor")
	await get_tree().create_timer(0.4).timeout
	await RenderingServer.frame_post_draw
	assert(game.pause_menu._portrait.material != null)
	image = get_viewport().get_texture().get_image()
	assert(image.save_png(output_dir.path_join("codex.png")) == OK)
	game.pause_menu._turn_preview(1)
	await RenderingServer.frame_post_draw
	assert(game.pause_menu._portrait.material != null)
	get_tree().quit()

func _check_pixels(view: Node3D, frame: Image) -> void:
	var stride := Settings.pixel_scale
	var pixels := frame.get_size()
	var target: Vector2i = view._pixel_vp.size
	assert(target == Vector2i((Vector2(pixels) / stride).ceil()) + Vector2i(2, 2))
	var remainder: Vector2 = view._pixel_mat.get_shader_parameter("texel_offset")
	var border := Vector2(target * stride - pixels) * 0.5
	var crop := Vector2i((border + remainder * Vector2(stride, -stride) + Vector2.ONE * 0.5).floor())
	var center := pixels / 2
	var phase := (center + crop) % stride
	var start := center - phase - Vector2i.ONE * (16 * stride)
	var colors := {}
	for row in 32:
		for col in 32:
			var origin := start + Vector2i(col, row) * stride
			var color := frame.get_pixelv(origin)
			colors[color.to_rgba32()] = true
			for y in stride:
				for x in stride:
					assert(color == frame.get_pixelv(origin + Vector2i(x, y)), "Uneven world pixel at %s" % origin)
	assert(colors.size() > 24, "World appears blank or flat")
	print("PIXEL 3D-TO-2D CLARITY OK: scale=%dx, viewport=%s, pixel_vp=%s, blocks=1024, colors=%d" % [
		stride, pixels, target, colors.size()
	])
