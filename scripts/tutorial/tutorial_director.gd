extends Node
## The guide uses the same wheel and commands as free play. Pause during input
## so the player can study the recipes without losing the second injection.
signal finished
var action := ""
var target := Vector2i(-1, -1)
var _overlay: Control
var _biome := ""
var _steps: Array[Dictionary] = []
var _complete := false

func _ready() -> void:
	Sim.paused = true
	get_parent().hud.set_tutorial_time_locked(true)

func start(biome: String, overlay: Control) -> void:
	_biome = biome
	_overlay = overlay
	_overlay.intro_dismissed.connect(_next)
	# Choose a central patch with a plant and three accessible machine sites.
	var center := Vector2i(5, 5)
	var best := 999
	for y in range(1, Land.GRID - 1):
		for x in range(1, Land.GRID - 1):
			var c := Vector2i(x, y)
			var distance := c.distance_squared_to(Vector2i(5, 5))
			if distance >= best or Land.get_parcel(biome, c).support < 1: continue
			var neighbors := _sites(c)
			if neighbors.size() < 3: continue
			best = distance
			center = c
	_add_site(center, "plant_life")
	var sites := _sites(center)
	for i in Data.machine_order.size():
		var id: String = Data.machine_order[i]
		var cell := sites[i]
		_add_site(cell, "place_frame")
		for point: String in ["eternity", "silence"]:
			if Data.machines[id].deployment[point] == 1: _add(cell, "inject_" + point)
		_add(cell, "wait")
		_add(cell, "card")
	_add(center, "tide")
	_next()

func _sites(c: Vector2i) -> Array[Vector2i]:
	var sites: Array[Vector2i] = []
	for cell in Land.machine_neighbors(c, "adjacent"):
		if Land.get_parcel(_biome, cell).support >= 1: sites.append(cell)
	return sites

func _add_site(cell: Vector2i, item: String) -> void:
	if Land.get_parcel(_biome, cell).attachment != "": _add(cell, "clear")
	_add(cell, item)

func _add(cell: Vector2i, command: String) -> void:
	_steps.append({"cell": cell, "action": command})

func is_complete() -> bool:
	return _complete

func stop() -> void:
	set_process(false)

func open_menu(cell: Vector2i) -> bool:
	if cell != target or action in ["", "wait", "card", "tide"]: return false
	_overlay.show_sector()
	return true

func cancel_selection() -> void:
	if not _complete and action not in ["", "wait", "card", "tide"]:
		_overlay.show_tiles([target])

func advance(command: String) -> void:
	if action == command: _next()

func _next() -> void:
	_overlay.clear_hint()
	if _steps.is_empty():
		_complete = true
		stop()
		Sim.paused = false
		get_parent().hud.set_tutorial_time_locked(false)
		finished.emit()
		return
	var step: Dictionary = _steps.pop_front()
	action = step.action
	target = step.cell
	Sim.paused = action not in ["wait", "tide"]
	get_parent().hud.set_tutorial_time_locked(Sim.paused)
	match action:
		"wait": pass
		"card": _overlay.show_intro(target, Sim.machine_at(_biome, target).type)
		"tide": Land.start_tide()
		_: cancel_selection()

func _process(_delta: float) -> void:
	if Sim.paused or Settings.is_open() or get_parent().pause_menu.active: return
	if action == "wait" and not Sim.machine_at(_biome, target).is_empty(): _next()
	elif action == "tide" and Land.tide_state.is_empty(): _next()
