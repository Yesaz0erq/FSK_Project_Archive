extends CanvasLayer
## In-game interface. Built in code so every number comes straight from Sim / Land / Data.

signal travel_requested(biome: String)
signal save_requested
signal load_requested
signal menu_requested
signal guidance_skipped
signal plot_action_requested(action: String, cell: Vector2i)

var view: Node3D                       # current BiomeView (set by game.gd)
var biome: String = "desert"
var _root: Control
var _tide_text: Button
var _cycle_bar: Control
var _skip_button: Button
var _camera_button: Button
var _canister_bar: HBoxContainer
var _hint_toggle: Button
var _frame_timer: Label
var _frame_progress: Control
var _clock: Label
var _speed_buttons: Dictionary = {}
var _tutorial_time_locked := false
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
var _inventory_rows: Dictionary = {}
var _inventory_queued := false
var _last_tick := -1
var _pantry_scroll: ScrollContainer
var _detail_motion: Tween
var _inspect_slide: Tween
var _detail_height := -1.0

const VIEW_MODES := [
	["none", "标准", "Standard", "WASD 平移 · Q/E 旋转 · 中键拖动", "WASD pan · Q/E turn · MMB drag"],
	["terrain", "地块", "Terrain", "金锁 锁定 · 青盾 稳固 · 红叉 占据 · 绿芽 可播种", "Lock · Shield = stable · X = occupied · Sprout = sow"],
	["power", "浓度", "Energy", "绿 生灵 · 橙 余烬 · 灰 杂质\n青框 有效源 · 金框 预测罐", "Life · Ember · Impurity\nCyan = source · Gold = canister"],
	["attachments", "附着物", "Sites", "金边 脉簇 · 橙 沙棘 · 紫 荚果\n→ 射线 · ✓ 站位 · ♥ 驯化", "Gold = veins · Orange = thorn · Violet = pod\n→ shot · ✓ crew · ♥ tame"],
	["tide", "预警", "Tide", "金色 演替 · 青盾 免疫\n沙 → 土 → 草 → 沙", "Gold = change · Shield = safe\nSand → Dirt → Grass → Sand"],
	["grid", "建造", "Build", "沿十字连线布置机器", "Build along the cardinal links"],
]

func _say(chinese: String, english: String) -> String:
	return chinese if Settings.language == "zh_CN" else english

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
	Land.cells_changed.connect(_on_cells_changed)
	Sim.cycle_finished.connect(_on_cycle)
	_refresh_inventory()
	_refresh_top()

func _on_machines_changed(b: String) -> void:
	_on_board_changed(b)
	_refresh_biome_tabs()

func _on_board_changed(b: String) -> void:
	if b == biome: _inspect_dirty = true

func _on_cycle(_number: int) -> void:
	_inspect_dirty = true

func _on_tide_started(edge: int) -> void:
	show_toast(tr("Tide arriving: %s") % [tr(["West", "East", "North", "South"][edge])], UITheme.BRASS)

