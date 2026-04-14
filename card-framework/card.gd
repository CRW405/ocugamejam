## A card object that represents a single playing card with drag-and-drop functionality.
##
## The Card class extends DraggableObject to provide interactive card behavior including
## hover effects, drag operations, and visual state management. Cards can display
## different faces (front/back) and integrate with the card framework's container system.
##
## Key Features:
## - Visual state management (front/back face display)
## - Drag-and-drop interaction with state machine
## - Integration with CardContainer for organized card management
## - Hover animation and visual feedback
##
## Usage:
## [codeblock]
## var card = card_factory.create_card("ace_spades", target_container)
## card.show_front = true
## card.move(target_position, 0)
## [/codeblock]
extends "res://card-framework/draggable_object.gd"

const CardSettings = preload("res://card-framework/card_framework_settings.gd")

# Static counters for global card state tracking
static var hovering_card_count: int = 0
static var holding_card_count: int = 0


## The name of the card.
@export var card_name: String
## The size of the card.
@export var card_size: Vector2 = CardSettings.LAYOUT_DEFAULT_CARD_SIZE
## The texture for the front face of the card.
@export var front_image: Texture2D
## The texture for the back face of the card.
@export var back_image: Texture2D
## Whether the front face of the card is shown.
## If true, the front face is visible; otherwise, the back face is visible.
@export var show_front: bool = true:
	set(value):
		_show_front = value
		_update_face_visibility()
	get:
		return _show_front
## The TextureRect node for displaying the front face of the card.
## If not assigned, will fallback to $FrontFace/TextureRect for backward compatibility.
@export var front_face_texture: TextureRect
## The TextureRect node for displaying the back face of the card.
## If not assigned, will fallback to $BackFace/TextureRect for backward compatibility.
@export var back_face_texture: TextureRect
## Label used to display card title.
@export var title_label: Label
## Legacy label used to display combined card stats.
@export var stats_label: Label
## Label used to display card power.
@export var power_label: Label
## Label used to display card health.
@export var health_label: Label
## Label used to display card content.
@export var content_label: Label
## Texture preview for image cards.
@export var image_preview: TextureRect
## Error label shown when image card fails to load.
@export var image_error_label: Label
## Optional panel used to draw a type-colored border around the card face.
@export var border_panel: Panel
## HTTP request node for loading image card URLs.
@export var image_request: HTTPRequest


# Card data and container reference
var card_info: Dictionary
var card_container
var _show_front: bool = true
var active_image_url: String = ""
var pending_image_url: String = ""
var _cached_image_texture: Texture2D


func _ready() -> void:
	super._ready()

	# Fallback to hardcoded paths if not assigned (backward compatibility)
	if front_face_texture == null:
		front_face_texture = $FrontFace/TextureRect if has_node("FrontFace/TextureRect") else null
	if back_face_texture == null:
		back_face_texture = $BackFace/TextureRect if has_node("BackFace/TextureRect") else null
	if title_label == null:
		title_label = $FrontFace/InfoMargin/InfoVBox/TitleLabel if has_node("FrontFace/InfoMargin/InfoVBox/TitleLabel") else null
	if power_label == null:
		if has_node("FrontFace/InfoMargin/InfoVBox/StatsRow/PowerLabel"):
			power_label = $FrontFace/InfoMargin/InfoVBox/StatsRow/PowerLabel
		else:
			power_label = $FrontFace/InfoMargin/InfoVBox/PowerLabel if has_node("FrontFace/InfoMargin/InfoVBox/PowerLabel") else null
	if health_label == null:
		if has_node("FrontFace/InfoMargin/InfoVBox/StatsRow/HealthLabel"):
			health_label = $FrontFace/InfoMargin/InfoVBox/StatsRow/HealthLabel
		else:
			health_label = $FrontFace/InfoMargin/InfoVBox/HealthLabel if has_node("FrontFace/InfoMargin/InfoVBox/HealthLabel") else null
	if stats_label == null:
		stats_label = $FrontFace/InfoMargin/InfoVBox/StatsLabel if has_node("FrontFace/InfoMargin/InfoVBox/StatsLabel") else null
	if content_label == null:
		if has_node("FrontFace/InfoMargin/InfoVBox/ContentLayer/ContentLabel"):
			content_label = $FrontFace/InfoMargin/InfoVBox/ContentLayer/ContentLabel
		else:
			content_label = $FrontFace/InfoMargin/InfoVBox/ContentLabel if has_node("FrontFace/InfoMargin/InfoVBox/ContentLabel") else null
	if image_preview == null:
		if has_node("FrontFace/InfoMargin/InfoVBox/ContentLayer/ImagePreview"):
			image_preview = $FrontFace/InfoMargin/InfoVBox/ContentLayer/ImagePreview
		else:
			image_preview = $FrontFace/InfoMargin/InfoVBox/ImagePreview if has_node("FrontFace/InfoMargin/InfoVBox/ImagePreview") else null
	if image_error_label == null:
		if has_node("FrontFace/InfoMargin/InfoVBox/ContentLayer/ImageErrorLabel"):
			image_error_label = $FrontFace/InfoMargin/InfoVBox/ContentLayer/ImageErrorLabel
		else:
			image_error_label = $FrontFace/InfoMargin/InfoVBox/ImageErrorLabel if has_node("FrontFace/InfoMargin/InfoVBox/ImageErrorLabel") else null
	if border_panel == null:
		border_panel = $FrontFace/BorderPanel if has_node("FrontFace/BorderPanel") else null
	if image_request == null:
		image_request = $ImageRequest if has_node("ImageRequest") else null
	if title_label != null:
		title_label.max_lines_visible = 2
		title_label.clip_text = true

	# Verify required nodes are available
	if front_face_texture == null or back_face_texture == null:
		push_error("Card requires front_face_texture and back_face_texture to be assigned or FrontFace/TextureRect and BackFace/TextureRect nodes to exist")
		return

	_set_control_size_if_unanchored(front_face_texture, card_size)
	_set_control_size_if_unanchored(back_face_texture, card_size)
	if has_node("FrontFace"):
		$FrontFace.size = card_size
	if has_node("BackFace"):
		$BackFace.size = card_size
	size = card_size
	if front_image:
		front_face_texture.texture = front_image
	if back_image:
		back_face_texture.texture = back_image
	pivot_offset = card_size / 2

	# Apply deferred face visibility update
	_update_face_visibility()
	if image_request != null and not image_request.request_completed.is_connected(_on_image_request_completed):
		image_request.request_completed.connect(_on_image_request_completed)
	refresh_display()


