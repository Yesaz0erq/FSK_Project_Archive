extends CanvasLayer
## In-game interface: the archivist's field cabinet. Built in code so every
## number comes straight from Sim / Land / Data.

signal travel_requested(biome: String)
signal save_requested
signal load_requested
signal menu_requested
signal plot_action_requested(action: String, cell: Vector2i)

const ArchiveMark := preload("res://scripts/ui/archive_mark.gd")
const TideGauge := preload("res://scripts/ui/widgets/tide_gauge.gd")
const DayDial := preload("res://scripts/ui/widgets/day_dial.gd")
const BiomeSeal := preload("res://scripts/ui/widgets/biome_seal.gd")
const INSPECT_AUTO_COLLAPSE_SECONDS := 3.0
const INSPECT_LEFT := -396.0
const INSPECT_RIGHT := -16.0
const INSPECT_COLLAPSED_LEFT := 20.0
const INSPECT_COLLAPSED_RIGHT := 400.0
const VIEW_MODES := [
	["none", "Normal"],
	["cultivation", "Cultivation"],
	["power", "Power"],
	["support", "Support"],
]
const VIEW_SWATCH := {"none": "c7b68a", "cultivation": "9fe08b", "power": "f08a54", "support": "68caca"}
const CATEGORY_NAMES := {
	"natural": ["自然点数", "Natural points"],
	"tech": ["工艺点数", "Craft points"],
	"frame": ["机架", "Frames"],
	"canister": ["能量罐", "Canisters"],
}

var view: Node3D                       # current BiomeView (set by game.gd)
var biome: String = "forest"
var _root: Control
var _tide_text: Label
var _tide_gauge: Control
var _day_dial: Control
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
var _canister_bar: Control
var _inspect_box: VBoxContainer
var _tabs: TabContainer
var _inspect_toggle: Button
var _view_buttons: Dictionary = {}
var _toast_box: VBoxContainer
var _title_card: VBoxContainer
var _title_flourish: Control
var _biome_name: Label
var _biome_subtitle: Label
var _hint: Label
var _hint_keys: HBoxContainer
var _hint_panel: PanelContainer
var _legend: VBoxContainer
var _inspect_dirty: bool = true
var _inspect_timer: float = 0.0
var _last_inspect_cell := Vector2i(-2, -2)
var _tutorial_guided := false
var _inspect_collapsed := false
var _inspect_idle := 0.0
var _title_motion: Tween
var _inventory_rows: Dictionary = {}
var _inventory_counts: Dictionary = {}
var _inventory_queued := false
var _last_clock_second := -1
var _pantry_scroll: ScrollContainer
var _detail_motion: Tween
var _inspect_slide: Tween
var _detail_height := -1.0

func _zh() -> bool:
	return Settings.language == "zh_CN"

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

func _glyph(id: String, tint: Color) -> TextureRect:
	var t := TextureRect.new()
	t.texture = UITheme.icon(id, tint)
	t.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t

