extends Node
const LIFE := Vector2i(2, 2)
const EMBER := Vector2i(8, 8)
const GRASS := LIFE + Vector2i.RIGHT
const SAND := EMBER + Vector2i.RIGHT
var han := RegEx.create_from_string(r"\p{sc=Han}")

func _ready() -> void:
	get_window().size = Vector2i(1600,960)
	Sim.new_game(2026)
	Sim.paused = true
	assert(Data.element_ids == ["life", "ember", "silence", "eternity"])
	var cell := Vector2i(3,4)
	var life := Sim.count("life")
	assert(Data.cultivations.size() == 6 and Data.item_order.size() == 8)
	Sim.step(120.0)
	assert(Sim.cycle == 7 and Land.tide_count == 1)
	assert(Sim.count("life") == life)
	_prepare_board()
	var game: Node = load("res://scenes/game.tscn").instantiate()
	add_child(game)
	for locale: String in ["zh_CN", "en", "zh_CN"]:
		Settings.language = locale
		Settings.apply_display()
		_check_language(game, locale == "zh_CN")
		await _check_glossary(locale)
	game.view.select_cell(cell)
	for mode in ["terrain","power","attachments","tide","grid","none"]: game.hud.set_view_mode(mode)
	await get_tree().create_timer(2.0).timeout
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("res://docs/world-terms-preview.png")
	print("TERMS CHECK OK: catalogs, cycle and tide, bilingual inspectors and glossary, catalysts, models, machine statuses, overlays")
	get_tree().quit()

func _prepare_board() -> void:
	Sim.new_game(2026)
	Sim.paused = true
	Sim.active_biome = "forest"
	var terrain := {}
	for host: Vector2i in [LIFE, EMBER]:
		terrain[Land.parcel_key("forest", host)] = "sheet_burnt"
		for n: Vector2i in Land.machine_neighbors(host, "surrounding"):
			terrain[Land.parcel_key("forest", n)] = "sheet_burnt" if host == LIFE else "sheet_river"
	terrain[Land.parcel_key("forest", GRASS)] = "sheet_grass"
	terrain[Land.parcel_key("forest", SAND)] = "sheet_sand"
	terrain[Land.parcel_key("forest", LIFE + Vector2i.UP)] = "sheet_oasis"
	terrain[Land.parcel_key("forest", EMBER + Vector2i.UP)] = "sheet_sand"
	for i in 3:
		var cell := Vector2i(4 + i, 5)
		terrain[Land.parcel_key("forest", cell)] = "sheet_burnt"
		Sim.machines[i + 1] = Sim._make_machine(Data.machine_order[i], "forest", cell, i + 1)
	Land.restore_terrain(terrain)
	Sim.toggle_enabled(1)
	assert(Sim.plant_cultivation("life", "forest", LIFE) == "")
	assert(Sim.plant_cultivation("ember", "forest", EMBER) == "")

func _inspector(game: Node, cell: Vector2i) -> String:
	game.view.select_cell(cell)
	game.hud._refresh_inspector()
	var lines: PackedStringArray = []
	for label: Label in game.hud._inspect_box.find_children("*", "Label", true, false):
		lines.append(label.text)
	return "\n".join(lines)

func _check_language(game: Node, zh: bool) -> void:
	assert(Sim.machines[1].status == ("已暂停" if zh else "Paused"))
	assert(Sim.machines[2].status == ("等待星刻" if zh else "Waiting for cycle"))
	assert(Sim.machines[3].status == ("待机" if zh else "Standby"))
	assert(_inspector(game, Vector2i(6, 5)).contains(Sim.machines[3].status))
	for land: Dictionary in Data.land_types.values():
		var sheet: Dictionary = land.sheet
		for label: String in [land.name, sheet.base]:
			if label != "/": assert((han.search(label) != null) == zh)
	for definition: Dictionary in Data.attachments.values():
		assert((han.search(definition.name) != null) == zh)
	for definition: Dictionary in Data.cultivations.values():
		for rule: String in definition.condition_text.values():
			assert((han.search(rule) != null) == zh)
	game.view._recolor_tiles()
	for cell: Vector2i in [GRASS, SAND]:
		var p := Land.get_parcel("forest", cell)
		var grass := cell == GRASS
		assert(p.land == ("sheet_grass" if grass else "sheet_sand"))
		assert(p.attachment == ("矮草丛" if grass else "矮灌木"))
		var tile: MeshInstance3D = game.view._tiles[cell]
		assert(tile.get_meta("wild") == p.attachment and tile.get_node("Wild").mesh != null)
		var text := _inspector(game, cell)
		assert(text.contains(p.land_name))
		if zh:
			assert(p.land_name == ("草地" if grass else "沙地") and text.contains(p.attachment))
		else:
			assert(p.land_name == ("Grass" if grass else "Sand"))
			assert(han.search(text) == null, text)
			assert(text.contains("Grass Tuft" if grass else "Low Shrub"))
	assert(Sim.predict_differentiation("life", "forest", LIFE) == "life_power_fern")
	assert(Sim.predict_differentiation("ember", "forest", EMBER) == "ember_power_crystal")

func _check_glossary(locale: String) -> void:
	Settings.open_glossary()
	await get_tree().process_frame
	var window := Settings._glossary
	var zh := locale == "zh_CN"
	assert(window.title == ("世界术语" if zh else "World glossary"))
	assert(window.get_ok_button().text == ("关闭" if zh else "Close"))
	var entries: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/glossary.json"))[locale]
	var seen := {}
	for button: Button in window.find_children("*", "Button", true, false):
		if not button.toggle_mode: continue
		button.pressed.emit()
		var term := button.text
		var definition: String = entries[term]
		var labels := window.find_children("*", "Label", true, false)
		assert(labels.any(func(l: Label) -> bool: return l.text == term))
		assert(labels.any(func(l: Label) -> bool: return l.text == definition))
		assert((han.search(term) != null) == zh and (han.search(definition) != null) == zh)
		seen[term] = true
	assert(seen.size() == entries.size() and seen.size() >= 16)
	window.hide()
	window.queue_free()
