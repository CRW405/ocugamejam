extends Node

class_name CardFactory

const CardScript = preload("res://entities/card/Card.gd")

static func new_card(data: Dictionary, parent_mod: int = 1):
	return CardScript.new(
		str(data.get("title", "Unknown Card")),
		str(data.get("content", "")),
		int(data.get("size", 0)),
		str(data.get("type", "html")),
		str(data.get("source", "")),
		parent_mod
	)