func _build_top_bar() -> void:
	# Ledger: insignia, day and orrery, tide tube and the clockwork speeds.
	var p := _panel(_root)
	_stats_panel = p
	p.set_anchors_preset(Control.PRESET_TOP_LEFT)
	p.offset_left = 16; p.offset_right = 16; p.offset_top = 12; p.offset_bottom = 84
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	p.add_child(h)
	var mark := ArchiveMark.new()
	mark.custom_minimum_size = Vector2(38, 40)
	h.add_child(mark)
	var logo := VBoxContainer.new()
	logo.add_theme_constant_override("separation", 0)
	logo.alignment = BoxContainer.ALIGNMENT_CENTER
	logo.add_child(UITheme.label(tr("Project Archive"), 21, Color("ffe9bf"), true))
	var day := HBoxContainer.new()
	day.add_theme_constant_override("separation", 6)
	_day_dial = DayDial.new()
	_day_dial.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	day.add_child(_day_dial)
	_clock = UITheme.label(tr("Day %d · %02d:%02d") % [1, 6, 0], 12, UITheme.MUTED)
	day.add_child(_clock)
	logo.add_child(day)
	h.add_child(logo)
	h.add_child(VSeparator.new())
	var ev := VBoxContainer.new()
	ev.add_theme_constant_override("separation", 3)
	ev.alignment = BoxContainer.ALIGNMENT_CENTER
	var tide_row := HBoxContainer.new()
	tide_row.add_theme_constant_override("separation", 4)
	tide_row.add_child(_glyph("tide", Color("7fd8ec")))
	tide_row.add_child(UITheme.label(tr("Tide"), 13, Color("9fdcec"), true))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tide_row.add_child(gap)
	_tide_text = UITheme.label("", 12, Color("8ad0f0"))
	tide_row.add_child(_tide_text)
	ev.add_child(tide_row)
	_tide_gauge = TideGauge.new()
	_tide_gauge.custom_minimum_size = Vector2(196, 22)
	ev.add_child(_tide_gauge)
	h.add_child(ev)
	h.add_child(VSeparator.new())
	var speeds := HBoxContainer.new()
	speeds.add_theme_constant_override("separation", 3)
	speeds.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_child(speeds)
	var zh := _zh()
	for s: Array in [["", 0.0, "pause", "暂停（空格）" if zh else "Pause (Space)"],
			["1×", 1.0, "continue", "正常速度" if zh else "Normal speed"],
			["3×", 3.0, "fast", "三倍速度" if zh else "Triple speed"]]:
		var b := Button.new()
		b.text = s[0]
		b.icon = UITheme.icon(s[2], UITheme.CREAM)
		b.tooltip_text = s[3]
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(44 if s[0] == "" else 58, 38)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_constant_override("h_separation", 2)
		UITheme.style_button(b, "normal", 7, 4)
		var sp: float = s[1]
		UITheme.button_motion(b)
		b.pressed.connect(func() -> void: _set_speed(sp))
		speeds.add_child(b)
		_speed_buttons[sp] = b
	# District seals along the bottom edge.
	var dock := _panel(_root)
	dock.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	dock.offset_left = -268
	dock.offset_right = 268
	dock.offset_top = -100
	dock.offset_bottom = -38
	dock.add_theme_stylebox_override("panel", UITheme.frame(UITheme.BG, 6))
	var bh := HBoxContainer.new()
	bh.add_theme_constant_override("separation", 6)
	dock.add_child(bh)
	for i in range(Data.biome_order.size()):
		var id: String = Data.biome_order[i]
		var b := BiomeSeal.new()
		b.setup(id, i)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITheme.button_motion(b)
		b.pressed.connect(func() -> void: travel_requested.emit(id))
		bh.add_child(b)
		_biome_buttons[id] = b
	# Instruments in the top right corner.
	var tools_panel := _panel(_root)
	_tools_panel = tools_panel
	tools_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	tools_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tools_panel.offset_left = -16
	tools_panel.offset_right = -16
	tools_panel.offset_top = 12
	tools_panel.offset_bottom = 84
	tools_panel.add_theme_stylebox_override("panel", UITheme.frame(UITheme.BG, 12))
	var tools_row := HBoxContainer.new()
	tools_row.add_theme_constant_override("separation", 4)
	tools_row.alignment = BoxContainer.ALIGNMENT_CENTER
	tools_panel.add_child(tools_row)
	for s2: Array in [[tr("Tide"), "tide", Color("7fd8ec")], [tr("Glossary"), "glossary", UITheme.BRASS],
			[tr("Settings"), "settings", UITheme.MUTED], [tr("Save"), "save", UITheme.JADE],
			[tr("Load"), "load", UITheme.JADE], [tr("Menu"), "menu", UITheme.CREAM]]:
		var b := Button.new()
		b.text = s2[0]
		b.focus_mode = Control.FOCUS_NONE
		var action: String = s2[1]
		b.icon = UITheme.icon(action, s2[2])
		b.custom_minimum_size = Vector2(64, 40)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		UITheme.style_button(b, "normal", 8, 5)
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
	var zh := _zh()
	var p := _panel(_root)
	p.set_anchors_preset(Control.PRESET_TOP_LEFT)
	p.offset_left = 16; p.offset_right = 276; p.offset_top = 104; p.offset_bottom = 104
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	v.add_child(UITheme.header(tr("Shared Larder"), 19, UITheme.BRASS))
	v.tooltip_text = tr("All four scenes share these goods.")
	var sc := ScrollContainer.new()
	_pantry_scroll = sc
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	_inv_box = VBoxContainer.new()
	_inv_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inv_box.add_theme_constant_override("separation", 2)
	sc.add_child(_inv_box)
	var latest := HBoxContainer.new()
	latest.add_theme_constant_override("separation", 6)
	latest.add_child(_glyph("canister", Color("c7b68a")))
	latest.add_child(UITheme.label("最近产出" if zh else "Latest canister", 13, UITheme.BRASS, true))
	v.add_child(latest)
	_canister_preview = UITheme.label("", 12, UITheme.JADE)
	_canister_preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_canister_preview.custom_minimum_size = Vector2(220, 0)
	v.add_child(_canister_preview)
	_canister_bar = Control.new()
	_canister_bar.custom_minimum_size = Vector2(226, 10)
	_canister_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(_canister_bar)

	var overlay_panel := _panel(_root)
	overlay_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	overlay_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	overlay_panel.offset_left = 16
	overlay_panel.offset_right = 276
	overlay_panel.offset_top = -184
	overlay_panel.offset_bottom = -38
	var overlay := VBoxContainer.new()
	overlay.add_theme_constant_override("separation", 7)
	overlay_panel.add_child(overlay)
	var lens := HBoxContainer.new()
	lens.add_theme_constant_override("separation", 6)
	lens.add_child(_glyph("lens", UITheme.JADE))
	lens.add_child(UITheme.label(tr("Land view  (V)"), 16, UITheme.JADE, true))
	overlay.add_child(lens)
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
		b.custom_minimum_size.y = 34
		b.add_theme_font_size_override("font_size", 14)
		var id: String = mode[0]
		b.icon = UITheme.swatch(Color(VIEW_SWATCH[id]))
		UITheme.button_motion(b)
		b.pressed.connect(func() -> void: set_view_mode(id))
		g.add_child(b)
		_view_buttons[id] = b
	overlay.add_child(g)
	_legend = VBoxContainer.new()
	_legend.add_theme_constant_override("separation", 3)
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
	_tabs.set_tab_icon(0, UITheme.icon("lens", UITheme.BRASS))
	_inspect_toggle = Button.new()
	_inspect_toggle.text = tr("Plot")
	_inspect_toggle.icon = UITheme.icon("lens", UITheme.BRASS)
	_inspect_toggle.focus_mode = Control.FOCUS_NONE
	_inspect_toggle.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_inspect_toggle.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_inspect_toggle.offset_left = INSPECT_RIGHT
	_inspect_toggle.offset_right = INSPECT_RIGHT
	_inspect_toggle.offset_top = 104
	_inspect_toggle.offset_bottom = 142
	_inspect_toggle.custom_minimum_size = Vector2(96, 38)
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
	var target := _inspect_box.get_combined_minimum_size().y + 76.0
	var height := clampf(target, 160.0, _root.size.y - 150.0)
	if is_equal_approx(height, _detail_height): return
	_detail_height = height
	if _detail_motion: _detail_motion.kill()
	_detail_motion = _tabs.create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	_detail_motion.tween_property(_tabs, "size:y", height, 0.25)

