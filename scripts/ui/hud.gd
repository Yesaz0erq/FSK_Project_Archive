extends CanvasLayer
## In-game interface. Built in code so every number comes straight from Sim / Land / Data.

signal travel_requested(biome: String)
signal save_requested
signal load_requested
signal menu_requested
signal plot_action_requested(action: String, cell: Vector2i)

var view: Node3D                       # current BiomeView (set by game.gd)
var biome: String = "forest"
var _root: Control
var _tide_text: Label
var _tide_bar_holder: Control
var _clock: Label
var _speed_buttons: Dictionary = {}
var _tutorial_time_locked := false
var _last_wave_row := -1
var _tool_buttons: Dictionary = {}
var _stats_panel: Control
var _tools_panel: Control
var _biome_buttons: Dictionary = {}
var _inv_box: VBoxContainer
var _canister_preview: Label
var _inspect_box: VBoxContainer
var _tabs: TabContainer
var _inspect_toggle: Button
var _view_buttons: Dictionary = {}
var _toast_box: VBoxContainer
var _title_card: VBoxContainer
var _biome_name: Label
var _biome_subtitle: Label
var _hint: Label
var _legend: VBoxContainer
var _inspect_dirty: bool = true
var _inspect_timer: float = 0.0
var _last_inspect_cell := Vector2i(-2, -2)
var _tutorial_guided := false
var _inspect_collapsed := false
var _inspect_idle := 0.0

const ArchiveMark := preload("res://scripts/ui/archive_mark.gd")
const INSPECT_AUTO_COLLAPSE_SECONDS := 3.0
const INSPECT_LEFT := -396.0
const INSPECT_RIGHT := -16.0
const INSPECT_COLLAPSED_LEFT := 20.0
const INSPECT_COLLAPSED_RIGHT := 400.0
var _title_motion: Tween
var _tide_motion: Tween
var _inventory_rows: Dictionary = {}
var _inventory_queued := false
var _last_clock_second := -1
var _pantry_scroll: ScrollContainer
var _detail_motion: Tween
var _inspect_slide: Tween
var _detail_height := -1.0

const VIEW_MODES := [
	["none", "Normal"],
	["cultivation", "Cultivation"],
	["power", "Power"],
	["support", "Support"],
]

func _ready() -> void:
	layer = 5
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = UITheme.build()
	add_child(_root)
	_build_top_bar()
	_build_left()
	_build_right()
	_build_bottom()
	_build_toasts()
	for i in _root.get_child_count():
		var part: Control = _root.get_child(i)
		if part != _title_card and part != _inspect_toggle: UITheme.reveal(part, 0.3, 0.04 * i)
	Sim.inventory_changed.connect(_on_inventory_changed)
	Sim.stats_changed.connect(_refresh_top)
	Sim.machines_changed.connect(_on_machines_changed)
	Sim.cultivations_changed.connect(_on_board_changed)
	Sim.frames_changed.connect(_on_board_changed)
	Sim.toast.connect(show_toast)
	Land.tide_started.connect(_on_tide_started)
	Land.parcels_changed.connect(_on_parcels_changed)
	_refresh_inventory()
	_refresh_top()

func _on_machines_changed(_b: String) -> void:
	_inspect_dirty = true
	_refresh_biome_tabs()

func _on_board_changed(_b: String) -> void:
	_inspect_dirty = true

func _on_tide_started(edge: int) -> void:
	show_toast(tr("Tide arriving: %s") % [tr(["West", "East", "North", "South"][edge])], UITheme.BRASS)

func _on_parcels_changed(b: String) -> void:
	if b == biome: _inspect_dirty = true

# ================================================================ layout
func _panel(parent: Control) -> PanelContainer:
	var p := PanelContainer.new()
	parent.add_child(p)
	return p

