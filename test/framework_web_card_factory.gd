extends "res://card-framework/card_factory.gd"

@export var default_card_scene: PackedScene

var card_catalog: Dictionary = {}
var _back_texture: Texture2D


func _ready() -> void:
	if default_card_scene == null:
		default_card_scene = load("res://card-framework/card.tscn") as PackedScene
	_back_texture = _make_texture(Color(0.12, 0.12, 0.15, 1.0))


func set_card_catalog(cards: Array) -> void:
	card_catalog.clear()
	for card_data in cards:
		if card_data is Dictionary:
			var card_id = str(card_data.get("id", ""))
			if card_id == "":
				continue
			card_catalog[card_id] = card_data.duplicate(true)


func add_card_def(card_data: Dictionary) -> bool:
	var card_id = str(card_data.get("id", ""))
	if card_id == "":
		push_error("Cannot add dynamic card definition without an id.")
		return false
	card_catalog[card_id] = card_data.duplicate(true)
	return true


func preload_card_data() -> void:
	pass


func create_card(card_name: String, target):
	if default_card_scene == null:
		push_error("Framework demo factory is missing default_card_scene.")
		return null
	if not card_catalog.has(card_name):
		push_error("Framework demo factory missing card data: %s" % card_name)
		return null

	var card = default_card_scene.instantiate()
	if card == null or not card.has_method("set_faces"):
		push_error("Framework demo factory expected a card scene with set_faces().")
		return null

	if not target._card_can_be_added([card]):
		card.queue_free()
		return null

	var card_info: Dictionary = card_catalog[card_name]
	var cards_node = target.get_node_or_null("Cards")
	if cards_node == null:
		card.queue_free()
		push_error("Target card container is missing Cards node.")
		return null

	card.card_info = card_info
	card.card_size = card_size
	cards_node.add_child(card)
	target.add_card(card)

	card.card_name = card_name
	card.set_faces(_make_front_texture(card_info), _back_texture)
	if card.has_method("refresh_display"):
		card.refresh_display()
	return card


func _make_front_texture(card_info: Dictionary) -> Texture2D:
	var card_type = str(card_info.get("type", "html")).to_lower()
	var power = int(card_info.get("power", 0))
	var health = int(card_info.get("health", 0))
	var saturation_boost = clampf(float(power + health) / 50.0, 0.0, 0.15)
	var color = _color_for_type(card_type)
	color = Color(
		clampf(color.r + saturation_boost, 0.0, 1.0),
		clampf(color.g + saturation_boost, 0.0, 1.0),
		clampf(color.b + saturation_boost, 0.0, 1.0),
		1.0
	)
	return _make_texture(color)


func _make_texture(fill: Color) -> Texture2D:
	var width = int(card_size.x)
	var height = int(card_size.y)
	if width <= 0:
		width = 150
	if height <= 0:
		height = 210

	var image = Image.create(width, height, false, Image.FORMAT_RGBA8)
	image.fill(fill)

	var border = Color(0.05, 0.05, 0.08, 1.0)
	for x in range(width):
		image.set_pixel(x, 0, border)
		image.set_pixel(x, height - 1, border)
	for y in range(height):
		image.set_pixel(0, y, border)
		image.set_pixel(width - 1, y, border)

	return ImageTexture.create_from_image(image)


func _color_for_type(card_type: String) -> Color:
	match card_type:
		"html":
			return Color(0.35, 0.55, 0.95, 1.0)
		"css":
			return Color(0.40, 0.85, 0.95, 1.0)
		"js":
			return Color(0.95, 0.78, 0.20, 1.0)
		"image":
			return Color(0.65, 0.52, 0.96, 1.0)
		"div":
			return Color(0.95, 0.42, 0.55, 1.0)
		"p":
			return Color(0.95, 0.60, 0.40, 1.0)
		"span":
			return Color(0.70, 0.92, 0.40, 1.0)
		"list":
			return Color(0.54, 0.85, 0.62, 1.0)
		_:
			return Color(0.75, 0.75, 0.75, 1.0)