func _build_bottom() -> void:
	_hint_panel = PanelContainer.new()
	var strip := StyleBoxFlat.new()
	strip.bg_color = Color("0a0e14d8")
	strip.border_color = Color("3b2f22")
	strip.border_width_top = 2
	strip.set_content_margin_all(3)
	strip.content_margin_left = 12
	strip.content_margin_right = 12
	_hint_panel.add_theme_stylebox_override("panel", strip)
	_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint_panel.offset_bottom = -3
	_root.add_child(_hint_panel)
	var stack := HBoxContainer.new()
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_panel.add_child(stack)
	_hint_keys = HBoxContainer.new()
	_hint_keys.add_theme_constant_override("separation", 6)
	_hint_keys.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(_hint_keys)
	var zh := _zh()
	var keys := [["右键", "轮盘"], ["左键", "选择"], ["WASD", "平移"], ["Q E", "旋转"], ["滚轮", "缩放"], ["V", "视图"], ["空格", "暂停"]] if zh \
		else [["RMB", "Wheel"], ["LMB", "Select"], ["WASD", "Pan"], ["Q E", "Turn"], ["Wheel", "Zoom"], ["V", "View"], ["Space", "Pause"]]
	for pair: Array in keys:
		_hint_keys.add_child(UITheme.keycap(pair[0]))
		var caption := UITheme.label(pair[1], 13, UITheme.MUTED)
		_hint_keys.add_child(caption)
		var space := Control.new()
		space.custom_minimum_size.x = 6
		_hint_keys.add_child(space)
	_hint = UITheme.label("", 14, UITheme.MUTED)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(_hint)
	set_hint_text()

func set_hint_text(custom: String = "") -> void:
	if custom != "":
		_hint.text = custom
		_hint.show()
		_hint_keys.hide()
		return
	var zh := _zh()
	# Kept for assistive text and tooltips; the key caps carry the same advice.
	_hint.text = "按住右键打开轮盘：清理附着物 · 播撒生灵/余烬 · 放置机架 · 注入永恒/静默 · 铲除/拆除" if zh else "Hold right-click for wheel: Clear · Plant Life/Ember · Place Frame · Inject Eternity/Silence · Dismantle"
	_hint_panel.tooltip_text = _hint.text
	_hint.hide()
	_hint_keys.show()

func _build_toasts() -> void:
	_toast_box = VBoxContainer.new()
	_toast_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast_box.offset_top = 100
	_toast_box.offset_left = -240
	_toast_box.offset_right = 240
	_toast_box.add_theme_constant_override("separation", 6)
	_toast_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_toast_box)
	_title_card = VBoxContainer.new()
	_title_card.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_title_card.offset_left = -300
	_title_card.offset_right = 300
	_title_card.offset_top = 140
	_title_card.offset_bottom = 236
	_title_card.add_theme_constant_override("separation", 2)
	_title_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_biome_name = UITheme.label("", 40, Color("ffe9bf"), true)
	_biome_subtitle = UITheme.label("", 18, UITheme.JADE)
	_title_flourish = HBoxContainer.new()
	_title_flourish.alignment = BoxContainer.ALIGNMENT_CENTER
	_title_flourish.add_theme_constant_override("separation", 8)
	_title_flourish.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for part: Label in [_biome_name, _biome_subtitle]:
		part.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		part.mouse_filter = Control.MOUSE_FILTER_IGNORE
		part.add_theme_color_override("font_outline_color", Color("0a0f16"))
		part.add_theme_constant_override("outline_size", 6)
	_title_card.add_child(_biome_name)
	_title_card.add_child(_title_flourish)
	_title_card.add_child(_biome_subtitle)
	_title_card.modulate.a = 0.0
	_root.add_child(_title_card)

func _rebuild_flourish(tint: Color) -> void:
	for child in _title_flourish.get_children(): child.queue_free()
	_title_flourish.add_child(UITheme.rule(UITheme.BRASS_LIGHT, 150.0, true))
	_title_flourish.add_child(UITheme.jewel(tint))
	_title_flourish.add_child(UITheme.rule(UITheme.BRASS_LIGHT, 150.0))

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
	var glass := Data.palette(id, "accent")
	UITheme.set_accent(glass)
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
	_biome_subtitle.add_theme_color_override("font_color", glass.lightened(0.15))
	_rebuild_flourish(glass)
	if _title_motion: _title_motion.kill()
	_title_motion = _title_card.create_tween().set_trans(Tween.TRANS_SINE)
	var tw := _title_motion
	_title_card.modulate.a = 0.0
	_title_flourish.scale = Vector2(0.4, 1.0)
	_title_flourish.pivot_offset = Vector2(300, 3)
	tw.tween_property(_title_card, "modulate:a", 1.0, 0.35)
	tw.parallel().tween_property(_title_flourish, "scale:x", 1.0, 0.6).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_interval(1.2)
	tw.tween_property(_title_card, "modulate:a", 0.0, 0.8)

