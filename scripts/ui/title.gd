extends Node
## Open archive index over a slowly orbiting biome diorama.

const BiomeViewScript := preload("res://scripts/world/biome_view.gd")
const ArchiveMark := preload("res://scripts/ui/archive_mark.gd")
const MENU_CENTER := 263.0
const MENU_HALF_WIDTH := 205.0
var _seed_edit: LineEdit
var _view: Node3D

func _ready() -> void:
	var showcase_seed: int = randi() % 1000000
	Land.generate(showcase_seed)
	var biome: String = Data.biome_order[randi() % Data.biome_order.size()]
	_view = BiomeViewScript.new()
	add_child(_view)
	_view.setup(biome, true)
	_view._zoom_target = 25.0
	_update_pan()
	_view._camera_pan = _view._pan
	_decorate_showcase(biome)
	var layer := CanvasLayer.new()
	layer.layer = 5 # Draw after the world grading layer; never resample UI or text.
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UITheme.build()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	var p := PanelContainer.new()
	p.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	p.offset_left = MENU_CENTER - MENU_HALF_WIDTH
	p.offset_right = MENU_CENTER + MENU_HALF_WIDTH
	p.offset_top = -286
	p.offset_bottom = 286
	p.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	root.add_child(p)
	var curtain := ColorRect.new()
	curtain.z_index = -1
	curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(curtain)
	curtain.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	curtain.offset_right = 680
	var paper := ShaderMaterial.new()
	paper.shader = preload("res://assets/shaders/title_canvas.gdshader")
	var accent := Data.palette(biome, "accent")
	paper.set_shader_parameter("glass_color", accent)
	paper.set_shader_parameter("panel_center", MENU_CENTER)
	curtain.material = paper
	var update_size := func() -> void: paper.set_shader_parameter("surface_size", curtain.size)
	curtain.resized.connect(update_size)
	update_size.call()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 17)
	p.add_child(v)
	# Align the animated seed with the transom in the curtain shader.
	var mark := ArchiveMark.new()
	root.add_child(mark)
	mark.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	mark.offset_left = MENU_CENTER - 34
	mark.offset_right = MENU_CENTER + 34
	mark.offset_top = -388
	mark.offset_bottom = -312
	UITheme.reveal(mark, 0.38)
	var names := VBoxContainer.new()
	names.add_theme_constant_override("separation", 0)
	v.add_child(names)
	var zh := Settings.language == "zh_CN"
	names.add_child(_heading(tr("Project Archive"), 64 if zh else 40, Color("ffe9bf"), UITheme.serif, 8 if zh else 2))
	if zh:
		names.add_child(_heading("PROJECT ARCHIVE", 14, UITheme.JADE, UITheme.sans, 10))
	v.add_child(HSeparator.new())
	var sub := UITheme.label(tr("Cultivate plants and minerals.\nBuild machines and harvest with the tides."), 16, Color("b5c2d0"))
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(gap)
	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	v.add_child(actions)
	if Sim.has_save():
		actions.add_child(_action(tr("Continue"), _continue, "continue"))
	actions.add_child(_action(tr("New Game"), _new_game, "new", true))
	var tutorial := _action(tr("Life Tutorial"), _start_tutorial, "glossary")
	tutorial.name = "LifeTutorial"
	actions.add_child(tutorial)
	var sh := HBoxContainer.new()
	sh.add_theme_constant_override("separation", 12)
	var seed_label := UITheme.label(tr("World seed"), 14, Color("b5c2d0"))
	seed_label.custom_minimum_size.x = 86
	seed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sh.add_child(seed_label)
	sh.custom_minimum_size.y = 40
	_seed_edit = LineEdit.new()
	_seed_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_seed_edit.text = str(randi() % 1000000)
	_seed_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sh.add_child(_seed_edit)
	var dice := Button.new()
	dice.custom_minimum_size.x = 86
	dice.text = tr("Reroll")
	UITheme.button_motion(dice)
	dice.pressed.connect(func() -> void: _seed_edit.text = str(randi() % 1000000))
	sh.add_child(dice)
	v.add_child(sh)
	var utilities := HBoxContainer.new()
	utilities.add_theme_constant_override("separation", 8)
	v.add_child(utilities)
	utilities.add_child(_button(tr("World glossary"), Settings.open_glossary))
	utilities.add_child(_button(tr("Settings"), Settings.open))
	utilities.add_child(_button(tr("Quit"), func() -> void: get_tree().quit()))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(spacer)
	v.add_child(HSeparator.new())
	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 10)
	v.add_child(footer)
	var emblem := TextureRect.new()
	emblem.texture = UITheme.icon(biome, accent)
	emblem.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	emblem.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	footer.add_child(emblem)
	var foot := UITheme.label(tr("Showing: %s — %s") % [Data.biome_name(biome), Data.biomes[biome].subtitle], 15, accent)
	footer.add_child(foot)
	UITheme.reveal(p, 0.38)
	for i in v.get_child_count():
		UITheme.reveal(v.get_child(i), 0.34, 0.03 * i)
	var motion := p.create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	motion.tween_property(p, "position:x", p.position.x, 0.5).from(p.position.x - 22.0)

func _process(_delta: float) -> void:
	_update_pan()

func _update_pan() -> void:
	# Align the orbit to the visible part of the screen as the world turns.
	var pan: float = MENU_CENTER * _view.camera.size / maxf(get_viewport().get_visible_rect().size.y, 1.0)
	_view._pan = -_view.camera.global_basis.x * pan

func _decorate_showcase(biome: String) -> void:
	var cells := [Vector2i(4, 3), Vector2i(7, 4), Vector2i(6, 7)]
	for i in Data.machine_order.size():
		var model := Sim._make_machine(Data.machine_order[i], biome, cells[i], i + 1)
		_view.showcase_machines[model.uid] = model
	_view.refresh_machines()

func _heading(text: String, font_size: int, color: Color, base: Font, spacing: int) -> Label:
	var heading := UITheme.label(text, font_size, color)
	var display_font := FontVariation.new()
	display_font.base_font = base
	display_font.spacing_glyph = spacing
	heading.add_theme_font_override("font", display_font)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return heading

func _action(text: String, cb: Callable, glyph: String, primary: bool = false) -> Button:
	var button := _button(text, cb)
	button.icon = UITheme.icon(glyph, UITheme.BRASS if primary else UITheme.JADE)
	button.add_theme_constant_override("h_separation", 4)
	if primary: button.add_theme_color_override("font_color", Color("fff1c8"))
	var fill := Color("1e4849") if primary else Color("192536")
	var inks := {"normal": fill, "hover": fill.lightened(0.12), "pressed": fill.darkened(0.18)}
	for state: String in inks:
		var frame := UITheme.frame(inks[state], 10)
		# Balance the icon's advance to keep captions on the masthead's axis.
		frame.content_margin_right = 10 + button.icon.get_width() + 4
		button.add_theme_stylebox_override(state, frame)
	return button

func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 48)
	b.add_theme_font_size_override("font_size", 18)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.button_motion(b)
	b.pressed.connect(cb)
	return b

func _new_game() -> void:
	var s: int = int(_seed_edit.text) if _seed_edit.text.is_valid_int() else hash(_seed_edit.text)
	Sim.new_game(absi(s))
	get_tree().change_scene_to_file("res://scenes/game.tscn")

func _start_tutorial() -> void:
	get_tree().change_scene_to_file("res://scenes/tutorial.tscn")

func _continue() -> void:
	if Sim.load_game():
		get_tree().change_scene_to_file("res://scenes/game.tscn")
