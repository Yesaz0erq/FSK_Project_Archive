extends Node
## Game scene: owns the current BiomeView and the HUD, handles travel between the four scenes.

signal travel_finished

const BiomeViewScript := preload("res://scripts/world/biome_view.gd")
const HudScript := preload("res://scripts/ui/hud.gd")
const PauseScript := preload("res://scripts/ui/pause_menu.gd")
const RadialScript := preload("res://scripts/ui/radial_menu.gd")
const TutorialDirector := preload("res://scripts/tutorial/tutorial_director.gd")
const TutorialOverlay := preload("res://scripts/tutorial/tutorial_overlay.gd")

@export var tutorial_mode := false
var tutorial: Node
var tutorial_overlay: Control

var hud: CanvasLayer
var view: Node3D
var biome: String = "desert"
var _fade: ColorRect
var _transition := ShaderMaterial.new()
var _arrival: Tween
var _travel_tween: Tween
var _travelling: bool:
	get: return _travel_tween != null
var save_path := Sim.SAVE_PATH
var pause_menu: Control
var radial: Control
var _context_cell := Vector2i(-1,-1)
var _context_uid: int = -1

func _ready() -> void:
	if tutorial_mode:
		Sim.start_tutorial()
	elif not Sim.running:
		Sim.new_game(randi() % 1000000)
	if Data.biomes.has(Sim.active_biome):
		biome = Sim.active_biome
	Sim.saving.connect(_remember_camera)
	hud = HudScript.new()
	add_child(hud)
	hud.travel_requested.connect(travel)
	hud.save_requested.connect(_save)
	hud.load_requested.connect(_load_save)
	hud.menu_requested.connect(_open_pause)
	hud.plot_action_requested.connect(_plot_action)
	var context_layer := CanvasLayer.new()
	context_layer.layer = 30
	add_child(context_layer)
	radial = RadialScript.new()
	radial.time_control_at = hud.time_control_at
	context_layer.add_child(radial)
	radial.chosen.connect(_context_action)
	radial.pause_time_requested.connect(hud.toggle_pause)
	if tutorial_mode:
		tutorial = TutorialDirector.new()
		add_child(tutorial)
		var guide_layer := CanvasLayer.new()
		guide_layer.layer = 31
		add_child(guide_layer)
		tutorial_overlay = TutorialOverlay.new()
		guide_layer.add_child(tutorial_overlay)
		radial.dismissed.connect(tutorial.cancel_selection)
		tutorial.finished.connect(_on_tutorial_finished)
		hud.guidance_skipped.connect(tutorial.finish)
		hud.set_tutorial_guidance(true)
	var pause_layer := CanvasLayer.new()
	pause_layer.layer = 40
	add_child(pause_layer)
	pause_menu = PauseScript.new()
	pause_menu.allow_save = not tutorial_mode
	pause_layer.add_child(pause_menu)
	pause_menu.return_to_title.connect(_to_menu)
	pause_menu.save_requested.connect(_save)
	var fl := CanvasLayer.new()
	fl.layer = 20
	add_child(fl)
	_fade = ColorRect.new()
	_fade.color = Color.WHITE
	_transition.shader = preload("res://assets/shaders/region_transition.gdshader")
	_fade.material = _transition
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fl.add_child(_fade)
	_load_biome(biome)
	_arrival = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_arrival.tween_property(_fade, "color:a", 0.0, 0.6)
	if tutorial_mode:
		tutorial_overlay.setup(view, radial)
		# The last row finishes its staggered rise 1.36 seconds after scene entry.
		_arrival.tween_interval(0.77)
		_arrival.tween_callback(tutorial.start.bind(biome, tutorial_overlay))

func _on_tutorial_finished() -> void:
	hud.set_tutorial_guidance(false)

func _guiding() -> bool:
	return tutorial_mode and is_instance_valid(tutorial) and not tutorial.is_complete()

func _exit_tree() -> void:
	if tutorial_mode:
		if is_instance_valid(tutorial): tutorial.stop()
		Sim.running = false
		Sim.tutorial_session = false

func _load_biome(id: String) -> void:
	if view != null:
		# Disconnect the old board before this frame can deliver more simulation signals.
		view.free()
	biome = id
	Sim.active_biome = id
	view = BiomeViewScript.new()
	view.name = "BiomeView_" + id
	add_child(view)
	view.setup(id)
	if not Sim.camera_state.is_empty(): view.restore_camera(Sim.camera_state)
	view.clicked.connect(_on_clicked)
	view.context_requested.connect(_open_context)
	hud.set_biome(id, view)