func _refresh_biome_tabs() -> void:
	for id: String in _biome_buttons:
		var b = _biome_buttons[id]
		b.set_pressed_no_signal(id == biome)
		b.count = Sim.machines_in(id).size()

func _refresh_top() -> void:
	var zh := _zh()
	var ratio := 0.0
	var surging := not Land.tide_state.is_empty()
	if surging:
		var row := int(Land.tide_state.row)
		ratio = float(row) / Land.GRID
		_tide_gauge.rows_done = row
		_tide_text.text = ("潮汐推进  %d / %d" if zh else "Wave  %d / %d") % [row, Land.GRID]
	elif Settings.tide_seconds > 0.0:
		ratio = clampf(Land.tide_elapsed / Settings.tide_seconds, 0.0, 1.0)
		_tide_text.text = ("距下次潮汐  %d 秒" if zh else "Next tide in %ds") % ceili(maxf(0.0, Settings.tide_seconds - Land.tide_elapsed))
	else:
		_tide_text.text = "手动触发" if zh else "Manual tide"
	_tide_gauge.ratio = ratio
	_tide_gauge.surge = surging
	_tide_text.add_theme_color_override("font_color", Color("d9f6ff") if surging else Color("8ad0f0"))
	for sp: float in _speed_buttons:
		var active: bool = (Sim.paused and sp == 0.0) or (not Sim.paused and is_equal_approx(Sim.time_scale, sp))
		_speed_buttons[sp].set_pressed_no_signal(active)
	_refresh_biome_tabs()

static func _fmt_pct(value: float) -> String:
	var rounded := snappedf(value, 0.1)
	if is_equal_approx(rounded, roundf(rounded)):
		return "%d%%" % int(roundf(rounded))
	return "%.1f%%" % rounded

func _item_well(id: String) -> Control:
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(26, 26)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var base := TextureRect.new()
	base.texture = UITheme.well(Data.item_color(id))
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(base)
	var glyph := TextureRect.new()
	glyph.texture = Art.item(id)
	glyph.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glyph.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	glyph.position = Vector2(4, 4)
	glyph.size = Vector2(18, 18)
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(glyph)
	return holder

func _refresh_inventory() -> void:
	var zh := _zh()
	var last_category := ""
	for id: String in Data.item_order:
		var count: int = Sim.count(id)
		var row: HBoxContainer = _inventory_rows.get(id)
		if not row:
			var category := str(Data.items[id].get("category", ""))
			if category != last_category and CATEGORY_NAMES.has(category):
				var group := UITheme.label(CATEGORY_NAMES[category][0 if zh else 1], 12, Color("8a7a62"))
				group.add_theme_constant_override("line_spacing", 0)
				_inv_box.add_child(group)
			last_category = category
			row = HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			row.tooltip_text = str(Data.items[id].get("description", ""))
			row.add_child(_item_well(id))
			var name_l := UITheme.label(Data.item_name(id), 15 if zh else 13)
			name_l.name = "ItemName"
			name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			name_l.clip_text = true
			row.add_child(name_l)
			var quantity := UITheme.label("", 17, UITheme.BRASS, true)
			quantity.name = "Quantity"
			quantity.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			quantity.custom_minimum_size.x = 34
			row.add_child(quantity)
			_inv_box.add_child(row)
			_inventory_rows[id] = row
		else:
			last_category = str(Data.items[id].get("category", ""))
		var quantity: Label = row.get_node("Quantity")
		var name_l: Label = row.get_node("ItemName")
		var next_text := str(count)
		name_l.add_theme_color_override("font_color", UITheme.CREAM if count > 0 else UITheme.MUTED)
		quantity.add_theme_color_override("font_color", Data.item_color(id).lightened(0.2) if count > 0 else Color("5f6873"))
		row.modulate.a = 1.0 if count > 0 else 0.72
		if quantity.text != next_text:
			var before: int = int(_inventory_counts.get(id, count))
			quantity.text = next_text
			if count != before and quantity.is_inside_tree(): _pop_count(quantity, count - before, Data.item_color(id))
		_inventory_counts[id] = count
	_pantry_scroll.custom_minimum_size.y = minf(380.0, _inv_box.get_combined_minimum_size().y)
	var latest := Sim.latest_canister()
	for child in _canister_bar.get_children(): child.queue_free()
	if latest.is_empty():
		_canister_preview.text = "尚无能量罐，提取器将在潮汐后装罐" if zh else "None yet: extractors fill canisters after a tide"
		_canister_preview.add_theme_color_override("font_color", UITheme.MUTED)
		_canister_bar.hide()
	else:
		var cname := Data.item_name(str(latest.get("item", "mixed_canister")))
		var lp := _fmt_pct(float(latest.get("life_pct", 0.0)))
		var ep := _fmt_pct(float(latest.get("ember_pct", 0.0)))
		var ip := _fmt_pct(float(latest.get("impurity_pct", 0.0)))
		_canister_preview.text = ("最近：%s\n生灵 %s · 余烬 %s · 杂质 %s" if zh else "Latest: %s\nLife %s · Ember %s · Impurity %s") % [cname, lp, ep, ip]
		_canister_preview.add_theme_color_override("font_color", Data.item_color(str(latest.get("item", "mixed_canister"))).lightened(0.1))
		_canister_bar.add_child(_purity_bar(float(latest.get("life_pct", 0.0)), float(latest.get("ember_pct", 0.0)), float(latest.get("impurity_pct", 0.0)), 226.0))
		_canister_bar.show()