func _build_top_bar() -> void:
	var p := _panel(_root)
	_stats_panel = p
	p.set_anchors_preset(Control.PRESET_TOP_LEFT)
	p.offset_left = 16; p.offset_right = 16; p.offset_top = 12; p.offset_bottom = 82
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	p.add_child(h)
	var mark := ArchiveMark.new()
	mark.custom_minimum_size = Vector2(38, 40)
	h.add_child(mark)
	var logo := VBoxContainer.new()
	logo.add_theme_constant_override("separation", -4)
	logo.add_child(UITheme.label(tr("Project Archive"), 22, UITheme.CREAM, true))
	_clock = UITheme.label(tr("Day %d · %02d:%02d") % [1, 6, 0], 12, UITheme.MUTED)
	logo.add_child(_clock)
	h.add_child(logo)
	h.add_child(VSeparator.new())
	var ev := VBoxContainer.new()
	ev.add_theme_constant_override("separation", 2)
	ev.add_child(UITheme.label(tr("Tide"), 11, UITheme.MUTED))
	_tide_bar_holder = Control.new()
	_tide_bar_holder.custom_minimum_size = Vector2(170, 12)
	ev.add_child(_tide_bar_holder)
	_tide_text = UITheme.label("", 12, Color("8ad0f0"))
	ev.add_child(_tide_text)
	h.add_child(ev)
	h.add_child(VSeparator.new())
	for s: Array in [["II", 0.0], ["1x", 1.0], ["3x", 3.0]]:
		var b := Button.new()
		b.text = s[0]
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(40, 0)
		b.focus_mode = Control.FOCUS_NONE
		var sp: float = s[1]
		UITheme.button_motion(b)
		b.pressed.connect(func() -> void: _set_speed(sp))
		h.add_child(b)
		_speed_buttons[sp] = b
	var dock := _panel(_root)
	dock.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	dock.offset_left = -255
	dock.offset_right = 255
	dock.offset_top = -92
	dock.offset_bottom = -42
	dock.add_theme_stylebox_override("panel", UITheme.frame(UITheme.BG, 9))
	var bh := HBoxContainer.new()
	bh.add_theme_constant_override("separation", 5)
	dock.add_child(bh)
	for i in range(Data.biome_order.size()):
		var id: String = Data.biome_order[i]
		var b := Button.new()
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.icon = UITheme.icon(id, Color(str(Data.biomes[id].palette.accent)))
		b.text = "%s  F%d" % [Data.biome_name(id), i + 1]
		b.focus_mode = Control.FOCUS_NONE
		b.toggle_mode = true
		UITheme.button_motion(b)
		b.pressed.connect(func() -> void: travel_requested.emit(id))
		bh.add_child(b)
		_biome_buttons[id] = b
	var tools_panel := _panel(_root)
	_tools_panel = tools_panel
	tools_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	tools_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tools_panel.offset_left = -16
	tools_panel.offset_right = -16
	tools_panel.offset_top = 12
	tools_panel.offset_bottom = 82
	tools_panel.add_theme_stylebox_override("panel", UITheme.frame(UITheme.BG, 9))
	var tools_row := HBoxContainer.new()
	tools_row.add_theme_constant_override("separation", 4)
	tools_panel.add_child(tools_row)
	for s2: Array in [[tr("Tide"), "tide"], [tr("Glossary"), "glossary"], [tr("Settings"), "settings"], [tr("Save"), "save"], [tr("Load"), "load"], [tr("Menu"), "menu"]]:
		var b := Button.new()
		b.text = s2[0]
		b.focus_mode = Control.FOCUS_NONE
		var action: String = s2[1]
		b.icon = UITheme.icon(action)
		b.custom_minimum_size.x = 64
		UITheme.button_motion(b)
		b.pressed.connect(func() -> void: _top_action(action))
		tools_row.add_child(b)
		_tool_buttons[action] = b

func set_tutorial_guidance(guided: bool) -> void:
	_tutorial_guided = guided
	for panel: Control in _root.get_children():
		if panel == _tabs:
			panel.visible = not guided and not _inspect_collapsed
		elif panel == _inspect_toggle:
			panel.visible = not guided and _inspect_collapsed
		else:
			panel.visible = not guided or panel == _stats_panel or panel == _tools_panel
	for action: String in _tool_buttons:
		_tool_buttons[action].visible = action == "menu" or (not guided and action not in ["save", "load"])
	if not guided: _inspect_idle = 0.0
	_refresh_top()

func set_tutorial_time_locked(locked: bool) -> void:
	_tutorial_time_locked = locked
	for button: Button in _speed_buttons.values():
		button.disabled = locked
	_refresh_top()

func time_control_at(point: Vector2) -> bool:
	for button: Button in _speed_buttons.values():
		if button.is_visible_in_tree() and not button.disabled and button.get_global_rect().has_point(point):
			return true
	return false

func _build_left() -> void:
	var p := _panel(_root)
	p.set_anchors_preset(Control.PRESET_TOP_LEFT)
	p.offset_left = 16; p.offset_right = 276; p.offset_top = 104; p.offset_bottom = 104
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	v.add_child(UITheme.label(tr("Shared Larder"), 20, UITheme.BRASS, true))
	v.add_child(HSeparator.new())
	v.tooltip_text = tr("All four scenes share these goods.")
	var sc := ScrollContainer.new()
	_pantry_scroll = sc
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	_inv_box = VBoxContainer.new()
	_inv_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inv_box.add_theme_constant_override("separation", 3)
	sc.add_child(_inv_box)
	v.add_child(HSeparator.new())
	_canister_preview = UITheme.label("", 12, UITheme.JADE)
	_canister_preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_canister_preview.custom_minimum_size = Vector2(220, 0)
	v.add_child(_canister_preview)

	var overlay_panel := _panel(_root)
	overlay_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	overlay_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	overlay_panel.offset_left = 16
	overlay_panel.offset_right = 276
	overlay_panel.offset_top = -184
	overlay_panel.offset_bottom = -42
	var overlay := VBoxContainer.new()
	overlay.add_theme_constant_override("separation", 7)
	overlay_panel.add_child(overlay)
	overlay.add_child(UITheme.label(tr("Land view  (V)"), 16, UITheme.JADE, true))
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 4)
	g.add_theme_constant_override("v_separation", 4)
	for mode: Array in VIEW_MODES:
		var b := Button.new()
		b.text = tr(mode[1])
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 14)
		var id: String = mode[0]
		UITheme.button_motion(b)
		b.pressed.connect(func() -> void: set_view_mode(id))
		g.add_child(b)
		_view_buttons[id] = b
	overlay.add_child(g)
	_legend = VBoxContainer.new()
	_legend.add_theme_constant_override("separation", 2)
	overlay.add_child(_legend)
	_view_buttons["none"].button_pressed = true
	_refresh_legend("none")