func _on_cells_changed(b: String, _cells: Array) -> void:
	_on_board_changed(b)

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
	_clock = UITheme.label("", 20, UITheme.CREAM, true)
	logo.add_child(_clock)
	_cycle_bar = UITheme.bar(0, UITheme.JADE, 155, 9)
	logo.add_child(_cycle_bar)
	logo.add_theme_constant_override("separation", 5)
	h.add_child(logo)
	h.add_child(VSeparator.new())
	_tide_text = Button.new()
	_tide_text.flat = true
	_tide_text.icon = UITheme.icon("tide", Color("8ad0f0"))
	_tide_text.focus_mode = Control.FOCUS_NONE
	_tide_text.pressed.connect(set_view_mode.bind("tide"))
	_tide_text.tooltip_text = _say("每 6 星刻来潮 · 提前 3 星刻预警   [5]", "Tide every 6 cycles · Forecast 3 cycles ahead   [5]")
	_tide_text.custom_minimum_size.x = 120
	h.add_child(_tide_text)
	h.add_child(VSeparator.new())
	for sp: float in [0.0, 1.0, 2.0]:
		var b := Button.new()
		b.text = "%d×" % int(sp)
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(40, 0)
		b.focus_mode = Control.FOCUS_NONE
		UITheme.button_motion(b)
		b.pressed.connect(_set_speed.bind(sp))
		h.add_child(b)
		_speed_buttons[sp] = b
	_skip_button = Button.new()
	_skip_button.text = _say("下一星刻", "Next cycle")
	_skip_button.tooltip_text = _say("立即结算本星刻，暂停时也可使用", "Resolve this cycle now, even when paused")
	_skip_button.icon = UITheme.icon("skip", UITheme.BRASS)
	_skip_button.focus_mode = Control.FOCUS_NONE
	_skip_button.pressed.connect(Sim.skip_cycle)
	UITheme.button_motion(_skip_button)
	h.add_child(_skip_button)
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
		b.tooltip_text = "F%d" % [i + 1]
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
	for s2: Array in [[_say("俯视", "Top down"), "top_down"], [tr("Glossary"), "glossary"], [tr("Settings"), "settings"], [tr("Save"), "save"], [tr("Load"), "load"], [tr("Menu"), "menu"]]:
		var b := Button.new()
		b.text = s2[0]
		b.focus_mode = Control.FOCUS_NONE
		var action: String = s2[1]
		if action == "top_down":
			_camera_button = b
			b.toggle_mode = true
			b.tooltip_text = "Tab"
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
			panel.visible = not guided or panel in [_stats_panel, _tools_panel, _hint_toggle]
	for action: String in _tool_buttons:
		_tool_buttons[action].visible = action == "menu" or (not guided and action not in ["save", "load"])
	_hint_toggle.text = _say("跳过引导", "Skip guide") if guided else "×"
	_tide_text.disabled = guided
	_skip_button.visible = not guided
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
	v.add_child(UITheme.label(tr("Shared Larder"), 18, UITheme.BRASS, true))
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
	_canister_bar = _pip_bar({})
	v.add_child(_canister_bar)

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
	overlay.add_child(UITheme.label(_say("视图   V", "Views   V"), 16, UITheme.JADE, true))
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 4)
	g.add_theme_constant_override("v_separation", 4)
	for i in VIEW_MODES.size():
		var mode: Array = VIEW_MODES[i]
		var b := Button.new()
		b.text = "%d  %s" % [i + 1, _say(mode[1], mode[2])]
		b.icon = UITheme.icon(mode[0])
		b.tooltip_text = _say(mode[3], mode[4])
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 12)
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
	_hint.add_theme_stylebox_override("normal", UITheme.box(Color("101b2cf2"), UITheme.BORDER, 3, 1, 4))
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.offset_left = -374
	_hint.offset_right = 328
	_hint.offset_top = -34
	_hint.offset_bottom = -4
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_hint)
	_hint_toggle = Button.new()
	_hint_toggle.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint_toggle.offset_left = 336
	_hint_toggle.offset_right = 374
	_hint_toggle.offset_top = -34
	_hint_toggle.offset_bottom = -4
	_hint_toggle.focus_mode = Control.FOCUS_NONE
	_hint_toggle.text = "×"
	_hint_toggle.tooltip_text = _say("开关引导", "Toggle tips")
	_hint_toggle.pressed.connect(_toggle_tips)
	_root.add_child(_hint_toggle)

func _toggle_tips() -> void:
	if _tutorial_guided:
		guidance_skipped.emit()
		return
	_hint.visible = not _hint.visible
	_hint_toggle.text = "×" if _hint.visible else "?"