## The number jumps and a small +N / -N drifts up from it.
func _pop_count(quantity: Label, delta_count: int, tint: Color) -> void:
	quantity.pivot_offset = quantity.size * Vector2(1.0, 0.5)
	var bump := quantity.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	quantity.scale = Vector2(1.35, 1.35)
	bump.tween_property(quantity, "scale", Vector2.ONE, 0.32)
	var float_label := UITheme.label(("+%d" if delta_count > 0 else "%d") % delta_count, 14, tint.lightened(0.3) if delta_count > 0 else UITheme.BAD, true)
	float_label.add_theme_color_override("font_outline_color", UITheme.INK)
	float_label.add_theme_constant_override("outline_size", 4)
	float_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(float_label)
	float_label.position = quantity.global_position + Vector2(quantity.size.x + 6.0, -2.0)
	var drift := float_label.create_tween().set_parallel(true).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	drift.tween_property(float_label, "position:y", float_label.position.y - 18.0, 0.9)
	drift.tween_property(float_label, "modulate:a", 0.0, 0.9).set_delay(0.3)
	drift.chain().tween_callback(float_label.queue_free)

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
		_day_dial.day_fraction = float(t % 600) / 600.0
		if Land.tide_state.is_empty() and Settings.tide_seconds > 0.0:
			_tide_gauge.ratio = clampf(Land.tide_elapsed / Settings.tide_seconds, 0.0, 1.0)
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
func _add(control: Control) -> Control:
	_inspect_box.add_child(control)
	return control

func _text(text: String, size: int, color: Color) -> Label:
	var l := UITheme.label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspect_box.add_child(l)
	return l

func _chips(entries: Array) -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 5)
	flow.add_theme_constant_override("v_separation", 4)
	flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for entry: Array in entries:
		flow.add_child(UITheme.chip(entry[0], entry[1]))
	_inspect_box.add_child(flow)
	return flow