func _build_right() -> void:
	_tabs = TabContainer.new()
	_root.add_child(_tabs)
	_tabs.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_tabs.offset_left = INSPECT_LEFT; _tabs.offset_right = INSPECT_RIGHT; _tabs.offset_top = 104; _tabs.offset_bottom = 420
	var s1 := ScrollContainer.new()
	s1.name = tr("Plot")
	s1.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_inspect_box = VBoxContainer.new()
	_inspect_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspect_box.add_theme_constant_override("separation", 6)
	s1.add_child(_inspect_box)
	_tabs.add_child(s1)
	_inspect_toggle = Button.new()
	_inspect_toggle.text = "◀ " + tr("Plot")
	_inspect_toggle.focus_mode = Control.FOCUS_NONE
	_inspect_toggle.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_inspect_toggle.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_inspect_toggle.offset_left = INSPECT_RIGHT
	_inspect_toggle.offset_right = INSPECT_RIGHT
	_inspect_toggle.offset_top = 104
	_inspect_toggle.offset_bottom = 140
	_inspect_toggle.custom_minimum_size = Vector2(88, 36)
	UITheme.button_motion(_inspect_toggle)
	_inspect_toggle.pressed.connect(show_inspector)
	_inspect_toggle.hide()
	_root.add_child(_inspect_toggle)
	_root.resized.connect(_fit_details)
	_inspect_box.minimum_size_changed.connect(_fit_details, CONNECT_DEFERRED)

func show_inspector() -> void:
	_inspect_idle = 0.0
	_inspect_dirty = true
	if not _inspect_collapsed: return
	_inspect_collapsed = false
	if _tutorial_guided: return
	_inspect_toggle.hide()
	if _tabs.has_meta(&"reveal"):
		var rev: Tween = _tabs.get_meta(&"reveal")
		if rev: rev.kill()
	if _inspect_slide: _inspect_slide.kill()
	_tabs.show()
	_inspect_slide = _tabs.create_tween().set_parallel(true).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	_inspect_slide.tween_property(_tabs, "offset_left", INSPECT_LEFT, 0.22)
	_inspect_slide.tween_property(_tabs, "offset_right", INSPECT_RIGHT, 0.22)
	_inspect_slide.tween_property(_tabs, "modulate:a", 1.0, 0.18)

func collapse_inspector() -> void:
	if _inspect_collapsed: return
	_inspect_collapsed = true
	if _tutorial_guided: return
	if _tabs.has_meta(&"reveal"):
		var rev: Tween = _tabs.get_meta(&"reveal")
		if rev: rev.kill()
	if _inspect_slide: _inspect_slide.kill()
	_inspect_slide = _tabs.create_tween().set_parallel(true).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
	_inspect_slide.tween_property(_tabs, "offset_left", INSPECT_COLLAPSED_LEFT, 0.24)
	_inspect_slide.tween_property(_tabs, "offset_right", INSPECT_COLLAPSED_RIGHT, 0.24)
	_inspect_slide.tween_property(_tabs, "modulate:a", 0.0, 0.2)
	_inspect_slide.chain().tween_callback(_finish_collapse)

func _finish_collapse() -> void:
	if _inspect_collapsed and not _tutorial_guided:
		_tabs.hide()
		_inspect_toggle.show()
		UITheme.reveal(_inspect_toggle, 0.16)

func _fit_details() -> void:
	var target := _inspect_box.get_combined_minimum_size().y + 72.0
	var height := clampf(target, 160.0, _root.size.y - 146.0)
	if is_equal_approx(height, _detail_height): return
	_detail_height = height
	if _detail_motion: _detail_motion.kill()
	_detail_motion = _tabs.create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	_detail_motion.tween_property(_tabs, "size:y", height, 0.25)

func _build_bottom() -> void:
	_hint = UITheme.label("", 14, UITheme.MUTED)
	set_hint_text()
	_hint.add_theme_stylebox_override("normal", UITheme.box(Color("101b2cf2"), UITheme.BORDER, 3, 1, 4))
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.offset_left = -410
	_hint.offset_right = 410
	_hint.offset_top = -28
	_hint.offset_bottom = -4
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_hint)

func set_hint_text(custom: String = "") -> void:
	if custom != "":
		_hint.text = custom
		return
	var zh := Settings.language == "zh_CN"
	_hint.text = "按住右键打开轮盘：清理附着物 · 播撒生灵/余烬 · 放置机架 · 注入永恒/静默 · 铲除/拆除" if zh else "Hold right-click for wheel: Clear · Plant Life/Ember · Place Frame · Inject Eternity/Silence · Dismantle"

func _build_toasts() -> void:
	_toast_box = VBoxContainer.new()
	_toast_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast_box.offset_top = 100
	_toast_box.offset_left = -240
	_toast_box.offset_right = 240
	_toast_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_toast_box)
	_title_card = VBoxContainer.new()
	_title_card.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_title_card.offset_left = -260
	_title_card.offset_right = 260
	_title_card.offset_top = 145
	_title_card.offset_bottom = 222
	_title_card.add_theme_constant_override("separation", -3)
	_title_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_biome_name = UITheme.label("", 37, UITheme.CREAM, true)
	_biome_subtitle = UITheme.label("", 19, UITheme.JADE)
	for part: Label in [_biome_name, _biome_subtitle]:
		part.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		part.mouse_filter = Control.MOUSE_FILTER_IGNORE
		part.add_theme_color_override("font_outline_color", Color("102230"))
		part.add_theme_constant_override("outline_size", 5)
		_title_card.add_child(part)
	_title_card.modulate.a = 0.0
	_root.add_child(_title_card)

