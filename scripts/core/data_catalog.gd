extends Node
## Loads every JSON table in res://data. All game rules live in these files.

var element_ids: Array[String] = ["life", "ember", "silence", "eternity"]

var elements: Dictionary = {}
var attachments: Dictionary = {}
var land_types: Dictionary = {}
var biomes: Dictionary = {}
var biome_order: Array[String] = []
var items: Dictionary = {}
var item_order: Array[String] = []
var machines: Dictionary = {}
var machine_order: Array[String] = []
var seedlings: Dictionary = {}
var cultivations: Dictionary = {}
var cultivation_order: Array[String] = []
var cultivation_max_level: int = 3

func _ready() -> void:
	reload()

func reload() -> void:
	elements = _read("res://data/elements.json").get("elements", {})
	attachments = _read("res://data/attachments.json").attachments
	land_types = _read("res://data/land_types.json").get("land_types", {})
	var b: Dictionary = _read("res://data/biomes.json")
	biomes = b.get("biomes", {})
	biome_order.clear()
	for id: Variant in b.get("order", []):
		biome_order.append(str(id))
	var item_doc: Dictionary = _read("res://data/items.json")
	items = item_doc.get("items", {})
	item_order.clear()
	for id: Variant in item_doc.get("order", []):
		if items.has(str(id)):
			item_order.append(str(id))
	for id: Variant in items.keys():
		if str(id) not in item_order:
			item_order.append(str(id))
	machines = _read("res://data/machines.json").get("machines", {})
	machine_order.clear()
	for id: Variant in machines.keys():
		machine_order.append(str(id))
	machine_order.sort_custom(func(a: String, b2: String) -> bool:
		return int(machines[a].get("order", 99)) < int(machines[b2].get("order", 99)))
	var cult_doc: Dictionary = _read("res://data/cultivations.json")
	cultivation_max_level = int(cult_doc.get("max_level", 3))
	seedlings = cult_doc.get("seedlings", {})
	cultivations = cult_doc.get("cultivations", {})
	cultivation_order.clear()
	for id: Variant in cultivations.keys():
		cultivation_order.append(str(id))
	cultivation_order.sort_custom(func(a: String, b2: String) -> bool:
		var pa := int(cultivations[a].get("priority", 0))
		var pb := int(cultivations[b2].get("priority", 0))
		if pa != pb: return pa > pb
		return a < b2)

func cultivations_for_line(line: String) -> Array[String]:
	var result: Array[String] = []
	for id: String in cultivation_order:
		if str(cultivations[id].get("line", "")) == line:
			result.append(id)
	return result

func cultivation_name(id: String) -> String:
	return str(cultivations.get(id, {}).get("name", id))

func seedling_name(line: String) -> String:
	return str(seedlings.get(line, {}).get("name", line))

func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("Missing data file: " + path)
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		_translate_fields(parsed)
		return parsed
	push_error("Bad JSON: " + path)
	return {}

func item_name(id: String) -> String:
	return str(items.get(id, {}).get("name", id))

func item_color(id: String) -> Color:
	return Color(str(items.get(id, {}).get("color", "#cccccc")))

func biome_name(id: String) -> String:
	return str(biomes.get(id, {}).get("name", id))

func palette(biome: String, key: String) -> Color:
	return Color(str(biomes.get(biome, {}).get("palette", {}).get(key, "#808080")))

func counts_text(counts: Dictionary) -> String:
	var parts: PackedStringArray = []
	for id: String in counts:
		parts.append("%d %s" % [int(counts[id]), item_name(id)])
	return ", ".join(parts) if not parts.is_empty() else tr("nothing")

func _translate_fields(value: Variant) -> void:
	if value is Dictionary:
		for key: Variant in value:
			var k := str(key)
			# Condition keys reference stable IDs.
			if k == "conditions": continue
			if k in ["name", "description", "subtitle", "instructions", "base", "tide", "tide_description", "attachment_name"] and value[key] is String:
				value[key] = tr(str(value[key]))
			elif k == "condition_text" and value[key] is Dictionary:
				var ct: Dictionary = value[key]
				for lvl: Variant in ct:
					if ct[lvl] is String:
						ct[lvl] = tr(str(ct[lvl]))
			else:
				_translate_fields(value[key])
	elif value is Array:
		for entry: Variant in value:
			_translate_fields(entry)
