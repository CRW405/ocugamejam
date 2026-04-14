extends "res://card-framework/card_container.gd"

## Maximum number of cards this row can contain.
@export var max_row_size: int = 12
## Padding from row bounds.
@export var row_padding: Vector2 = Vector2(18, 14)
## Gap between cards after scaling.
@export var card_spacing: float = 14.0
## Whether cards in this row can be dragged/reordered.
@export var allow_card_movement: bool = true
## Whether cards in this row show front face.
@export var card_face_up: bool = true
## Optional cap for card scale.
@export var max_card_scale: float = 1.25
## Optional floor for card scale.
@export var min_card_scale: float = 0.4

var vertical_partitions_from_outside: Array = []
var vertical_partitions_from_inside: Array = []


func _ready() -> void:
	super._ready()
	set_notify_transform(true)
	if not resized.is_connected(_refresh_layout_after_rect_change):
		resized.connect(_refresh_layout_after_rect_change)
	var parent_control = get_parent() as Control
	if parent_control != null and not parent_control.resized.is_connected(_refresh_layout_after_rect_change):
		parent_control.resized.connect(_refresh_layout_after_rect_change)
	call_deferred("_refresh_layout_after_rect_change")


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED:
		_refresh_layout_after_rect_change()


func _refresh_layout_after_rect_change() -> void:
	if _held_cards.is_empty():
		return
	update_card_ui()


func _get_row_global_top_left() -> Vector2:
	return global_position


func _card_can_be_added(_cards: Array) -> bool:
	var already_here = true
	for card in _cards:
		if not _held_cards.has(card):
			already_here = false
	if already_here:
		return true
	# Non-movable rows (enemy) may receive spawned cards (no owner yet),
	# but must reject dragged-in player-owned cards.
	if not allow_card_movement:
		for card in _cards:
			if card == null or not is_instance_valid(card):
				continue
			var card_info_variant = card.get("card_info")
			if typeof(card_info_variant) != TYPE_DICTIONARY:
				continue
			var card_info: Dictionary = card_info_variant
			var owner = str(card_info.get("owner", "")).to_lower()
			if owner == "player":
				return false
	return _held_cards.size() + _cards.size() <= max_row_size


func _update_target_z_index() -> void:
	for i in range(_held_cards.size()):
		_held_cards[i].stored_z_index = i


func _update_target_positions() -> void:
	var count = _held_cards.size()
	if count == 0:
		vertical_partitions_from_outside.clear()
		vertical_partitions_from_inside.clear()
		if drop_zone != null:
			drop_zone.return_sensor_size()
			drop_zone.set_vertical_partitions([])
		return

	var base_size = card_manager.card_size
	var available_w = maxf(size.x - row_padding.x * 2.0, base_size.x)
	var available_h = maxf(size.y - row_padding.y * 2.0, base_size.y)
	var total_spacing = card_spacing * float(max(count - 1, 0))
	var slot_w = maxf((available_w - total_spacing) / float(max(count, 1)), 8.0)
	var scale_factor = min(slot_w / base_size.x, available_h / base_size.y)
	scale_factor = clampf(scale_factor, min_card_scale, max_card_scale)

	var scaled_w = base_size.x * scale_factor
	var scaled_h = base_size.y * scale_factor
	var used_w = scaled_w * float(count) + card_spacing * float(max(count - 1, 0))
	var start_x = row_padding.x + maxf((available_w - used_w) * 0.5, 0.0)
	var top_y = row_padding.y + maxf((available_h - scaled_h) * 0.5, 0.0)
	var row_global_top_left = _get_row_global_top_left()

	vertical_partitions_from_outside.clear()
	for i in range(count):
		var card = _held_cards[i]
		var local_x = start_x + float(i) * (scaled_w + card_spacing)
		var local_pos = Vector2(local_x, top_y)
		var desired_top_left = row_global_top_left + local_pos

		card.scale = Vector2(scale_factor, scale_factor)
		var scale_offset = card.pivot_offset * (scale_factor - 1.0)
		var node_global_pos = desired_top_left + scale_offset
		card.move(node_global_pos, 0.0)
		card.show_front = card_face_up
		card.can_be_interacted_with = allow_card_movement

		vertical_partitions_from_outside.append(desired_top_left.x + scaled_w * 0.5)

	vertical_partitions_from_inside.clear()
	if vertical_partitions_from_outside.size() > 1:
		for i in range(vertical_partitions_from_outside.size() - 1):
			var mid = (vertical_partitions_from_outside[i] + vertical_partitions_from_outside[i + 1]) / 2.0
			vertical_partitions_from_inside.append(mid)

	if drop_zone != null:
		drop_zone.set_sensor_size_flexibly(size, Vector2.ZERO)
		drop_zone.set_vertical_partitions(vertical_partitions_from_outside)


func move_cards(cards: Array, index: int = -1, with_history: bool = true) -> bool:
	if cards.size() == 1 and _held_cards.has(cards[0]) and index >= 0 and index < _held_cards.size():
		var card = cards[0]
		var current_index = _held_cards.find(card)
		if current_index == index:
			update_card_ui()
			_restore_mouse_interaction(cards)
			return true
		_reorder_card_in_row(card, current_index, index, with_history)
		_restore_mouse_interaction(cards)
		return true
	return super.move_cards(cards, index, with_history)


func _restore_mouse_interaction(cards: Array) -> void:
	for card in cards:
		card.mouse_filter = Control.MOUSE_FILTER_STOP


func _reorder_card_in_row(card, from_index: int, to_index: int, with_history: bool) -> void:
	if with_history:
		card_manager._add_history(self, [card])
	_held_cards.remove_at(from_index)
	_held_cards.insert(to_index, card)
	update_card_ui()


func hold_card(card) -> void:
	if _held_cards.has(card) and drop_zone != null and not vertical_partitions_from_inside.is_empty():
		drop_zone.set_vertical_partitions(vertical_partitions_from_inside)
	super.hold_card(card)