## Updates the visibility of front and back face textures based on show_front value.
## Safe to call before @onready variables are initialized.
func _update_face_visibility() -> void:
	# Only apply if texture nodes are ready
	if front_face_texture != null and back_face_texture != null:
		if _show_front:
			# When a custom border panel is used as the card front skin,
			# keep the generated front texture hidden to avoid corner bleed.
			front_face_texture.visible = (border_panel == null)
			back_face_texture.visible = false
		else:
			front_face_texture.visible = false
			back_face_texture.visible = true


func _on_move_done() -> void:
	card_container.on_card_move_done(self)


## Sets the front and back face textures for this card.
##
## @param front_face: The texture to use for the front face
## @param back_face: The texture to use for the back face
func set_faces(front_face: Texture2D, back_face: Texture2D) -> void:
	front_face_texture.texture = front_face
	back_face_texture.texture = back_face
	refresh_display()


## Refreshes the card text/image overlays from card_info.
func refresh_display() -> void:
	_apply_title_and_stats()
	_apply_content()
	_apply_type_border()


func _apply_title_and_stats() -> void:
	var resolved_title = str(card_info.get("title", "")).strip_edges()
	if resolved_title == "":
		resolved_title = str(card_name).strip_edges()
	if resolved_title == "":
		resolved_title = "Card"
	if resolved_title.length() > 52:
		resolved_title = resolved_title.substr(0, 49) + "..."
	if title_label != null:
		title_label.text = resolved_title

	var power = int(card_info.get("power", 0))
	var health = int(card_info.get("health", 0))
	if power_label != null:
		power_label.text = "Power: %d" % power
	if health_label != null:
		health_label.text = "Health: %d" % health
	if stats_label != null:
		stats_label.text = "Power: %d  Health: %d" % [power, health]


func _apply_content() -> void:
	if content_label == null:
		return

	var card_type = str(card_info.get("type", "")).to_lower()
	if card_type == "image":
		_apply_image_content()
		return

	_cancel_image_request()
	active_image_url = ""
	pending_image_url = ""
	_cached_image_texture = null
	if image_preview != null:
		image_preview.visible = false
		image_preview.texture = null
	if image_error_label != null:
		image_error_label.visible = false

	content_label.visible = true
	content_label.text = str(card_info.get("content", ""))
	call_deferred("_fit_content_text")