# ================================================================ refresh
func _on_inventory_changed() -> void:
	if _inventory_queued: return
	_inventory_queued = true
	_apply_inventory.call_deferred()

func _apply_inventory() -> void:
	_inventory_queued = false
	_refresh_inventory()
	_inspect_dirty = true

func set_biome(id: String, new_view: Node3D) -> void:
	biome = id
	view = new_view
	view.hovered.connect(func(_c: Vector2i) -> void:
		if _inspect_cell() != _last_inspect_cell: _inspect_dirty = true)
	var mode: String = "none"
	for k: String in _view_buttons:
		if _view_buttons[k].button_pressed: mode = k
	view.set_overlay(mode)
	_refresh_biome_tabs()
	_last_inspect_cell = Vector2i(-2, -2)
	_inspect_dirty = true
	var sub: String = str(Data.biomes[id].get("subtitle", ""))
	_biome_name.text = Data.biome_name(id)
	_biome_subtitle.text = sub
	if _title_motion: _title_motion.kill()
	_title_motion = _title_card.create_tween().set_trans(Tween.TRANS_SINE)
	var tw := _title_motion
	_title_card.modulate.a = 0.0
	tw.tween_property(_title_card, "modulate:a", 1.0, 0.35)
	tw.tween_interval(1.2)
	tw.tween_property(_title_card, "modulate:a", 0.0, 0.8)

func _refresh_biome_tabs() -> void:
	for id: String in _biome_buttons:
		var b: Button = _biome_buttons[id]
		b.button_pressed = id == biome
		var n: int = Sim.machines_in(id).size()
		b.text = "%s (%d)" % [Data.biome_name(id), n]

func _refresh_top() -> void:
	var zh := Settings.language == "zh_CN"
	var ratio := 0.0
	if not Land.tide_state.is_empty():
		var row := int(Land.tide_state.row)
		ratio = float(row) / Land.GRID
		_tide_text.text = ("潮汐推进  %d / %d" if zh else "Wave  %d / %d") % [row, Land.GRID]
	elif Settings.tide_seconds > 0.0:
		ratio = clampf(Land.tide_elapsed / Settings.tide_seconds, 0.0, 1.0)
		_tide_text.text = ("距下次潮汐  %d 秒" if zh else "Next tide in %ds") % ceili(maxf(0.0, Settings.tide_seconds - Land.tide_elapsed))
	else:
		_tide_text.text = "手动触发" if zh else "Manual tide"
	if _tide_bar_holder.get_child_count() == 0:
		_tide_bar_holder.add_child(UITheme.bar(ratio, UITheme.JADE, 170, 12))
	else:
		var fill := _tide_bar_holder.get_child(0).get_node("Fill") as ColorRect
		if _tide_motion: _tide_motion.kill()
		_tide_motion = fill.create_tween().set_trans(Tween.TRANS_SINE)
		_tide_motion.tween_property(fill, "size:x", 168.0 * ratio, 0.18)
	for sp: float in _speed_buttons:
		var active: bool = (Sim.paused and sp == 0.0) or (not Sim.paused and is_equal_approx(Sim.time_scale, sp))
		_speed_buttons[sp].set_pressed_no_signal(active)
	_refresh_biome_tabs()

static func _fmt_pct(value: float) -> String:
	var rounded := snappedf(value, 0.1)
	if is_equal_approx(rounded, roundf(rounded)):
		return "%d%%" % int(roundf(rounded))
	return "%.1f%%" % rounded

func _refresh_inventory() -> void:
	for id: String in Data.item_order:
		var count: int = Sim.count(id)
		var row: HBoxContainer = _inventory_rows.get(id)
		if not row:
			row = HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			row.tooltip_text = str(Data.items[id].get("description", ""))
			var icon := TextureRect.new()
			icon.texture = Art.item(id)
			icon.custom_minimum_size = Vector2(22, 22)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			row.add_child(icon)
			var name_l := UITheme.label(Data.item_name(id), 15 if Settings.language == "zh_CN" else 13)
			name_l.name = "ItemName"
			name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(name_l)
			var quantity := UITheme.label("", 16, UITheme.BRASS)
			quantity.name = "Quantity"
			row.add_child(quantity)
			_inv_box.add_child(row)
			_inventory_rows[id] = row
		var quantity: Label = row.get_node("Quantity")
		var name_l: Label = row.get_node("ItemName")
		var next_text := str(count)
		name_l.add_theme_color_override("font_color", UITheme.CREAM if count > 0 else UITheme.MUTED)
		quantity.add_theme_color_override("font_color", Data.item_color(id).lightened(0.15) if count > 0 else UITheme.MUTED)
		if quantity.text != next_text:
			quantity.text = next_text
			if count > 0: UITheme.reveal(quantity, 0.22)
	_pantry_scroll.custom_minimum_size.y = minf(260.0, maxi(1, _inventory_rows.size()) * 27.0)
	var zh := Settings.language == "zh_CN"
	var latest := Sim.latest_canister()
	if latest.is_empty():
		_canister_preview.text = "最近产出：暂无能量罐" if zh else "Latest canister: None"
		_canister_preview.add_theme_color_override("font_color", UITheme.MUTED)
	else:
		var cname := Data.item_name(str(latest.get("item", "mixed_canister")))
		var lp := _fmt_pct(float(latest.get("life_pct", 0.0)))
		var ep := _fmt_pct(float(latest.get("ember_pct", 0.0)))
		var ip := _fmt_pct(float(latest.get("impurity_pct", 0.0)))
		_canister_preview.text = ("最近：%s\n生灵 %s · 余烬 %s · 杂质 %s" if zh else "Latest: %s\nLife %s · Ember %s · Impurity %s") % [cname, lp, ep, ip]
		_canister_preview.add_theme_color_override("font_color", Data.item_color(str(latest.get("item", "mixed_canister"))).lightened(0.1))