func _update_hint(c: Vector2i) -> void:
	var site := Land.attachment_at(biome, c)
	if view.overlay == "tide":
		_hint.text = _say("每 6 星刻来潮 · 提前 3 星刻锁定目标 · 绿洲四邻和稳固地块免疫", "Tides every 6 cycles · Targets fixed 3 cycles ahead · Stable plots and oasis neighbors are safe")
	elif view.overlay == "power":
		_hint.text = _say("四邻有效源各色取平均，向下取整 · 绿橙不抵消 · 双效只扣一次脉点", "Average valid neighbors by color, round down · No cancellation · ×2 costs one draw")
	elif not site.is_empty() and not site.tamed:
		if site.type == "seabuckthorn":
			_hint.text = _say("先用播种器把外圈变成草地 · 扩圈后取消拆除或撤走收集器，再种产点草转驯化", "Green the outer ring first · At stage 2 cancel removal or remove a collector, then sow yield plants")
		else:
			_hint.text = _say("按 4 看射线 · 第二格对向放收集器，第一格用机架挡弹 · 植物不挡弹", "4 for rays · Place opposite collectors two tiles out · Shield with frames, plants let shots pass")
	elif Land.tide_remaining > 0:
		_hint.text = _say("潮汐将至 · 按 5 查看命中格 · 用播种器稳固草地", "Tide ahead · Press 5 for targets · Stabilize grass with a propagator")
	elif not Land.in_grid(c):
		_hint.text = _say("按住右键打开轮盘 · WASD 平移 · Q/E 旋转 · Tab 俯视 · 1–6 切换图层", "Hold RMB for wheel · WASD pan · Q/E rotate · Tab top down · 1–6 layers")
	elif str(Land.get_parcel(biome, c).land).begins_with("vein_"):
		_hint.text = _say("在脉点四邻放机架 · 5 秒内注入永恒和静默 → 提取器 · 按 3 查看浓度", "Place a frame beside a vein · Inject both within 5s → Extractor · 3 for energy")
	else:
		_hint.text = _say("草地播种 · 机架注永恒 → 播种器 · 注静默 → 收集器 · 双注 → 提取器", "Sow on grass · Eternity → Propagator · Silence → Collector · Both → Extractor")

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
	sync_camera()
	_update_hint(Vector2i(-1, -1))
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
	_clock.text = _say("星刻 %d   %02d s", "Cycle %d   %02d s") % [Sim.cycle, ceili(Sim.CYCLE_SECONDS - Sim.cycle_elapsed)]
	var warn := Land.tide_remaining > 0
	_tide_text.text = (_say("潮汐  %d", "Tide  %d") % Land.tide_remaining) if warn else _say("平静", "Calm")
	if Sim.global_boost: _tide_text.text += "   ×2"
	_tide_text.add_theme_color_override("font_color", UITheme.BRASS if warn else UITheme.JADE)
	for sp: float in _speed_buttons:
		_speed_buttons[sp].set_pressed_no_signal(sp == (0.0 if Sim.paused else Sim.time_scale))

func _pip_bar(source: Dictionary) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "Pips"
	row.add_theme_constant_override("separation", 3)
	for i in 10:
		var pip := ColorRect.new()
		pip.custom_minimum_size = Vector2(9, 12)
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(pip)
	_paint_pips(row, source)
	return row

func _paint_pips(row: HBoxContainer, source: Dictionary) -> void:
	var life := int(source.get("life_pips", 0))
	var ember := int(source.get("ember_pips", 0))
	for i in 10:
		var pip: ColorRect = row.get_child(i)
		pip.color = Color("69dc9a") if i < life else (Color("ff9351") if i < life + ember else Color("697886"))
	row.tooltip_text = _say("生灵 %d  ·  余烬 %d  ·  杂质 %d", "Life %d  ·  Ember %d  ·  Impurity %d") % [life, ember, 10 - life - ember]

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
			var name_l := UITheme.label(Data.item_name(id), 13)
			name_l.name = "ItemName"
			name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(name_l)
			var quantity := UITheme.label("", 14, UITheme.BRASS)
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
	var latest := Sim.latest_canister()
	_canister_bar.visible = not latest.is_empty()
	if latest.is_empty():
		_canister_preview.text = _say("暂无储罐", "No canisters")
		_canister_preview.add_theme_color_override("font_color", UITheme.MUTED)
	else:
		_canister_preview.text = "◆ %d   %s" % [latest.cycle, Data.item_name(latest.type)]
		_canister_preview.add_theme_color_override("font_color", Data.item_color(latest.type))
		_paint_pips(_canister_bar, latest)

