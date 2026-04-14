extends RefCounted

class_name Card

enum Type {
	HTML,
	CSS,
	JS,
	IMAGE,
	P,
	DIV,
	SPAN,
	LIST
}

const POWER_CAP_BASE := 12
const POWER_CAP_PER_DIFF := 6
const HEALTH_CAP_BASE := 18
const HEALTH_CAP_PER_DIFF := 8

@export var title: String
@export var content: String
@export var size: int
@export var type: Type
@export var power: int
@export var health: int
@export var source: String
@export var perks: Array
@export var effects: Array

func _init(
	title: String = "",
	content: String = "",
	size: int = 0,
	card_type: String = "html",
	source: String = "",
	parent_mod: int = 0
	):
	self.title = title
	self.content = content
	self.size = size
	self.source = source
	self.type = get_type_from_string(card_type)

	self.power = calc_power(self.type, size, parent_mod)
	self.health = calc_health(self.type, size, parent_mod)
	self.perks = roll_perks(self.type, size, parent_mod)
	self.effects = []

func get_type_from_string(type_str: String) -> Type:
	match type_str.to_lower():
		"html": return Type.HTML
		"css": return Type.CSS
		"js": return Type.JS
		"image": return Type.IMAGE
		"p": return Type.P
		"div": return Type.DIV
		"span": return Type.SPAN
		"list": return Type.LIST
		_: return Type.HTML # default to HTML if unknown

static func type_to_string(card_type: Type) -> String:
	match card_type:
		Type.HTML: return "HTML"
		Type.CSS: return "CSS"
		Type.JS: return "JS"
		Type.IMAGE: return "IMAGE"
		Type.P: return "P"
		Type.DIV: return "DIV"
		Type.SPAN: return "SPAN"
		Type.LIST: return "LIST"
		_: return "HTML"

func calc_power(card_type: Type, size: int, parent_mod: int) -> int:
	var base = 0

	if card_type == Type.IMAGE:
			base = 5
			var raw_image_power = base + int(((size / 200) * parent_mod) / 100)
			return mini(raw_image_power, get_power_cap_for_difficulty(parent_mod))

	match card_type:
		Type.HTML: base = 10
		Type.CSS: base = 1
		Type.JS: base = 5
		Type.P: base = 3
		Type.DIV: base = 5
		Type.SPAN: base = 2
		Type.LIST: base = 6

	var raw_power = base + int((size * parent_mod) / 200)
	return mini(raw_power, get_power_cap_for_difficulty(parent_mod))

func calc_health(card_type: Type, size: int, parent_mod: int) -> int:
	var base = 0

	if card_type == Type.IMAGE:
			base = 8
			var raw_image_health = base + int(((size / 100) * parent_mod) / 100)
			return mini(raw_image_health, get_health_cap_for_difficulty(parent_mod))

	match card_type:
		Type.HTML: base = 10
		Type.CSS: base = 2
		Type.JS: base = 8
		Type.P: base = 5
		Type.DIV: base = 10
		Type.SPAN: base = 3
		Type.LIST: base = 12

	var raw_health = base + int((size * parent_mod) / 100)
	return mini(raw_health, get_health_cap_for_difficulty(parent_mod))


static func get_power_cap_for_difficulty(parent_mod: int) -> int:
	var safe_diff = maxi(1, parent_mod)
	return POWER_CAP_BASE + (POWER_CAP_PER_DIFF * safe_diff)


static func get_health_cap_for_difficulty(parent_mod: int) -> int:
	var safe_diff = maxi(1, parent_mod)
	return HEALTH_CAP_BASE + (HEALTH_CAP_PER_DIFF * safe_diff)

func roll_perks(card_type: Type, size: int, parent_mod: int) -> Array:
	var rolled_perks: Array = []
	for _i in range(max(parent_mod, 0)):
		var roll = randi() % 100 + int(size / 40)
		match card_type:
			Type.JS:
				if roll >= 95:
					rolled_perks.append("Script Chain")
				elif roll >= 70:
					rolled_perks.append("Async Trigger")
			Type.CSS:
				if roll >= 95:
					rolled_perks.append("Cascade Shield")
				elif roll >= 70:
					rolled_perks.append("Style Guard")
			Type.IMAGE:
				if roll >= 95:
					rolled_perks.append("Sprite Burst")
				elif roll >= 70:
					rolled_perks.append("Visual Support")
			Type.HTML, Type.DIV, Type.P, Type.SPAN, Type.LIST:
				if roll >= 95:
					rolled_perks.append("DOM Smash")
				elif roll >= 70:
					rolled_perks.append("Tag Pressure")
	return rolled_perks