func travel(id: String) -> void:
	if _travelling or _guiding(): return
	radial.cancel()
	if _arrival: _arrival.kill()
	_transition.set_shader_parameter("glimmer", Data.palette(id, "accent"))
	_travel_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_travel_tween.tween_property(_fade, "color:a", 1.0, 0.25)
	_travel_tween.tween_callback(_remember_camera)
	_travel_tween.tween_callback(_load_biome.bind(id))
	_travel_tween.tween_property(_fade, "color:a", 0.0, 0.45)
	_travel_tween.finished.connect(_finish_travel)
	# A killed tween never emits finished. Release awaiters on cancellation too.
	await travel_finished

func _finish_travel() -> void:
	_travel_tween = null
	_fade.color.a = 0.0
	travel_finished.emit()

func _remember_camera() -> void:
	if is_instance_valid(view): Sim.camera_state = view.camera_state()

func _save() -> void:
	if not tutorial_mode: Sim.save_game(save_path)

func _load_save() -> void:
	if tutorial_mode: return
	if not Sim.load_game(save_path):
		hud.show_toast(tr("No save found"), UITheme.BAD)
		return
	radial.cancel()
	if _travelling: _travel_tween.kill()
	_load_biome(Sim.active_biome)
	if _travelling: _finish_travel()

func _on_clicked(cell: Vector2i, button: int) -> void:
	if button != MOUSE_BUTTON_LEFT or not Land.in_grid(cell) or pause_menu.active: return
	if _guiding(): return
	view.select_cell(cell if view.selected_cell != cell else Vector2i(-1, -1))
	if Land.in_grid(view.selected_cell): hud.show_inspector()
	else: hud._inspect_dirty = true

func _process(delta: float) -> void:
	if view == null or Settings.is_open() or radial.active or pause_menu.active or _guiding(): return
	var dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_A): dir.x -= 1
	if Input.is_key_pressed(KEY_D): dir.x += 1
	if Input.is_key_pressed(KEY_W): dir.y -= 1
	if Input.is_key_pressed(KEY_S): dir.y += 1
	view.pan_keys(dir, delta)

# Capture Tab before UI focus traversal.
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.keycode == KEY_TAB and not radial.active:
		_unhandled_key_input(event)

func _unhandled_key_input(event: InputEvent) -> void:
	if Settings.is_open() or pause_menu.active: return
	var k: InputEventKey = event
	if not k.pressed or k.echo: return
	if _guiding():
		if k.keycode == KEY_ESCAPE: _open_pause()
		if k.keycode == KEY_SPACE: hud.toggle_pause()
		get_viewport().set_input_as_handled()
		return
	match k.keycode:
		KEY_ESCAPE: _open_pause()
		KEY_Q: view.rotate_view(-1)
		KEY_E: view.rotate_view(1)
		KEY_TAB: hud.toggle_top_down()
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6:
			hud.set_view_mode(HudScript.VIEW_MODES[k.keycode - KEY_1][0])
		KEY_HOME:
			view.reset_view()
			hud.sync_camera()
		KEY_SPACE: hud.toggle_pause()
		KEY_V: hud.cycle_view_mode()
		KEY_F1, KEY_F2, KEY_F3, KEY_F4:
			var i: int = k.keycode - KEY_F1
			if i < Data.biome_order.size(): travel(Data.biome_order[i])
		KEY_F5: _save()
		KEY_F9: _load_save()
		KEY_DELETE, KEY_X:
			var m2: Dictionary = Sim.machine_at(biome, view.selected_cell)
			if not m2.is_empty(): Sim.remove_machine(m2.uid)
			elif not Sim.frame_at(biome, view.selected_cell).is_empty(): Sim.remove_machine_frame(biome, view.selected_cell)
			elif not Sim.cultivation_at(biome, view.selected_cell).is_empty(): Sim.remove_cultivation(biome, view.selected_cell)
		_: return
	get_viewport().set_input_as_handled()

func _to_menu() -> void:
	radial.cancel()
	_save()
	Sim.running = false
	get_tree().change_scene_to_file("res://scenes/title.tscn")

func _entry(label: String, action: String, icon: Texture2D, enabled := true, hint := "") -> Dictionary:
	return {"label": tr(label), "action": action, "icon": icon, "enabled": enabled, "hint": hint}

