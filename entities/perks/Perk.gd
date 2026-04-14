extends Reference

class_name Perk

enum Type {
	SPCECIAL,
	OFFENSIVE,
	DEFENSIVE,
	SUPPORT
}

enum Rarity {
	BASIC,
	COMMON,
	UNCOMMON,
	RARE
}

@export var title: String
@export var description: String
@export var type: Type
@export var rarity: Rarity

func _init(
	title: String = "",
	description: String = "",
	type: String = ""
	rarity: String = ""
	)
	self.title = title
	self.description = description
	self.type = type
	self.rarity = get_rarity_from_string(rarity)
	self.type = get_type_from_string(type)

func get_type_from_string(type_str: String) -> Type:
	match type_str.to_lower():
		"special": return Type.SPCECIAL
		"offensive": return Type.OFFENSIVE
		"defensive": return Type.DEFENSIVE
		"support": return Type.SUPPORT
		_: return Type.SPCECIAL # default to SPECIAL if unknown

func get_rarity_from_string(rarity_str: String) -> RARITY:
	match rarity_str.to_lower():
		"basic": return RARITY.BASIC
		"common": return RARITY.COMMON
		"uncommon": return RARITY.UNCOMMON
		"rare": return RARITY.RARE
		_: return RARITY.BASIC # default to BASIC if unknown


