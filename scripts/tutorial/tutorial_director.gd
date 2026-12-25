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
	if _complete: return
	_biome = biome
	_overlay = overlay
	_overlay.intro_dismissed.connect(_next)
	for cell in Land.machine_neighbors(Land.start_oasis, "adjacent"):
		if Sim.can_plant_cultivation("life", biome, cell) != "": continue
		var sites := Land.machine_neighbors(cell, "adjacent").filter(
			func(c: Vector2i) -> bool: return Sim.can_place_frame(biome, c) == "")
		if sites.size() < Data.machine_order.size(): continue
		_add(cell, "plant_life")
		for i in Data.machine_order.size():
			var recipe: Dictionary = Data.machines[Data.machine_order[i]].deployment
			_add(sites[i], "place_frame")
			for point: String in ["eternity", "silence"]:
				if recipe[point] == 1: _add(sites[i], "inject_" + point)
			_add(sites[i], "wait")
			_add(sites[i], "card")
		break
	_next()

func _add(cell: Vector2i, command: String) -> void:
	_steps.append({"cell": cell, "action": command})

func is_complete() -> bool:
	return _complete

func stop() -> void:
	set_process(false)

func open_menu(cell: Vector2i) -> bool:
	if cell != target or action in ["", "wait", "card"]: return false
	_overlay.show_sector()
	return true

func cancel_selection() -> void:
	if not _complete and action not in ["", "wait", "card"]:
		_overlay.show_tiles([target])

func advance(command: String) -> void:
	if action == command: _next()

func finish() -> void:
	if _complete: return
	_complete = true
	stop()
	if _overlay: _overlay.clear_hint()
	Sim.paused = false
	get_parent().hud.set_tutorial_time_locked(false)
	finished.emit()

func _next() -> void:
	_overlay.clear_hint()
	if _steps.is_empty():
		Sim.skip_cycle()
		finish()
		return
	var step: Dictionary = _steps.pop_front()
	action = step.action
	target = step.cell
	Sim.paused = action != "wait"
	get_parent().hud.set_tutorial_time_locked(Sim.paused)
	match action:
		"wait": pass
		"card": _overlay.show_intro(target, Sim.machine_at(_biome, target).type)
		_: cancel_selection()

func _process(_delta: float) -> void:
	if Sim.paused or Settings.is_open() or get_parent().pause_menu.active: return
	if action == "wait" and not Sim.machine_at(_biome, target).is_empty(): _next()