func _process(delta: float) -> void:
	if not Sim.running or view == null: return
	var elapsed := int(Sim.cycle_elapsed * 10.0)
	if _last_tick != elapsed:
		if floori(_last_tick * 0.1) != floori(elapsed * 0.1): _refresh_top()
		_last_tick = elapsed
		_cycle_bar.get_node("Fill").size.x = 153.0 * Sim.cycle_elapsed / Sim.CYCLE_SECONDS
		if is_instance_valid(_frame_timer):
			var frame := Sim.frame_at(biome, _last_inspect_cell)
			if not frame.is_empty(): _update_frame_timer(frame)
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
	if _inspect_dirty and not interacting:
		_update_hint(c)
		if not _inspect_collapsed: _refresh_inspector()
		_inspect_dirty = false

func _inspect_cell() -> Vector2i:
	if view == null: return Vector2i(-1, -1)
	if Land.in_grid(view.selected_cell): return view.selected_cell
	return view.hover_cell if Land.in_grid(view.hover_cell) else view.selected_cell

# ================================================================ inspector
func _refresh_inspector() -> void:
	var c: Vector2i = _inspect_cell()
	_last_inspect_cell = c
	_frame_timer = null
	_frame_progress = null
	for ch in _inspect_box.get_children():
		_inspect_box.remove_child(ch)
		ch.queue_free()
	if not Land.in_grid(c):
		_inspect_box.add_child(UITheme.label(tr("Hover or click a plot"), 18, UITheme.BRASS, true))
		_line(_say("左键锁定所选格 · 右键轮盘", "Click to pin · Hold RMB for wheel"), UITheme.MUTED)
		return
	var p := Land.get_parcel(biome, c)
	var site := Land.attachment_at(biome, c)
	var head := HBoxContainer.new()
	var title := UITheme.label(str(p.land_name), 20, UITheme.CREAM, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	if not site.is_empty():
		title.text = Data.attachments[site.type].name
		var state := _say("应激", "Stressed") if site.stage == 2 else _say("野生", "Wild")
		var caption := _say("♥ 已驯化", "♥ Tamed") if site.tamed else _say("%s 阶段 %d/2", "%s Stage %d/2") % [state, site.stage]
		head.add_child(UITheme.label(caption, 14, UITheme.JADE if site.tamed else UITheme.BRASS))
	if p.locked: _badge(head, "locked", UITheme.BRASS, _say("锁定", "Locked"))
	if p.stabilized: _badge(head, "stable", UITheme.JADE, _say("稳固", "Stable"))
	if p.occupied: _badge(head, "dismantle", UITheme.BAD, _say("占据", "Occupied"))
	if Sim.can_plant_cultivation("life", biome, c) == "": _badge(head, "sprout", UITheme.GOOD, _say("可播种", "Sow"))
	head.add_child(UITheme.label("%s%d" % [char(65 + c.x), c.y + 1], 14, UITheme.MUTED))
	_inspect_box.add_child(head)
	if p.land == "sheet_oasis":
		_line(_say("十字四邻 · 潮汐免疫", "Four neighbors · Tide immunity"), UITheme.JADE)
	elif site.is_empty() and p.flip_to != "":
		if Land.tide_immune(biome, c):
			_line(_say("潮汐免疫", "Tide immunity"), UITheme.JADE)
		elif c in Land.tide_targets.get(biome, []):
			_line(_say("潮汐  %d   →   %s", "Tide  %d   →   %s") % [Land.tide_remaining, Data.land_types[p.flip_to].name], UITheme.BRASS)

	var machine := Sim.machine_at(biome, c)
	var frame := Sim.frame_at(biome, c)
	var cult := Sim.cultivation_at(biome, c)
	if str(p.land).begins_with("vein_"):
		_vein_section(p)
	if not site.is_empty():
		_site_section(site)
	elif not machine.is_empty():
		_machine_section(machine)
	elif not frame.is_empty():
		_frame_section(frame, c)
	elif not cult.is_empty():
		_cultivation_section(cult, c)
	else:
		_empty_plot_section(p, c)
	for entry: Dictionary in attachment_actions(c):
		var button := _action_button(entry.label, entry.action, c, entry.hint)
		button.icon = entry.icon

func _badge(row: HBoxContainer, icon_id: String, tint: Color, hint: String) -> void:
	var badge := TextureRect.new()
	badge.texture = UITheme.icon(icon_id, tint)
	badge.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	badge.tooltip_text = hint
	row.add_child(badge)

func _line(caption: String, color: Color = UITheme.CREAM) -> void:
	var label := UITheme.label(caption, 14, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 300
	_inspect_box.add_child(label)

func _section(text: String) -> void:
	var l := UITheme.label(text, 15, UITheme.BRASS, true)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspect_box.add_child(HSeparator.new())
	_inspect_box.add_child(l)

func _action_button(caption: String, action: String, cell: Vector2i, reason: String = "", tint: Color = Color.WHITE) -> Button:
	var b := Button.new()
	b.text = caption
	b.focus_mode = Control.FOCUS_NONE
	b.disabled = reason != ""
	b.tooltip_text = reason
	if tint != Color.WHITE and not b.disabled:
		b.add_theme_color_override("font_color", tint)
	UITheme.button_motion(b)
	b.pressed.connect(func() -> void: plot_action_requested.emit(action, cell))
	_inspect_box.add_child(b)
	return b

func _empty_plot_section(p: Dictionary, cell: Vector2i) -> void:
	if p.support < 1: return
	if p.attachment != "":
		var sheet: Dictionary = Data.land_types[p.land].sheet
		_section(sheet.get("attachment_name", p.attachment))
		_action_button(tr("Clear attachment"), "clear", cell)
		return
	if Land.is_cultivable_land(biome, cell):
		var prediction := Sim.predict_differentiation("life", biome, cell)
		var caption := "%s   →   %s" % [tr("Sow Life"), Data.cultivation_name(prediction)]
		_action_button(caption, "plant_life", cell, Sim.can_plant_cultivation("life", biome, cell), UITheme.GOOD)
		if biome != "desert":
			_action_button(tr("Sow Ember"), "plant_ember", cell, Sim.can_plant_cultivation("ember", biome, cell), Data.item_color("ember"))
	elif p.land in ["sheet_sand", "sheet_dirt"]:
		_line(_say("播种器  ·  沙 → 土 → 稳固草地", "Propagator  ·  Sand → Dirt → Stable grass"), UITheme.MUTED)
	_action_button(tr("Place frame"), "place_frame", cell, Sim.can_place_frame(biome, cell), UITheme.BRASS)

func _vein_section(p: Dictionary) -> void:
	var stock := "∞"
	if p.land == "vein_rich": stock = _say("余 %d 次", "%d draws left") % p.remaining
	elif p.land == "vein_spring": stock = _say("冷却  %d", "Cooldown  %d") % p.cooldown
	var state := _say("可采", "Available")
	if p.occupied: state = _say("已占据 · 仅可建造", "Occupied · Build only")
	elif p.locked: state = _say("锁定 · 仅可建造", "Locked · Build only")
	elif p.cooldown > 0: state = _say("回涌中", "Refilling")
	_line("%s   ·   %s" % [state, stock], UITheme.GOOD if not (p.locked or p.occupied or p.cooldown > 0) else UITheme.BRASS)
	_inspect_box.add_child(_pip_bar(p))

func _cultivation_section(cult: Dictionary, cell: Vector2i) -> void:
	var species := str(cult.species)
	if int(cult.level) == 0:
		var predicted := Sim.predict_differentiation(cult.line, biome, cell)
		_section("%s   →   %s" % [Data.seedling_name(cult.line), Data.cultivation_name(predicted)])
		_line(Data.cultivations[predicted].condition_text["1"], UITheme.GOOD)
	else:
		var rule: Dictionary = Data.cultivations[species]
		var level := int(cult.level)
		_section("%s   Lv.%d   ·   +%d %s" % [rule.name, level, Sim.cultivation_point_yield(cult), Data.item_name(cult.line)])
		_inspect_box.add_child(_pip_bar(Sim.energy_at(biome, cell)))
		if level < int(rule.get("max_level", Data.cultivation_max_level)):
			var met := Sim.cultivation_next_condition_met(cult)
			_line("%s   ↑   %s" % ["✓" if met else "○", rule.condition_text[str(level + 1)]], UITheme.GOOD if met else UITheme.BRASS)
	_action_button(tr("Uproot"), "uproot", cell, "", UITheme.BAD)

func _frame_section(frame: Dictionary, cell: Vector2i) -> void:
	_section(_say("机架  ·  永恒 %d/1    静默 %d/1", "Frame  ·  Eternity %d/1    Silence %d/1") % [frame.eternity, frame.silence])
	_frame_timer = UITheme.label("", 14, UITheme.JADE)
	_inspect_box.add_child(_frame_timer)
	if frame.stage != "empty":
		_frame_progress = UITheme.bar(0, UITheme.JADE if frame.stage == "forming" else UITheme.BRASS, 310, 8)
		_inspect_box.add_child(_frame_progress)
	_update_frame_timer(frame)
	_line(_say("恒 → 播种器   静 → 收集器   恒＋静 → 提取器", "E → Propagator   S → Collector   E + S → Extractor"), UITheme.MUTED)
	for tech: String in ["eternity", "silence"]:
		var label := tr("Inject Eternity") if tech == "eternity" else tr("Inject Silence")
		_action_button(label, "inject_" + tech, cell, Sim.can_inject_frame(biome, cell, tech), Data.item_color(tech))
	_action_button(tr("Dismantle Frame"), "dismantle_frame", cell, "", UITheme.BAD)

func _update_frame_timer(frame: Dictionary) -> void:
	_frame_timer.text = Sim.frame_text(frame)
	if is_instance_valid(_frame_progress):
		var duration := Sim.FRAME_WINDOW_SECONDS if frame.stage == "window" else Sim.FRAME_FORM_SECONDS
		_frame_progress.get_node("Fill").size.x = 308.0 * (1.0 - float(frame.remaining) / duration)

func _machine_section(m: Dictionary) -> void:
	var mult := 2 if Sim.global_boost else int(m.efficiency_mult)
	var working: bool = m.enabled and int(m.paralyzed_cycles) == 0
	var note := "   ×2" if mult == 2 else ""
	if m.paralyzed_cycles > 0: note += _say("   瘫痪 %d", "   Stun %d") % m.paralyzed_cycles
	_section(str(Data.machines[m.type].name) + note)
	_line(m.status, UITheme.GOOD if working else UITheme.MUTED)
	if m.was_paralyzed: _line(_say("上一星刻  ·  瘫痪", "Last cycle  ·  Stunned"), UITheme.BAD)
	elif m.last_efficiency == 2: _line(_say("上一星刻  ·  ×2", "Last cycle  ·  ×2"), UITheme.BRASS)
	match m.type:
		"propagator":
			var plots := Sim.preview_propagator(biome, m.cell)
			_line(_say("可改造  %d / %d   ·   沙 → 土 → 草", "Workable  %d / %d   ·   Sand → Dirt → Grass") % [plots.modifiable, plots.total_neighbors], UITheme.JADE)
		"collector":
			var output := Sim.preview_collector(biome, m.cell)
			var life := int(output.life) * mult if working else 0
			var ember := int(output.ember) * mult if working else 0
			_line(_say("四邻   +%d 生灵   +%d 余烬", "Neighbors   +%d Life   +%d Ember") % [life, ember], UITheme.JADE)
		"extractor":
			var preview := Sim.preview_extractor(biome, m.cell)
			var output := "—"
			if preview.canister_id != "" and working: output = "%s ×%d" % [Data.item_name(preview.canister_id), mult]
			_line(_say("有效源 %d   →   %s", "Sources %d   →   %s") % [preview.source_count, output], UITheme.JADE)
			_inspect_box.add_child(_pip_bar(preview))
	_action_button(tr("Pause") if m.enabled else tr("Resume"), "toggle", m.cell)
	_action_button(tr("Dismantle"), "dismantle", m.cell, "", UITheme.BAD)

func _site_section(site: Dictionary) -> void:
	var def: Dictionary = Data.attachments[site.type]
	var thorn: bool = site.type == "seabuckthorn"
	_inspect_box.add_child(HSeparator.new())
	if site.tamed:
		if thorn:
			_line(_say("机器与四邻稳固   ·   脉簇占据", "Machines + four neighbors stable · Veins occupied"), UITheme.JADE)
			_inspect_box.add_child(_pip_bar(Sim.energy_at(biome, site.cell)))
		else:
			_line(_say("♥ 2/2   ·   增益弹 %d   →   首台机器 ×2", "♥ 2/2   ·   Boost in %d   →   First machine ×2") % (def.shot_interval - site.shot_clock), UITheme.JADE)
			_line(_say("所属脉簇仍锁定 · 不可提取", "Vein cluster stays locked · No extraction"), UITheme.BRASS)
		return
	var info := Sim.attachment_info(site)
	var status := _say("拆除未启动", "Removal not started") if site.stage == 1 else _say("拆除已停止", "Removal stopped")
	if site.dismantling:
		status = _say("拆除进行中", "Removing") if info.ready else _say("拆除暂停 · 等待收集器", "Removal on hold · Waiting for collectors")
	_line("%s   %d/2" % [status, int(site.stage) - 1], UITheme.BRASS if site.dismantling else UITheme.MUTED)
	var spacing := _say("同排或同列隔一格", "Same row/column, one gap") if thorn else _say("十字臂对向放置", "Opposite arms")
	var reward := _say("+%d 生灵", "+%d Life") % def.reward
	if not thorn: reward += _say("   全图 ×2 一星刻", "   All ×2 for one cycle")
	_line(_say("%s  收集器 ×2   ·   %s", "%s  Collectors ×2   ·   %s") % ["✓" if info.ready else "○", spacing], UITheme.GOOD if info.ready else UITheme.BRASS)
	_line(_say("拆除 → 解锁脉簇 · ", "Remove → Unlock veins · ") + reward, UITheme.MUTED)
	if thorn:
		_line(_say("锁定半径 %d   ·   产点植物 %d/%d", "Lock radius %d   ·   Yield plants %d/%d") % [site.radius, info.yield_count, def.yield_plants])
		var needs := HBoxContainer.new()
		_inspect_box.add_child(needs)
		_badge(needs, "canister", UITheme.GOOD if info.canister else UITheme.MUTED, _say("储罐", "Canister"))
		needs.add_child(UITheme.label(_say("≥%d 绿  %s    ", "≥%d Life  %s    ") % [def.canister_life, "✓" if info.canister else "○"]))
		_badge(needs, "sprout", UITheme.GOOD if Sim.count("life") >= def.cost else UITheme.MUTED, Data.item_name("life"))
		needs.add_child(UITheme.label(_say("生灵 %d/%d", "Points %d/%d") % [Sim.count("life"), def.cost]))
		_line(_say("♥  供能 %d 绿 · 机器与四邻稳固 · 占据脉簇", "♥  %d Life · Stable machine cross · Veins occupied") % def.life_pips, UITheme.JADE)
	else:
		var interval := int(def.stress_interval if site.stage == 2 else def.shot_interval)
		_line(_say("距发射 %d 星刻 · 每 %d 刻瘫痪首台机器", "Stun in %d  ·  Every %d cycle(s)  ·  Frames block") % [maxi(1, interval - site.shot_clock), interval], UITheme.BAD)
		_line(_say("♥   %d/%d   ·   异格供能 ×%d  产点 ×%d", "♥   %d/%d   ·   Separate plants   Power ×%d  Yield ×%d") % [site.tame_progress, def.tame_cycles, info.power_count, info.yield_count], UITheme.JADE)
		_line(_say("驯化 → 每 %d 星刻增益 ×2 · 脉簇仍锁定", "Tame → ×2 shot every %d cycles · Veins stay locked") % def.shot_interval, UITheme.MUTED)

# Both the inspector and the radial menu use the same requirements.
func attachment_actions(cell: Vector2i) -> Array:
	var hit := Sim.dismantle_target(biome, cell)
	if hit.is_empty(): return []
	var site: Dictionary = hit.site
	var info: Dictionary = hit.info
	if site.dismantling:
		return [{
			"label": _say("取消拆除", "Cancel removal"), "action": "cancel_dismantle",
			"icon": UITheme.icon("pause", UITheme.BRASS), "enabled": true, "hint": "",
		}]
	var result := [{
		"label": _say("启动拆除", "Start removal"), "action": "start_dismantle",
		"icon": UITheme.icon("dismantle", UITheme.BRASS), "enabled": info.ready,
		"hint": "" if info.ready else _say("收集器站位未就绪", "Position two active collectors"),
	}]
	if site.cell == cell and site.type == "seabuckthorn":
		result.append({
			"label": _say("提交驯化", "Tame"), "action": "tame",
			"icon": UITheme.icon("tame", UITheme.GOOD), "enabled": info.can_tame,
			"hint": "" if info.can_tame else _say("需要产点植物、达标储罐和生灵点", "Requires yield plants, a qualifying canister and Life"),
		})
	return result

func toggle_top_down() -> void:
	view.toggle_top_down()
	_camera_button.set_pressed_no_signal(view.top_down)

func sync_camera() -> void:
	_camera_button.set_pressed_no_signal(view.top_down)
	set_view_mode(view.overlay)

func set_view_mode(mode: String) -> void:
	if not _view_buttons.has(mode): mode = "none"
	for key: String in _view_buttons:
		_view_buttons[key].set_pressed_no_signal(key == mode)
	if view and view.overlay != mode: view.set_overlay(mode)
	_refresh_legend(mode)
	_inspect_dirty = true

func _refresh_legend(mode: String) -> void:
	for child in _legend.get_children(): child.queue_free()
	for item: Array in VIEW_MODES:
		if item[0] != mode: continue
		var label := UITheme.label(_say(item[3], item[4]), 13, UITheme.MUTED)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = 226
		_legend.add_child(label)
		break

func cycle_view_mode() -> void:
	var cur: int = 0
	for i in range(VIEW_MODES.size()):
		if _view_buttons[VIEW_MODES[i][0]].button_pressed: cur = i
	set_view_mode(VIEW_MODES[(cur + 1) % VIEW_MODES.size()][0])

func toggle_pause() -> void:
	_set_speed(Sim.time_scale if Sim.paused else 0.0)

func _set_speed(sp: float) -> void:
	if _tutorial_time_locked: return
	Sim.paused = sp == 0.0
	if not Sim.paused: Sim.time_scale = sp
	_refresh_top()

func _top_action(action: String) -> void:
	match action:
		"top_down": toggle_top_down()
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