func _refresh_inspector() -> void:
	var c: Vector2i = _inspect_cell()
	_last_inspect_cell = c
	_fit_details()
	for ch in _inspect_box.get_children():
		_inspect_box.remove_child(ch)
		ch.queue_free()
	var zh := _zh()
	if not Land.in_grid(c):
		_add(UITheme.header(tr("Hover or click a plot"), 18, UITheme.BRASS))
		var help := _text(tr("Plots hold terrain, support, wild attachments, and stability. Clear wild attachments to sow Life/Ember cultivations or place Machine Frames, and use neighboring terrain and wild attachments as catalysts for differentiation."), 13, UITheme.MUTED)
		help.custom_minimum_size = Vector2(320, 0)
		return
	var p: Dictionary = Land.get_parcel(biome, c)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	var swatch := TextureRect.new()
	swatch.texture = UITheme.swatch(Color(str(Data.land_types[p.land].get("color", "#808080"))), 9)
	swatch.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(swatch)
	var title := UITheme.label(str(p.land_name), 21, Color("ffe9bf"), true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var seal := UITheme.chip("%s%d" % [char(65 + c.x), c.y + 1], UITheme.BRASS, 14)
	seal.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(seal)
	_add(head)

	var support := int(p.support)
	var status := HBoxContainer.new()
	status.add_theme_constant_override("separation", 6)
	status.add_child(UITheme.label("支撑" if zh else "Support", 13, UITheme.MUTED))
	status.add_child(UITheme.pips(support, maxi(3, support), UITheme.JADE))
	status.add_child(UITheme.label(str(support), 13, UITheme.JADE))
	_add(status)
	var tags: Array = []
	if bool(p.stabilized):
		tags.append(["稳固" if zh else "Stabilized", Color("cedd61")])
	elif str(p.flip_to) != "" and not (Land.is_river_terrain(str(p.land)) and not Land.ENABLE_RIVER_TIDE_FLOW):
		var target_name := str(Data.land_types.get(str(p.flip_to), {}).get("name", p.flip_to))
		tags.append([("潮汐翻面 → %s" if zh else "Tide flips → %s") % target_name, Color("7fd8ec")])
	elif Land.is_river_terrain(str(p.land)) and not Land.ENABLE_RIVER_TIDE_FLOW:
		tags.append(["静态障碍" if zh else "Static obstacle", UITheme.BAD])
	if not tags.is_empty(): _chips(tags)

	var rule: Dictionary = Data.land_types[p.land].sheet
	if not rule.is_empty():
		_text(tr("Base: %s · Tide: %s") % [rule.base, rule.get("tide_description", rule.tide)], 13, UITheme.MUTED)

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

func _section(text: String, jewel: Color = Color.TRANSPARENT) -> void:
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 2
	_inspect_box.add_child(spacer)
	_inspect_box.add_child(UITheme.header(text, 16, UITheme.BRASS, jewel))

func _action_button(caption: String, action: String, cell: Vector2i, reason: String = "", tint: Color = Color.WHITE, glyph: Texture2D = null) -> Button:
	var b := Button.new()
	b.text = caption
	b.disabled = reason != ""
	b.tooltip_text = reason
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size.y = 36
	if glyph != null:
		b.icon = glyph
		b.expand_icon = false
		b.add_theme_constant_override("icon_max_width", 22)
	if tint != Color.WHITE and not b.disabled:
		b.add_theme_color_override("font_color", tint.lightened(0.15))
	UITheme.button_motion(b)
	b.pressed.connect(func() -> void: plot_action_requested.emit(action, cell))
	_inspect_box.add_child(b)
	return b

func _empty_plot_section(p: Dictionary, c: Vector2i) -> void:
	var zh := _zh()
	var sheet: Dictionary = Data.land_types[p.land].sheet
	if sheet.attachment != "/":
		_section("野生附着物" if zh else "Wild Attachment", Color("95994c"))
		if str(p.attachment) != "":
			_text(("%s会阻挡本格播种和放置机架，可催化邻格生长。" if zh else "%s (blocks same-cell planting/frames; catalyzes neighbors)") % sheet.attachment_name, 14, UITheme.CREAM)
			_action_button(tr("Clear attachment"), "clear", c, "", Color.WHITE, UITheme.icon("forest", Color("b7c47a")))
		else:
			_add(UITheme.chip("已清理（可种植 / 可放置机架）" if zh else "Cleared (open ground)", UITheme.GOOD, 12))
	_section("自然培育与机架" if zh else "Cultivation & Frame")
	_action_button("播撒生灵幼芽（1 生灵点）" if zh else "Plant Life Sprout (1 Life)", "plant_life", c, Sim.can_plant_cultivation("life", biome, c), Data.item_color("life"), Art.item("life"))
	_action_button("播撒余烬晶胚（1 余烬点）" if zh else "Plant Ember Germ (1 Ember)", "plant_ember", c, Sim.can_plant_cultivation("ember", biome, c), Data.item_color("ember"), Art.item("ember"))
	_action_button("放置机器框架（1 机器框架）" if zh else "Place Machine Frame (1 Frame)", "place_frame", c, Sim.can_place_frame(biome, c), Data.item_color("machine_frame"), Art.item("machine_frame"))

func _cultivation_section(cult: Dictionary, c: Vector2i) -> void:
	var zh := _zh()
	var line := str(cult.get("line", "life"))
	var level := int(cult.get("level", 0))
	var species := str(cult.get("species", ""))
	var status := str(cult.get("status", "seedling"))
	var line_color := Data.item_color(line)
	var line_label := ("生灵线 · 植物" if zh else "Life · Plant") if line == "life" else ("余烬线 · 矿石" if zh else "Ember · Ore")
	var display_name := Data.seedling_name(line) if level == 0 or species == "" else Data.cultivation_name(species)
	var max_lv := int(Data.cultivations.get(species, {}).get("max_level", Data.cultivation_max_level))
	_section("%s  Lv.%d/%d" % [display_name, level, max_lv], line_color)
	var growth := HBoxContainer.new()
	growth.add_theme_constant_override("separation", 6)
	growth.add_child(UITheme.pips(level, max_lv, line_color))
	growth.add_child(UITheme.label(line_label, 13, line_color))
	_add(growth)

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
	_text(state_text, 13, state_color)

	if level == 0 or species == "":
		var predicted := Sim.predict_differentiation(line, biome, c)
		var pred_name := Data.cultivation_name(predicted)
		_add(UITheme.chip(("预计分化：%s (Lv.1)" if zh else "Predicted: %s (Lv.1)") % pred_name, UITheme.GOOD))
		_text(tr("Points %d · Power %d%%") % [0, 0], 13, UITheme.MUTED)
		for id: String in Data.cultivations_for_line(line):
			var rule: Dictionary = Data.cultivations[id]
			_text("◇ %s · %s" % [rule.name, rule.condition_text["1"]], 13, UITheme.MUTED)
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
		_chips([[str(role_map.get(str(def.role), def.role)), line_color], [str(area_map.get(str(def.area), def.area)), UITheme.MUTED]])
		var yield_val := Sim.cultivation_point_yield(cult)
		var power_val := Sim.cultivation_power_pct(cult)
		if yield_val > 0:
			var pt_name := Data.item_name(line)
			_text(("潮汐点数产出：+%d %s" if zh else "Tidal point yield: +%d %s") % [yield_val, pt_name], 14, UITheme.GOOD)
		if power_val > 0.0:
			_text(("供能原材浓度贡献：%s" if zh else "Power source contribution: %s") % _fmt_pct(power_val), 14, UITheme.JADE)
		if level < max_lv:
			var next_lv := level + 1
			var cond_text := str(def.get("condition_text", {}).get(str(next_lv), ""))
			var met := Sim.cultivation_next_condition_met(cult)
			var mark := "✓ " if met else "✗ "
			_text(((("Lv.%d 升阶条件：%s%s" if zh else "Lv.%d condition: %s%s") % [next_lv, mark, cond_text])), 13, UITheme.GOOD if met else UITheme.BRASS)
		else:
			_text("已达最高等级（Lv.3）" if zh else "Maximum level reached (Lv.3)", 12, UITheme.MUTED)
	_action_button(tr("Uproot"), "uproot", c, "", UITheme.BAD, UITheme.icon("dismantle", UITheme.BAD))

func _frame_section(f: Dictionary, c: Vector2i) -> void:
	var zh := _zh()
	_section("机器框架（未分化）" if zh else "Machine Frame (Unformed)", Data.item_color("machine_frame"))
	var et := int(f.get("eternity", 0))
	var si := int(f.get("silence", 0))
	var sockets := HBoxContainer.new()
	sockets.add_theme_constant_override("separation", 6)
	sockets.add_child(_glyph("eternity", Data.item_color("eternity")))
	sockets.add_child(UITheme.pips(et, 1, Data.item_color("eternity")))
	sockets.add_child(_glyph("silence", Data.item_color("silence")))
	sockets.add_child(UITheme.pips(si, 1, Data.item_color("silence")))
	_add(sockets)
	_text(("已注入配比：永恒 %d/1 · 静默 %d/1" if zh else "Injected: Eternity %d/1 · Silence %d/1") % [et, si], 14, UITheme.CREAM)
	var stage := str(f.get("stage", "empty"))
	var rem := float(f.get("remaining", 0.0))
	_text(Sim.frame_text(f), 14, UITheme.GOOD if stage == "forming" else UITheme.JADE)
	if stage == "window":
		_add(UITheme.bar(1.0 - rem / Sim.FRAME_WINDOW_SECONDS, UITheme.BRASS, 300, 12))
	elif stage == "forming":
		_add(UITheme.bar(1.0 - rem / Sim.FRAME_FORM_SECONDS, UITheme.JADE, 300, 12))
	_text("配比：1恒→播种器 · 1静→收集器 · 1恒+1静→提取器" if zh else "1 Eternity->Propagator · 1 Silence->Collector · 1+1->Extractor", 12, UITheme.MUTED)
	_action_button("注入 1 永恒点" if zh else "Inject 1 Eternity", "inject_eternity", c, Sim.can_inject_frame(biome, c, "eternity"), Data.item_color("eternity"), Art.item("eternity"))
	_action_button("注入 1 静默点" if zh else "Inject 1 Silence", "inject_silence", c, Sim.can_inject_frame(biome, c, "silence"), Data.item_color("silence"), Art.item("silence"))
	_action_button("拆除机架（全额返还）" if zh else "Dismantle Frame (Full Refund)", "dismantle_frame", c, "", UITheme.BAD, UITheme.icon("dismantle", UITheme.BAD))

func _machine_section(m: Dictionary) -> void:
	var def: Dictionary = Data.machines[m.type]
	var zh := _zh()
	_section(str(def.name), UITheme.accent)
	var status_col := UITheme.GOOD if m.enabled else UITheme.MUTED
	if m.enabled and str(m.type) == "extractor" and not bool(Sim.preview_extractor(str(m.biome), m.cell).active):
		status_col = UITheme.BAD
	# A specimen card: the machine's portrait in a well beside its status.
	var card := HBoxContainer.new()
	card.add_theme_constant_override("separation", 10)
	var portrait_frame := PanelContainer.new()
	portrait_frame.add_theme_stylebox_override("panel", UITheme.plate("normal", "normal", 4, 4))
	var portrait := TextureRect.new()
	portrait.texture = Art.machine(str(m.type))
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.custom_minimum_size = Vector2(60, 60)
	portrait_frame.add_child(portrait)
	card.add_child(portrait_frame)
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 4)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var status_label := UITheme.label(str(m.status), 14, status_col)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(status_label)
	var description := UITheme.label(str(def.description), 12, UITheme.CREAM)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(description)
	card.add_child(info)
	_add(card)
	match str(m.type):
		"propagator":
			var pprev := Sim.preview_propagator(str(m.biome), m.cell)
			_text(("四邻可改造土地：%d / %d 格" if zh else "Modifiable neighbors: %d / %d") % [int(pprev.modifiable), int(pprev.total_neighbors)], 13, UITheme.JADE)
			_text(("累计改造：%d 格次" if zh else "Plots transformed: %d") % int(m.cycles), 13, UITheme.MUTED)
		"collector":
			var cprev := Sim.preview_collector(str(m.biome), m.cell)
			_text(("下次潮汐预计收集：+%d 生灵 · +%d 余烬" if zh else "Next tide yield: +%d Life · +%d Ember") % [int(cprev.life), int(cprev.ember)], 14, UITheme.GOOD if (int(cprev.life) + int(cprev.ember)) > 0 else UITheme.MUTED)
			_text(("累计收集点数：%d" if zh else "Total points collected: %d") % int(m.cycles), 13, UITheme.JADE)
		"extractor":
			var eprev := Sim.preview_extractor(str(m.biome), m.cell)
			var active: bool = bool(eprev.active) and m.enabled
			var src_text := ("四邻供能来源：%d 个（%s）" if zh else "Adjacent power sources: %d (%s)") % [int(eprev.source_count), tr("Paused") if not m.enabled else (("已启动" if active else "待机，需 ≥2") if zh else ("Active" if active else "Standby, need ≥2"))]
			_text(src_text, 14, UITheme.GOOD if active else UITheme.BAD)
			var cname := str(eprev.canister_name)
			var lp := _fmt_pct(float(eprev.life_pct))
			var ep := _fmt_pct(float(eprev.ember_pct))
			var ip := _fmt_pct(float(eprev.impurity_pct))
			_text(("预计罐型：%s" if zh else "Predicted canister: %s") % (cname if active else ("—" if zh else "None")), 14, Data.item_color(str(eprev.canister_id)) if active else UITheme.MUTED)
			_text(("预计成分：生灵 %s / 余烬 %s / 杂质 %s" if zh else "Purity: Life %s / Ember %s / Impurity %s") % [lp, ep, ip], 13, UITheme.CREAM)
			_add(_purity_bar(float(eprev.life_pct), float(eprev.ember_pct), float(eprev.impurity_pct)))
			_text(("累计产出：%d 罐" if zh else "Total canisters: %d") % int(m.cycles), 13, UITheme.JADE)
	var toggle := Button.new()
	toggle.text = tr("Pause") if m.enabled else tr("Resume")
	toggle.icon = UITheme.icon("pause" if m.enabled else "continue", UITheme.CREAM)
	toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	toggle.custom_minimum_size.y = 36
	UITheme.button_motion(toggle)
	toggle.pressed.connect(func() -> void: Sim.toggle_enabled(int(m.uid)); _inspect_dirty = true)
	_inspect_box.add_child(toggle)
	_action_button("拆除（返还 1 机器框架）" if zh else "Dismantle (+1 Frame)", "dismantle", m.cell, "", UITheme.BAD, UITheme.icon("dismantle", UITheme.BAD))