func _apply_image_content() -> void:
	var image_url = _resolve_image_url()
	if content_label != null:
		content_label.visible = false

	if image_url == "":
		_show_image_error("Image URL missing")
		return

	if image_request == null:
		_show_image_error("Image loader missing")
		return

	# Avoid repeating requests while one is already pending for this exact URL.
	if pending_image_url == image_url:
		return

	# Reuse the already loaded preview when refresh_display() is called repeatedly.
	if active_image_url == image_url and _cached_image_texture != null:
		if image_preview != null:
			image_preview.texture = _cached_image_texture
			image_preview.visible = true
		if image_error_label != null:
			image_error_label.visible = false
		return

	if image_error_label != null:
		image_error_label.visible = false
	if image_preview != null:
		image_preview.visible = false
		image_preview.texture = null

	_cancel_image_request()
	pending_image_url = image_url
	active_image_url = ""
	_cached_image_texture = null
	var request_error = image_request.request(image_url)
	if request_error != OK:
		pending_image_url = ""
		_show_image_error("Image load error: %s" % error_string(request_error))


func _resolve_image_url() -> String:
	var content = str(card_info.get("content", "")).strip_edges()
	if content.begins_with("http://") or content.begins_with("https://"):
		return content
	var source = str(card_info.get("source", "")).strip_edges()
	if source.begins_with("http://") or source.begins_with("https://"):
		return source
	return ""


func _show_image_error(message: String) -> void:
	_replace_failed_image_with_fallback(message)


func _replace_failed_image_with_fallback(error_message: String) -> void:
	var fallback_pool: Array = [
		{
			"type": "html",
			"content": "<div>Image load failed. Recovered as HTML fragment.</div>"
		},
		{
			"type": "css",
			"content": ".image-fallback { display: block; border: 1px dashed #999; }"
		},
		{
			"type": "js",
			"content": "console.log('Image fallback card activated');"
		}
	]
	var replacement: Dictionary = fallback_pool[randi() % fallback_pool.size()]
	card_info["type"] = str(replacement.get("type", "html"))
	card_info["content"] = str(replacement.get("content", "Image fallback fragment"))
	card_info["source"] = "image_fallback"

	var current_title = str(card_info.get("title", card_name))
	if not current_title.ends_with(" (Fallback)"):
		card_info["title"] = "%s (Fallback)" % current_title

	if image_preview != null:
		image_preview.visible = false
		image_preview.texture = null
	_cached_image_texture = null
	if image_error_label != null:
		image_error_label.text = "Recovered: %s" % error_message
		image_error_label.visible = true

	refresh_display()


func _apply_type_border() -> void:
	if border_panel == null:
		return
	var card_type = str(card_info.get("type", "html")).to_lower()
	var style = StyleBoxFlat.new()
	style.bg_color = Color(1, 1, 1, 1)
	style.draw_center = true
	style.border_width_left = 5
	style.border_width_top = 5
	style.border_width_right = 5
	style.border_width_bottom = 5
	style.corner_radius_top_left = 8
	style.corner_radius_top_right = 8
	style.corner_radius_bottom_left = 8
	style.corner_radius_bottom_right = 8
	style.anti_aliasing = false
	style.border_color = _border_color_for_type(card_type)
	border_panel.add_theme_stylebox_override("panel", style)


func _border_color_for_type(card_type: String) -> Color:
	match card_type:
		"html":
			return Color(0.20, 0.40, 0.90, 1.0)
		"css":
			return Color(0.20, 0.75, 0.95, 1.0)
		"js":
			return Color(0.92, 0.72, 0.10, 1.0)
		"image":
			return Color(0.55, 0.35, 0.88, 1.0)
		"div":
			return Color(0.90, 0.30, 0.45, 1.0)
		"p":
			return Color(0.92, 0.55, 0.30, 1.0)
		"span":
			return Color(0.45, 0.78, 0.25, 1.0)
		"list":
			return Color(0.35, 0.72, 0.48, 1.0)
		_:
			return Color(0.15, 0.15, 0.15, 1.0)


func _fit_content_text() -> void:
	if content_label == null or not content_label.visible:
		return

	var font = content_label.get_theme_font("font")
	if font == null:
		content_label.add_theme_font_size_override("font_size", 8)
		return

	var available_width = maxf(content_label.size.x, 24.0)
	var available_height = maxf(content_label.size.y, 20.0)
	var content_text = content_label.text
	for size in range(14, 5, -1):
		var measured = font.get_multiline_string_size(content_text, HORIZONTAL_ALIGNMENT_LEFT, available_width, size)
		if measured.y <= available_height:
			content_label.add_theme_font_size_override("font_size", size)
			return
	content_label.add_theme_font_size_override("font_size", 6)


func _on_image_request_completed(result: int, response_code: int, headers: PackedStringArray, body: PackedByteArray) -> void:
	if pending_image_url == "":
		return

	var current_url = pending_image_url
	pending_image_url = ""
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_show_image_error("Image load failed (HTTP %d)" % response_code)
		return
	if body.is_empty():
		_show_image_error("Image body was empty")
		return

	var content_type = _get_header_value(headers, "content-type").to_lower()
	if content_type != "" and not content_type.begins_with("image/"):
		_show_image_error("Image URL returned non-image content")
		return

	var image = Image.new()
	var decode_error = _load_image_from_body(image, headers, body)
	if decode_error != OK:
		_show_image_error("Image decode failed (%s)" % error_string(decode_error))
		return

	if image_preview != null:
		_cached_image_texture = ImageTexture.create_from_image(image)
		image_preview.texture = _cached_image_texture
		image_preview.visible = true
	if image_error_label != null:
		image_error_label.visible = false
	active_image_url = current_url