func _process(delta: float) -> void:
	if not Sim.running: return
	var row := int(Land.tide_state.get("row", -1))
	if row != _last_wave_row:
		_last_wave_row = row
		_refresh_top()
	var t: int = int(Sim.game_time)
	if _last_clock_second != t:
		_last_clock_second = t
		var day_minutes: int = 360 + (t % 600) * 1080 / 600
		_clock.text = tr("Day %d · %02d:%02d") % [t / 600 + 1, day_minutes / 60, day_minutes % 60]
	_inspect_timer -= delta
	var c: Vector2i = _inspect_cell()
	if c != _last_inspect_cell:
		if Land.in_grid(c):
			show_inspector()
		else:
			_last_inspect_cell = c
			_inspect_dirty = true
	var mouse_pos := _root.get_global_mouse_position()
	var over_inspector := not _inspect_collapsed and _tabs.visible and _tabs.get_global_rect().has_point(mouse_pos)
	if over_inspector:
		_inspect_idle = 0.0
	elif not _inspect_collapsed and not _tutorial_guided and not Settings.is_open():
		_inspect_idle += delta
		if _inspect_idle >= INSPECT_AUTO_COLLAPSE_SECONDS and not Land.in_grid(view.selected_cell):
			collapse_inspector()
	var interacting := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and over_inspector
	if not _inspect_collapsed and not interacting and (_inspect_timer <= 0.0 or _inspect_dirty):
		_inspect_timer = 0.2
		if _inspect_dirty or c != _last_inspect_cell or (not Sim.paused and _has_live_cell(c)):
			_refresh_inspector()
		_inspect_dirty = false

func _has_live_cell(c: Vector2i) -> bool:
	return Land.in_grid(c) and (not Sim.frame_at(biome, c).is_empty() or not Sim.machine_at(biome, c).is_empty())

func _inspect_cell() -> Vector2i:
	if view == null: return Vector2i(-1, -1)
	if Land.in_grid(view.selected_cell): return view.selected_cell
	return view.hover_cell if Land.in_grid(view.hover_cell) else view.selected_cell