func _purity_bar(life_pct: float, ember_pct: float, impurity_pct: float, width: float = 300.0) -> Control:
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(width, 12)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := ColorRect.new()
	bg.color = UITheme.INK
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.add_child(bg)
	var inner_w := width - 2.0
	var x := 1.0
	for seg: Array in [[life_pct, Color("6be3a8")], [ember_pct, Color("f08a54")], [impurity_pct, Color("667282")]]:
		var w := roundf(inner_w * clampf(float(seg[0]) / 100.0, 0.0, 1.0))
		if w <= 0.5: continue
		var rect := ColorRect.new()
		rect.color = seg[1]
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.position = Vector2(x, 1)
		rect.size = Vector2(minf(w, inner_w + 1.0 - x), 10)
		holder.add_child(rect)
		var shine := ColorRect.new()
		shine.color = Color((seg[1] as Color).lightened(0.45), 0.8)
		shine.mouse_filter = Control.MOUSE_FILTER_IGNORE
		shine.position = Vector2(x, 1)
		shine.size = Vector2(rect.size.x, 2)
		holder.add_child(shine)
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
	var zh := _zh()
	var entries: Array = []
	match mode:
		"cultivation":
			entries = [["翠绿：生灵植物" if zh else "Green: Life plant", Data.item_color("life")],
				["暖橙：余烬矿石" if zh else "Orange: Ember ore", Data.item_color("ember")],
				["青灰：空地" if zh else "Teal: Open", Color("53828a")],
				["橄榄：野生催化附着物" if zh else "Olive: Wild catalyst", Color("95994c")]]
		"power":
			entries = [["亮绿：生灵供能原材" if zh else "Green: Life power", Data.item_color("life")],
				["亮橙：余烬供能原材" if zh else "Orange: Ember power", Data.item_color("ember")],
				["冰蓝：提取器" if zh else "Cyan: Extractor", Color("8feeff")]]
		"support":
			entries = [["金绿：稳固土地" if zh else "Gold-green: Stabilized", Color("cedd61")],
				["青蓝：可建土地" if zh else "Teal: Playable", Color("68caca")],
				["暗红：水域/静态障碍" if zh else "Red: Water/Obstacle", Color("983f49")]]
	if entries.is_empty():
		var lbl := UITheme.label(tr("Plot colour = land type."), 12, UITheme.MUTED)
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.custom_minimum_size.x = 230
		_legend.add_child(lbl)
		return
	for entry: Array in entries:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var chip := TextureRect.new()
		chip.texture = UITheme.swatch(entry[1])
		chip.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(chip)
		row.add_child(UITheme.label(entry[0], 12, UITheme.CREAM.darkened(0.1)))
		_legend.add_child(row)
		UITheme.reveal(row, 0.18, 0.04 * _legend.get_child_count())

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

## A brass-pinned ribbon: a jewel in the toast's colour, then the message.
func show_toast(text: String, color: Color) -> void:
	var p := PanelContainer.new()
	var ribbon := StyleBoxFlat.new()
	ribbon.bg_color = Color("0c1117f2")
	ribbon.border_color = color.darkened(0.25)
	ribbon.set_border_width_all(2)
	ribbon.border_width_left = 6
	ribbon.anti_aliasing = false
	ribbon.content_margin_left = 12
	ribbon.content_margin_right = 14
	ribbon.content_margin_top = 6
	ribbon.content_margin_bottom = 7
	p.add_theme_stylebox_override("panel", ribbon)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(UITheme.jewel(color))
	var l := UITheme.label(text, 14, color.lightened(0.15))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(l)
	p.add_child(row)
	_toast_box.add_child(p)
	while _toast_box.get_child_count() > 4: _toast_box.get_child(0).free()
	var tw := p.create_tween()
	p.modulate = Color(1.6, 1.6, 1.6, 0.0)
	tw.tween_property(p, "modulate", Color.WHITE, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_interval(3.0)
	tw.tween_property(p, "modulate:a", 0.0, 0.6)
	tw.tween_callback(p.queue_free)