func _load_image_from_body(image: Image, headers: PackedStringArray, body: PackedByteArray) -> int:
	var detected_type = _detect_image_type(headers, body)
	if detected_type == "":
		return ERR_FILE_UNRECOGNIZED
	return _decode_image(image, body, detected_type)


func _decode_image(image: Image, body: PackedByteArray, image_type: String) -> int:
	match image_type:
		"png":
			return image.load_png_from_buffer(body)
		"jpg":
			return image.load_jpg_from_buffer(body)
		"webp":
			return image.load_webp_from_buffer(body)
		_:
			return ERR_UNAVAILABLE


func _detect_image_type(headers: PackedStringArray, body: PackedByteArray) -> String:
	var content_type = _get_header_value(headers, "content-type").to_lower()
	if content_type.contains("png"):
		return "png"
	if content_type.contains("jpeg") or content_type.contains("jpg"):
		return "jpg"
	if content_type.contains("webp"):
		return "webp"

	if _matches_png_signature(body):
		return "png"
	if _matches_jpg_signature(body):
		return "jpg"
	if _matches_webp_signature(body):
		return "webp"
	return ""


func _matches_png_signature(body: PackedByteArray) -> bool:
	if body.size() < 8:
		return false
	return (
		body[0] == 0x89
		and body[1] == 0x50
		and body[2] == 0x4E
		and body[3] == 0x47
		and body[4] == 0x0D
		and body[5] == 0x0A
		and body[6] == 0x1A
		and body[7] == 0x0A
	)


func _matches_jpg_signature(body: PackedByteArray) -> bool:
	if body.size() < 3:
		return false
	return body[0] == 0xFF and body[1] == 0xD8 and body[2] == 0xFF


func _matches_webp_signature(body: PackedByteArray) -> bool:
	if body.size() < 12:
		return false
	return (
		body[0] == 0x52
		and body[1] == 0x49
		and body[2] == 0x46
		and body[3] == 0x46
		and body[8] == 0x57
		and body[9] == 0x45
		and body[10] == 0x42
		and body[11] == 0x50
	)


func _get_header_value(headers: PackedStringArray, header_name: String) -> String:
	var needle = header_name.to_lower() + ":"
	for header in headers:
		var header_text = str(header)
		if header_text.to_lower().begins_with(needle):
			return header_text.substr(needle.length()).strip_edges()
	return ""


func _cancel_image_request() -> void:
	if image_request != null and image_request.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		image_request.cancel_request()


func _set_control_size_if_unanchored(control: Control, target_size: Vector2) -> void:
	var horizontal_fixed = is_equal_approx(control.anchor_left, control.anchor_right)
	var vertical_fixed = is_equal_approx(control.anchor_top, control.anchor_bottom)
	if horizontal_fixed and vertical_fixed:
		control.size = target_size


## Returns the card to its original position with smooth animation.
func return_card() -> void:
	super.return_to_original()


# Override state entry to add card-specific logic
func _enter_state(state: DraggableState, from_state: DraggableState) -> void:
	super._enter_state(state, from_state)
	
	match state:
		DraggableState.HOVERING:
			hovering_card_count += 1
		DraggableState.HOLDING:
			holding_card_count += 1
			if card_container:
				card_container.hold_card(self)

# Override state exit to add card-specific logic
func _exit_state(state: DraggableState) -> void:
	match state:
		DraggableState.HOVERING:
			hovering_card_count -= 1
		DraggableState.HOLDING:
			holding_card_count -= 1
	
	super._exit_state(state)

## Legacy compatibility method for holding state.
## @deprecated Use state machine transitions instead
func set_holding() -> void:
	if card_container:
		card_container.hold_card(self)


## Returns a string representation of this card.
func get_string() -> String:
	return card_name


## Checks if this card can start hovering based on global card state.
## Prevents multiple cards from hovering simultaneously.
func _can_start_hovering() -> bool:
	return hovering_card_count == 0 and holding_card_count == 0


## Handles mouse press events with container notification.
func _handle_mouse_pressed() -> void:
	card_container.on_card_pressed(self)
	super._handle_mouse_pressed()


## Handles mouse release events and releases held cards.
func _handle_mouse_released() -> void:
	super._handle_mouse_released()
	if card_container:
		card_container.release_holding_cards()