func _open_context(cell: Vector2i, point: Vector2) -> void:
	if _travelling or Settings.is_open() or pause_menu.active or not Land.in_grid(cell): return
	if _guiding() and not tutorial.open_menu(cell): return
	_context_cell = cell
	var m := Sim.machine_at(biome, cell)
	_context_uid = int(m.get("uid", -1))
	view.select_cell(cell)
	view._set_hover(Vector2i(-1,-1))
	hud.show_inspector()
	var entries := [_entry("Inspect", "inspect", UITheme.icon("glossary"))]
	var remove := UITheme.icon("dismantle", UITheme.BAD)
	if not Sim.frame_at(biome, cell).is_empty():
		var et_reason := Sim.can_inject_frame(biome, cell, "eternity")
		var si_reason := Sim.can_inject_frame(biome, cell, "silence")
		entries.append(_entry("Inject Eternity", "inject_eternity", Art.item("eternity"), et_reason == "", et_reason))
		entries.append(_entry("Dismantle Frame", "dismantle_frame", remove))
		entries.append(_entry("Inject Silence", "inject_silence", Art.item("silence"), si_reason == "", si_reason))
	elif not m.is_empty():
		entries.append(_entry("图鉴" if Settings.language == "zh_CN" else "Codex", "codex", Art.machine(m.type)))
		entries.append(_entry("Dismantle", "dismantle", remove))
		entries.append(_entry("Pause" if m.enabled else "Resume", "toggle", UITheme.icon("pause" if m.enabled else "continue")))
	elif not Sim.cultivation_at(biome, cell).is_empty():
		entries.append(_entry("Uproot", "uproot", remove))
	elif Land.attachment_at(biome, cell).is_empty():
		var life_reason := Sim.can_plant_cultivation("life", biome, cell)
		var frame_reason := Sim.can_place_frame(biome, cell)
		entries.append(_entry("Sow Life", "plant_life", Art.item("life"), life_reason == "", life_reason))
		if biome != "desert":
			var ember_reason := Sim.can_plant_cultivation("ember", biome, cell)
			entries.append(_entry("Sow Ember", "plant_ember", Art.item("ember"), ember_reason == "", ember_reason))
		entries.append(_entry("Place frame", "place_frame", Art.item("machine_frame"), frame_reason == "", frame_reason))
		if Land.has_attachment(biome, cell):
			entries.append(_entry("Clear attachment", "clear", UITheme.icon("forest")))
	entries.append_array(hud.attachment_actions(cell))
	if _guiding():
		for entry: Dictionary in entries:
			entry.enabled = entry.enabled and entry.action == tutorial.action
	radial.open_at(point, entries)

func _plot_action(action: String, cell: Vector2i) -> void:
	if _guiding() or _travelling or pause_menu.active or radial.active: return
	_context_cell = cell
	_context_uid = int(Sim.machine_at(biome, cell).get("uid", -1))
	view.select_cell(cell)
	_context_action(action)

func _context_action(action: String) -> void:
	if not Land.in_grid(_context_cell): return
	var m := Sim.machine_at(biome, _context_cell)
	if action in ["codex", "dismantle", "toggle"]:
		if m.is_empty() or int(m.uid) != _context_uid: return
	var reason := ""
	match action:
		"inspect": hud.show_inspector()
		"codex":
			pause_menu.open()
			pause_menu.open_codex()
			pause_menu._show_machine(m.type)
		"dismantle_frame": Sim.remove_machine_frame(biome, _context_cell)
		"dismantle": Sim.remove_machine(_context_uid)
		"toggle": Sim.toggle_enabled(_context_uid)
		"plant_life", "plant_ember": reason = Sim.plant_cultivation(action.trim_prefix("plant_"), biome, _context_cell)
		"place_frame": reason = Sim.place_machine_frame(biome, _context_cell)
		"inject_eternity", "inject_silence": reason = Sim.inject_frame(biome, _context_cell, action.trim_prefix("inject_"))
		"uproot": Sim.remove_cultivation(biome, _context_cell)
		"clear": Land.clear_attachment(biome, _context_cell)
		"start_dismantle":
			if not Sim.start_dismantle(biome, _context_cell):
				reason = "请检查收集器站位" if Settings.language == "zh_CN" else "Check collector positions"
		"cancel_dismantle":
			if not Sim.cancel_dismantle(biome, _context_cell):
				reason = "没有进行中的拆除" if Settings.language == "zh_CN" else "No removal in progress"
		"tame":
			if not Sim.tame_seabuckthorn(biome, _context_cell):
				reason = "驯化条件未满足" if Settings.language == "zh_CN" else "Taming requirements unmet"
	if reason != "": hud.show_toast(reason, UITheme.BAD)
	elif _guiding(): tutorial.advance(action)
	hud.show_inspector()

func _open_pause() -> void:
	radial.cancel()
	pause_menu.open()