# ================================================================ inspector
func _refresh_inspector() -> void:
	var c: Vector2i = _inspect_cell()
	_last_inspect_cell = c
	_fit_details()
	for ch in _inspect_box.get_children():
		_inspect_box.remove_child(ch)
		ch.queue_free()
	var zh := Settings.language == "zh_CN"
	if not Land.in_grid(c):
		_inspect_box.add_child(UITheme.label(tr("Hover or click a plot"), 18, UITheme.BRASS, true))
		var help := UITheme.label(tr("Plots hold terrain, support, wild attachments, and stability. Clear wild attachments to sow Life/Ember cultivations or place Machine Frames, and use neighboring terrain and wild attachments as catalysts for differentiation."), 13, UITheme.MUTED)
		help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		help.custom_minimum_size = Vector2(320, 0)
		_inspect_box.add_child(help)
		return
	var p: Dictionary = Land.get_parcel(biome, c)
	var head := HBoxContainer.new()
	var title := UITheme.label(str(p.land_name), 20, UITheme.CREAM, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(UITheme.label("%s%d" % [char(65 + c.x), c.y + 1], 14, UITheme.MUTED))
	_inspect_box.add_child(head)

	var status_line := ("支撑 %d" if zh else "Support %d") % int(p.support)
	if bool(p.stabilized):
		status_line += " · 稳固" if zh else " · Stabilized"
	elif str(p.flip_to) != "" and not (Land.is_river_terrain(str(p.land)) and not Land.ENABLE_RIVER_TIDE_FLOW):
		var target_name := str(Data.land_types.get(str(p.flip_to), {}).get("name", p.flip_to))
		status_line += (" · 潮汐翻面→%s" if zh else " · Flips -> %s") % target_name
	elif Land.is_river_terrain(str(p.land)) and not Land.ENABLE_RIVER_TIDE_FLOW:
		status_line += " · 静态障碍" if zh else " · Static obstacle"
	_inspect_box.add_child(UITheme.label(status_line, 15, UITheme.JADE))

	var rule: Dictionary = Data.land_types[p.land].sheet
	if not rule.is_empty():
		var base_info := tr("Base: %s · Tide: %s") % [rule.base, rule.get("tide_description", rule.tide)]
		var base_label := UITheme.label(base_info, 14, UITheme.MUTED)
		base_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_inspect_box.add_child(base_label)

	var machine := Sim.machine_at(biome, c)
	var frame := Sim.frame_at(biome, c)
	var cult := Sim.cultivation_at(biome, c)

	if not machine.is_empty():
		_machine_section(machine)
	elif not frame.is_empty():
		_frame_section(frame, c)
	elif not cult.is_empty():
		_cultivation_section(cult, c)
	else:
		_empty_plot_section(p, c)

func _section(text: String) -> void:
	var l := UITheme.label(text, 16, UITheme.BRASS, true)
	_inspect_box.add_child(HSeparator.new())
	_inspect_box.add_child(l)

func _action_button(caption: String, action: String, cell: Vector2i, reason: String = "", tint: Color = Color.WHITE) -> Button:
	var b := Button.new()
	b.text = caption
	b.disabled = reason != ""
	b.tooltip_text = reason
	if tint != Color.WHITE and not b.disabled:
		b.add_theme_color_override("font_color", tint)
	UITheme.button_motion(b)
	b.pressed.connect(func() -> void: plot_action_requested.emit(action, cell))
	_inspect_box.add_child(b)
	return b

func _empty_plot_section(p: Dictionary, c: Vector2i) -> void:
	var zh := Settings.language == "zh_CN"
	var sheet: Dictionary = Data.land_types[p.land].sheet
	if sheet.attachment != "/":
		_section("野生附着物" if zh else "Wild Attachment")
		if str(p.attachment) != "":
			var att_info := UITheme.label(("%s会阻挡本格播种和放置机架，可催化邻格生长。" if zh else "%s (blocks same-cell planting/frames; catalyzes neighbors)") % sheet.attachment_name, 14, UITheme.CREAM)
			att_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_inspect_box.add_child(att_info)
			_action_button(tr("Clear attachment"), "clear", c)
		else:
			_inspect_box.add_child(UITheme.label("已清理（可种植 / 可放置机架）" if zh else "Cleared (open ground)", 12, UITheme.MUTED))
	_section("自然培育与机架" if zh else "Cultivation & Frame")
	_action_button("播撒生灵幼芽（1 生灵点）" if zh else "Plant Life Sprout (1 Life)", "plant_life", c, Sim.can_plant_cultivation("life", biome, c), Data.item_color("life"))
	_action_button("播撒余烬晶胚（1 余烬点）" if zh else "Plant Ember Germ (1 Ember)", "plant_ember", c, Sim.can_plant_cultivation("ember", biome, c), Data.item_color("ember"))
	_action_button("放置机器框架（1 机器框架）" if zh else "Place Machine Frame (1 Frame)", "place_frame", c, Sim.can_place_frame(biome, c), Data.item_color("machine_frame"))

func _cultivation_section(cult: Dictionary, c: Vector2i) -> void:
	var zh := Settings.language == "zh_CN"
	var line := str(cult.get("line", "life"))
	var level := int(cult.get("level", 0))
	var species := str(cult.get("species", ""))
	var status := str(cult.get("status", "seedling"))
	var line_label := ("生灵线 · 植物" if zh else "Life · Plant") if line == "life" else ("余烬线 · 矿石" if zh else "Ember · Ore")
	var display_name := Data.seedling_name(line) if level == 0 or species == "" else Data.cultivation_name(species)
	var max_lv := int(Data.cultivations.get(species, {}).get("max_level", Data.cultivation_max_level))
	_section("%s  Lv.%d/%d" % [display_name, level, max_lv])
	_inspect_box.add_child(UITheme.label(line_label, 13, Data.item_color(line)))

	var state_text := ""
	var state_color := UITheme.JADE
	match status:
		"seedling":
			state_text = "状态：幼体（待首次潮汐分化定型）" if zh else "Status: Seedling (differentiates on next tide)"
			state_color = UITheme.JADE
		"growing":
			state_text = "状态：成长中" if zh else "Status: Growing"
			state_color = UITheme.GOOD
		"stagnant":
			state_text = "状态：停滞（不掉级，满足条件后恢复升阶）" if zh else "Status: Stagnant (level retained until condition met)"
			state_color = UITheme.BRASS
		"maxed":
			state_text = "状态：满级" if zh else "Status: Maxed"
			state_color = Color("f6df8c")
	var state_lbl := UITheme.label(state_text, 13, state_color)
	state_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspect_box.add_child(state_lbl)

	if level == 0 or species == "":
		var predicted := Sim.predict_differentiation(line, biome, c)
		var pred_name := Data.cultivation_name(predicted)
		var pred_lbl := UITheme.label(("当前邻格预计分化：%s (Lv.1)" if zh else "Predicted differentiation: %s (Lv.1)") % pred_name, 13, UITheme.GOOD)
		pred_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_inspect_box.add_child(pred_lbl)
		_inspect_box.add_child(UITheme.label(tr("Points %d · Power %d%%") % [0, 0], 13, UITheme.MUTED))
		for id: String in Data.cultivations_for_line(line):
			var rule: Dictionary = Data.cultivations[id]
			var condition := UITheme.label("%s · %s" % [rule.name, rule.condition_text["1"]], 13, UITheme.MUTED)
			condition.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_inspect_box.add_child(condition)
	else:
		var def: Dictionary = Data.cultivations[species]
		var role_map := {
			"yield": "点数产出型" if zh else "Point Yield",
			"power": "供能原材型" if zh else "Power Source",
			"dual": "高阶双效[供能+产出]" if zh else "Dual [Power + Yield]",
		}
		var area_map := {
			"self": "单格自身" if zh else "Self (1 tile)",
			"adjacent": "周围四格" if zh else "Adjacent (4 tiles)",
			"surrounding": "周围八格" if zh else "Surrounding (8 tiles)",
		}
		_inspect_box.add_child(UITheme.label("%s · %s" % [role_map.get(str(def.role), def.role), area_map.get(str(def.area), def.area)], 13, UITheme.CREAM))
		var yield_val := Sim.cultivation_point_yield(cult)
		var power_val := Sim.cultivation_power_pct(cult)
		if yield_val > 0:
			var pt_name := Data.item_name(line)
			_inspect_box.add_child(UITheme.label(("潮汐点数产出：+%d %s" if zh else "Tidal point yield: +%d %s") % [yield_val, pt_name], 14, UITheme.GOOD))
		if power_val > 0.0:
			_inspect_box.add_child(UITheme.label(("供能原材浓度贡献：%s" if zh else "Power source contribution: %s") % _fmt_pct(power_val), 14, UITheme.JADE))
		if level < max_lv:
			var next_lv := level + 1
			var cond_text := str(def.get("condition_text", {}).get(str(next_lv), ""))
			var met := Sim.cultivation_next_condition_met(cult)
			var mark := "✓ " if met else "✗ "
			var cond_lbl := UITheme.label((("Lv.%d 升阶条件：%s%s" if zh else "Lv.%d condition: %s%s") % [next_lv, mark, cond_text]), 13, UITheme.GOOD if met else UITheme.BRASS)
			cond_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_inspect_box.add_child(cond_lbl)
		else:
			_inspect_box.add_child(UITheme.label("已达最高等级（Lv.3）" if zh else "Maximum level reached (Lv.3)", 12, UITheme.MUTED))
	_action_button(tr("Uproot"), "uproot", c, "", UITheme.BAD)

func _frame_section(f: Dictionary, c: Vector2i) -> void:
	var zh := Settings.language == "zh_CN"
	_section("机器框架（未分化）" if zh else "Machine Frame (Unformed)")
	var et := int(f.get("eternity", 0))
	var si := int(f.get("silence", 0))
	_inspect_box.add_child(UITheme.label(("已注入配比：永恒 %d/1 · 静默 %d/1" if zh else "Injected: Eternity %d/1 · Silence %d/1") % [et, si], 14, UITheme.CREAM))
	var stage := str(f.get("stage", "empty"))
	var rem := float(f.get("remaining", 0.0))
	var status_lbl := UITheme.label(Sim.frame_text(f), 14, UITheme.GOOD if stage == "forming" else UITheme.JADE)
	status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspect_box.add_child(status_lbl)
	if stage == "window":
		_inspect_box.add_child(UITheme.bar(1.0 - rem / Sim.FRAME_WINDOW_SECONDS, UITheme.BRASS, 280, 10))
	elif stage == "forming":
		_inspect_box.add_child(UITheme.bar(1.0 - rem / Sim.FRAME_FORM_SECONDS, UITheme.JADE, 280, 10))
	var formula_hint := UITheme.label("配比：1恒→播种器 · 1静→收集器 · 1恒+1静→提取器" if zh else "1 Eternity->Propagator · 1 Silence->Collector · 1+1->Extractor", 12, UITheme.MUTED)
	formula_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspect_box.add_child(formula_hint)
	_action_button("注入 1 永恒点" if zh else "Inject 1 Eternity", "inject_eternity", c, Sim.can_inject_frame(biome, c, "eternity"), Data.item_color("eternity"))
	_action_button("注入 1 静默点" if zh else "Inject 1 Silence", "inject_silence", c, Sim.can_inject_frame(biome, c, "silence"), Data.item_color("silence"))
	_action_button("拆除机架（全额返还）" if zh else "Dismantle Frame (Full Refund)", "dismantle_frame", c, "", UITheme.BAD)

func _machine_section(m: Dictionary) -> void:
	var def: Dictionary = Data.machines[m.type]
	var zh := Settings.language == "zh_CN"
	_section(str(def.name))
	var status_col := UITheme.GOOD if m.enabled else UITheme.MUTED
	if m.enabled and str(m.type) == "extractor" and not bool(Sim.preview_extractor(str(m.biome), m.cell).active):
		status_col = UITheme.BAD
	_inspect_box.add_child(UITheme.label(str(m.status), 14, status_col))
	var description := UITheme.label(str(def.description), 13, UITheme.CREAM)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspect_box.add_child(description)
	match str(m.type):
		"propagator":
			var pprev := Sim.preview_propagator(str(m.biome), m.cell)
			_inspect_box.add_child(UITheme.label(("四邻可改造土地：%d / %d 格" if zh else "Modifiable neighbors: %d / %d") % [int(pprev.modifiable), int(pprev.total_neighbors)], 13, UITheme.JADE))
			_inspect_box.add_child(UITheme.label(("累计改造：%d 格次" if zh else "Plots transformed: %d") % int(m.cycles), 13, UITheme.MUTED))
		"collector":
			var cprev := Sim.preview_collector(str(m.biome), m.cell)
			_inspect_box.add_child(UITheme.label(("下次潮汐预计收集：+%d 生灵 · +%d 余烬" if zh else "Next tide yield: +%d Life · +%d Ember") % [int(cprev.life), int(cprev.ember)], 14, UITheme.GOOD if (int(cprev.life) + int(cprev.ember)) > 0 else UITheme.MUTED))
			_inspect_box.add_child(UITheme.label(("累计收集点数：%d" if zh else "Total points collected: %d") % int(m.cycles), 13, UITheme.JADE))
		"extractor":
			var eprev := Sim.preview_extractor(str(m.biome), m.cell)
			var active: bool = bool(eprev.active) and m.enabled
			var src_text := ("四邻供能来源：%d 个（%s）" if zh else "Adjacent power sources: %d (%s)") % [int(eprev.source_count), tr("Paused") if not m.enabled else (("已启动" if active else "待机，需 ≥2") if zh else ("Active" if active else "Standby, need ≥2"))]
			_inspect_box.add_child(UITheme.label(src_text, 14, UITheme.GOOD if active else UITheme.BAD))
			var cname := str(eprev.canister_name)
			var lp := _fmt_pct(float(eprev.life_pct))
			var ep := _fmt_pct(float(eprev.ember_pct))
			var ip := _fmt_pct(float(eprev.impurity_pct))
			_inspect_box.add_child(UITheme.label(("预计罐型：%s" if zh else "Predicted canister: %s") % (cname if active else ("—" if zh else "None")), 14, Data.item_color(str(eprev.canister_id)) if active else UITheme.MUTED))
			_inspect_box.add_child(UITheme.label(("预计成分：生灵 %s / 余烬 %s / 杂质 %s" if zh else "Purity: Life %s / Ember %s / Impurity %s") % [lp, ep, ip], 13, UITheme.CREAM))
			_inspect_box.add_child(_purity_bar(float(eprev.life_pct), float(eprev.ember_pct), float(eprev.impurity_pct)))
			_inspect_box.add_child(UITheme.label(("累计产出：%d 罐" if zh else "Total canisters: %d") % int(m.cycles), 13, UITheme.JADE))
	var toggle := Button.new()
	toggle.text = tr("Pause") if m.enabled else tr("Resume")
	UITheme.button_motion(toggle)
	toggle.pressed.connect(func() -> void: Sim.toggle_enabled(int(m.uid)); _inspect_dirty = true)
	_inspect_box.add_child(toggle)
	_action_button("拆除（返还 1 机器框架）" if zh else "Dismantle (+1 Frame)", "dismantle", m.cell, "", UITheme.BAD)

func _purity_bar(life_pct: float, ember_pct: float, impurity_pct: float) -> Control:
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(280, 12)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := ColorRect.new()
	bg.color = Color("0b1421")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.add_child(bg)
	var inner_w := 278.0
	var x := 1.0
	for seg: Array in [[life_pct, Color("6be3a8")], [ember_pct, Color("f08a54")], [impurity_pct, Color("667282")]]:
		var w := inner_w * clampf(float(seg[0]) / 100.0, 0.0, 1.0)
		if w <= 0.5: continue
		var rect := ColorRect.new()
		rect.color = seg[1]
		rect.position = Vector2(x, 1)
		rect.size = Vector2(w, 10)
		holder.add_child(rect)
		x += w
	return holder

# ================================================================ actions
func set_view_mode(mode: String) -> void:
	if not _view_buttons.has(mode): mode = "none"
	for k: String in _view_buttons: _view_buttons[k].button_pressed = k == mode
	if view: view.set_overlay(mode)
	_refresh_legend(mode)

func _refresh_legend(mode: String) -> void:
	if _legend == null: return
	for ch in _legend.get_children(): ch.queue_free()
	var zh := Settings.language == "zh_CN"
	var text_str := ""
	match mode:
		"cultivation":
			text_str = "翠绿：生灵植物 · 暖橙：余烬矿石 · 青灰：空地 · 橄榄：野生催化附着物" if zh else "Green: Life plant · Orange: Ember ore · Teal: Open · Olive: Wild catalyst"
		"power":
			text_str = "亮绿：生灵供能原材 · 亮橙：余烬供能原材 · 冰蓝：提取器" if zh else "Green: Life power · Orange: Ember power · Cyan: Extractor"
		"support":
			text_str = "金绿：稳固土地 · 青蓝：可建土地 · 暗红：水域/静态障碍" if zh else "Gold-green: Stabilized · Teal: Playable · Red: Water/Obstacle"
		_:
			text_str = tr("Plot colour = land type.")
	var lbl := UITheme.label(text_str, 12, UITheme.MUTED)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.custom_minimum_size.x = 230
	_legend.add_child(lbl)

func cycle_view_mode() -> void:
	var cur: int = 0
	for i in range(VIEW_MODES.size()):
		if _view_buttons[VIEW_MODES[i][0]].button_pressed: cur = i
	set_view_mode(VIEW_MODES[(cur + 1) % VIEW_MODES.size()][0])

func _set_speed(sp: float) -> void:
	if _tutorial_time_locked: return
	if sp == 0.0: Sim.paused = not Sim.paused
	else:
		Sim.paused = false
		Sim.time_scale = sp
	_refresh_top()

func _top_action(action: String) -> void:
	match action:
		"tide":
			if Land.tide_state.is_empty(): Land.start_tide()
		"glossary": Settings.open_glossary()
		"settings": Settings.open()
		"save": save_requested.emit()
		"load": load_requested.emit()
		"menu": menu_requested.emit()

func show_toast(text: String, color: Color) -> void:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.box(UITheme.BG, color.darkened(0.3), 4, 1, 8))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UITheme.label(text, 14, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(l)
	_toast_box.add_child(p)
	while _toast_box.get_child_count() > 4: _toast_box.get_child(0).free()
	var tw := p.create_tween()
	p.modulate.a = 0.0
	tw.tween_property(p, "modulate:a", 1.0, 0.18)
	tw.tween_interval(3.0)
	tw.tween_property(p, "modulate:a", 0.0, 0.6)
	tw.tween_callback(p.queue_free)
