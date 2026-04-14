extends Control

@onready var title_label: Label = $MainVBox/FormHBox/CardBox/TitleLabel
@onready var content_label: RichTextLabel = $MainVBox/FormHBox/CardBox/ContentScroll/ContentVBox/ContentLabel
@onready var image_preview_label: Label = $MainVBox/FormHBox/CardBox/ContentScroll/ContentVBox/ImagePreviewLabel
@onready var image_preview: TextureRect = $MainVBox/FormHBox/CardBox/ContentScroll/ContentVBox/ImagePreview
@onready var image_request: HTTPRequest = $ImageRequest
@onready var next_button: Button = $MainVBox/FormHBox/EnemyBox/NavBar/NextButton
@onready var prev_button: Button = $MainVBox/FormHBox/EnemyBox/NavBar/PrevButton
@onready var category_label: Label = $MainVBox/FormHBox/CardBox/CategoryLabel
@onready var create_card_button: Button = $MainVBox/FormHBox/CardBox/CreateCardButton
@onready var create_enemy_button: Button = $MainVBox/FormHBox/EnemyBox/CreateEnemyButton
@onready var scrape_enemy_button: Button = $MainVBox/FormHBox/EnemyBox/ScrapeEnemyButton

@onready var card_title_input: LineEdit = $MainVBox/FormHBox/CardBox/CardTitleInput
@onready var card_type_select: OptionButton = $MainVBox/FormHBox/CardBox/CardTypeSelect
@onready var card_size_input: SpinBox = $MainVBox/FormHBox/CardBox/CardSizeInput
@onready var card_parent_mod_input: SpinBox = $MainVBox/FormHBox/CardBox/CardParentModInput
@onready var card_source_input: LineEdit = $MainVBox/FormHBox/CardBox/CardSourceInput
@onready var card_content_input: TextEdit = $MainVBox/FormHBox/CardBox/CardContentInput

@onready var enemy_scrape_url_input: LineEdit = $MainVBox/FormHBox/EnemyBox/EnemyScrapeUrlInput
@onready var enemy_title_input: LineEdit = $MainVBox/FormHBox/EnemyBox/EnemyTitleInput
@onready var enemy_source_input: LineEdit = $MainVBox/FormHBox/EnemyBox/EnemySourceInput
@onready var enemy_html_size_input: SpinBox = $MainVBox/FormHBox/EnemyBox/EnemyHtmlSizeInput
@onready var enemy_css_size_input: SpinBox = $MainVBox/FormHBox/EnemyBox/EnemyCssSizeInput
@onready var enemy_js_size_input: SpinBox = $MainVBox/FormHBox/EnemyBox/EnemyJsSizeInput
@onready var enemy_diff_mod_input: SpinBox = $MainVBox/FormHBox/EnemyBox/EnemyDiffModInput
@onready var enemy_links_input: LineEdit = $MainVBox/FormHBox/EnemyBox/EnemyLinksInput
@onready var enemy_fragments_input: TextEdit = $MainVBox/FormHBox/EnemyBox/EnemyFragmentsInput

var pages: Array = []
var cur_page: int = 0
var pending_image_url: String = ""
var active_image_url: String = ""

const CARD_TYPES := ["html", "css", "js", "image", "p", "div", "span", "list"]

func _ready():
	_populate_card_type_options()
	image_request.request_completed.connect(_on_image_request_completed)
	create_card_button.pressed.connect(_on_create_card_pressed)
	create_enemy_button.pressed.connect(_on_create_enemy_pressed)
	scrape_enemy_button.pressed.connect(_on_scrape_enemy_pressed)
	next_button.pressed.connect(_on_next_pressed)
	prev_button.pressed.connect(_on_prev_pressed)
	refresh_ui()

func _populate_card_type_options():
	card_type_select.clear()
	for card_type in CARD_TYPES:
		card_type_select.add_item(card_type)
	if card_type_select.item_count > 0:
		card_type_select.select(0)

func _on_create_card_pressed():
	var card_data = {
		"title": card_title_input.text.strip_edges(),
		"content": card_content_input.text,
		"size": int(card_size_input.value),
		"type": card_type_select.get_item_text(card_type_select.selected),
		"source": card_source_input.text.strip_edges()
	}
	var card = CardFactory.new_card(card_data, int(card_parent_mod_input.value))
	_append_card_page(card)

func _on_create_enemy_pressed():
	var source = enemy_source_input.text.strip_edges()
	var enemy_data = {
		"title": enemy_title_input.text.strip_edges(),
		"source": source,
		"html_size": int(enemy_html_size_input.value),
		"css_size": int(enemy_css_size_input.value),
		"js_size": int(enemy_js_size_input.value),
		"links": _parse_links(enemy_links_input.text),
		"fragments": _parse_fragments(enemy_fragments_input.text, source)
	}
	var enemy = EnemyFactory.new_enemy(enemy_data, int(enemy_diff_mod_input.value))
	_append_enemy_and_cards(enemy)

func _on_scrape_enemy_pressed():
	var url = enemy_scrape_url_input.text.strip_edges()
	if url == "":
		content_label.text = "Enter a URL before scraping."
		return

	category_label.text = "[ SCRAPER ]"
	title_label.text = "Scanning %s" % url
	content_label.text = "Fetching website data..."
	_scrape_enemy_from_url.call_deferred(url)

func _scrape_enemy_from_url(url: String):
	var output: Array = []
	var script_path = ProjectSettings.globalize_path("res://scraper/scraper.py")
	var exit_code = OS.execute("python", [script_path, url], output, true, false)

	var raw_output = ""
	for line in output:
		raw_output += str(line)
	raw_output = raw_output.strip_edges()

	if raw_output == "":
		content_label.text = "Scraper returned no data."
		return

	var parsed = JSON.parse_string(raw_output)
	if parsed == null or not (parsed is Dictionary):
		content_label.text = "Invalid scraper output."
		return

	var scraped_data: Dictionary = parsed
	if scraped_data.has("error"):
		content_label.text = "Scraper error: %s" % str(scraped_data["error"])
		return

	scraped_data["url"] = url
	_populate_enemy_fields_from_scrape(scraped_data, url)

	var enemy = EnemyFactory.new_enemy(scraped_data, int(enemy_diff_mod_input.value))
	_append_enemy_and_cards(enemy)

	if exit_code != 0:
		content_label.append_text("\n\nWarning: scraper exited with code %d." % exit_code)

func _populate_enemy_fields_from_scrape(scraped_data: Dictionary, source_url: String):
	var html_data: Dictionary = scraped_data.get("html", {})
	enemy_title_input.text = str(html_data.get("title", "Unknown Enemy"))
	enemy_source_input.text = source_url
	enemy_html_size_input.value = int(html_data.get("file_size", 0))
	enemy_css_size_input.value = _sum_resource_size(scraped_data.get("css", []))
	enemy_js_size_input.value = _sum_resource_size(scraped_data.get("js", []))
	enemy_links_input.text = ", ".join(_to_string_array(html_data.get("links", [])))
	enemy_fragments_input.text = _fragments_to_manual_text(scraped_data.get("fragments", {}))

func _sum_resource_size(resources: Variant) -> int:
	var total = 0
	if resources is Array:
		for resource in resources:
			if resource is Dictionary:
				total += int(resource.get("size", 0))
	return total

func _fragments_to_manual_text(fragment_groups: Variant) -> String:
	if not (fragment_groups is Dictionary):
		return ""

	var lines: Array = []
	var mapping = {
		"divs": "div",
		"ps": "p",
		"lists": "list"
	}
	for raw_key in fragment_groups.keys():
		var key = str(raw_key)
		var fragment_type = str(mapping.get(key, key))
		var fragments = fragment_groups[raw_key]
		if fragments is Array:
			for fragment in fragments:
				lines.append("%s|%s" % [fragment_type, str(fragment)])
	return "\n".join(lines)

func _parse_links(raw_links: String) -> Array:
	var links: Array = []
	for raw_link in raw_links.split(","):
		var link = raw_link.strip_edges()
		if link != "":
			links.append(link)
	return links

func _parse_fragments(raw_fragments: String, source: String) -> Array:
	var fragments: Array = []
	for raw_line in raw_fragments.split("\n"):
		var line = raw_line.strip_edges()
		if line == "":
			continue

		var fragment_type = "div"
		var content = line
		if line.contains("|"):
			var pieces = line.split("|", false, 1)
			if pieces.size() == 2:
				fragment_type = pieces[0].strip_edges().to_lower()
				content = pieces[1].strip_edges()

		fragments.append({
			"title": "%s Fragment" % fragment_type.to_upper(),
			"content": content,
			"size": content.length(),
			"type": fragment_type,
			"source": source
		})
	return fragments

func _append_enemy_and_cards(enemy: Enemy):
	if enemy == null:
		content_label.text = "Failed to create enemy."
		return

	var enemy_page_index = pages.size()
	_append_page("ENEMY", enemy.title, _format_enemy(enemy), false)
	for card in enemy.cards:
		if card is Card:
			_append_card_page(card, false)

	cur_page = enemy_page_index
	refresh_ui()

func _append_card_page(card: Card, refresh: bool = true):
	if card == null:
		return

	var image_url = ""
	if card.type == Card.Type.IMAGE:
		image_url = _extract_image_url(card)

	var stats_summary = _card_stats_summary(card)
	_append_page(
		"CARD",
		card.title,
		_format_card(card),
		refresh,
		{
			"image_url": image_url,
			"stats_summary": stats_summary
		}
	)

func _extract_image_url(card: Card) -> String:
	var content = card.content.strip_edges()
	if content.begins_with("http://") or content.begins_with("https://"):
		return content

	var source = card.source.strip_edges()
	if source.begins_with("http://") or source.begins_with("https://"):
		return source
	return ""

func _card_stats_summary(card: Card) -> String:
	return "Power %d | Health %d | Size %d" % [card.power, card.health, card.size]

func _format_card(card: Card) -> String:
	var perks_text = "None"
	if not card.perks.is_empty():
		perks_text = ", ".join(_to_string_array(card.perks))
	return "Type: %s\nSize: %d\nPower: %d\nHealth: %d\nSource: %s\nPerks: %s\n\nContent:\n%s" % [
		Card.type_to_string(card.type),
		card.size,
		card.power,
		card.health,
		card.source,
		perks_text,
		card.content
	]

func _format_enemy(enemy: Enemy) -> String:
	var links_text = "None"
	if not enemy.links.is_empty():
		links_text = "\n- " + "\n- ".join(_to_string_array(enemy.links))

	var card_lines: Array = []
	for card in enemy.cards:
		if card is Card:
			card_lines.append("%s (%s) P:%d H:%d" % [
				card.title,
				Card.type_to_string(card.type),
				card.power,
				card.health
			])

	var cards_text = "None"
	if not card_lines.is_empty():
		cards_text = "\n- " + "\n- ".join(card_lines)

	return "HTML Size: %d\nCSS Size: %d\nJS Size: %d\nDifficulty Mod: %d\nPower: %d\nHealth: %d\nSource: %s\nLinks (%d): %s\nGenerated Cards (%d): %s" % [
		enemy.html_size,
		enemy.css_size,
		enemy.js_size,
		enemy.diff_mod,
		enemy.power,
		enemy.health,
		enemy.source,
		enemy.links.size(),
		links_text,
		enemy.cards.size(),
		cards_text
	]

func _to_string_array(values: Array) -> Array:
	var result: Array = []
	for value in values:
		result.append(str(value))
	return result

func _append_page(category: String, page_title: String, page_content: String, refresh: bool = true, meta: Dictionary = {}):
	pages.append({
		"cat": category,
		"title": page_title if page_title != "" else "Untitled",
		"content": page_content,
		"meta": meta.duplicate()
	})
	cur_page = pages.size() - 1
	if refresh:
		refresh_ui()

func _on_next_pressed():
	if pages.is_empty():
		return
	cur_page = (cur_page + 1) % pages.size()
	refresh_ui()

func _on_prev_pressed():
	if pages.is_empty():
		return
	cur_page = posmod(cur_page - 1, pages.size())
	refresh_ui()

func refresh_ui():
	if pages.is_empty():
		category_label.text = "[ NO OBJECTS ]"
		title_label.text = "Create a card or scrape a real URL for enemy/card data."
		content_label.text = "Use a real URL in Enemy Creator and click SCRAPE URL."
		_hide_image_preview()
		return

	var page = pages[cur_page]
	category_label.text = "[ %s ] (%d/%d)" % [page.cat, cur_page + 1, pages.size()]
	title_label.text = str(page.title)
	content_label.clear()
	content_label.append_text(str(page.content))
	_update_image_preview(page)

func _update_image_preview(page: Dictionary):
	var meta: Dictionary = page.get("meta", {})
	var image_url = str(meta.get("image_url", "")).strip_edges()
	var stats_summary = str(meta.get("stats_summary", "")).strip_edges()
	if image_url == "":
		_hide_image_preview()
		return

	image_preview_label.visible = true
	image_preview_label.text = "Image Preview: %s\nStats: %s" % [image_url, stats_summary]
	if active_image_url == image_url and image_preview.texture != null:
		image_preview.visible = true
		return

	if image_request.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		image_request.cancel_request()

	image_preview.texture = null
	image_preview.visible = false
	pending_image_url = image_url
	active_image_url = ""
	var request_error = image_request.request(image_url)
	if request_error != OK:
		image_preview.visible = false
		image_preview_label.text = "Image preview unavailable (%s).\nStats: %s" % [error_string(request_error), stats_summary]
		pending_image_url = ""

func _hide_image_preview():
	if image_request.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		image_request.cancel_request()
	pending_image_url = ""
	active_image_url = ""
	image_preview.texture = null
	image_preview.visible = false
	image_preview_label.visible = false

func _on_image_request_completed(result: int, response_code: int, headers: PackedStringArray, body: PackedByteArray):
	if pending_image_url == "":
		return

	var current_url = pending_image_url
	pending_image_url = ""
	var stats_summary = _current_page_stats_summary()

	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		image_preview.visible = false
		image_preview_label.text = "Image preview failed (HTTP %d).\nStats: %s" % [response_code, stats_summary]
		image_preview.texture = null
		return

	var image = Image.new()
	var load_error = _load_image_from_body(image, headers, body)
	if load_error != OK:
		image_preview.visible = false
		image_preview_label.text = "Image preview decode failed (%s).\nStats: %s" % [error_string(load_error), stats_summary]
		image_preview.texture = null
		return

	image_preview.texture = ImageTexture.create_from_image(image)
	image_preview.visible = true
	image_preview_label.text = "Image Preview: %s\nStats: %s" % [current_url, stats_summary]
	active_image_url = current_url

func _current_page_stats_summary() -> String:
	if pages.is_empty() or cur_page < 0 or cur_page >= pages.size():
		return "Unavailable"
	var meta: Dictionary = pages[cur_page].get("meta", {})
	return str(meta.get("stats_summary", "Unavailable"))

func _load_image_from_body(image: Image, headers: PackedStringArray, body: PackedByteArray) -> int:
	var content_type = _get_header_value(headers, "content-type").to_lower()
	var attempts: Array = []
	if content_type.contains("png"):
		attempts = ["png", "jpg", "webp"]
	elif content_type.contains("jpeg") or content_type.contains("jpg"):
		attempts = ["jpg", "png", "webp"]
	elif content_type.contains("webp"):
		attempts = ["webp", "png", "jpg"]
	else:
		attempts = ["png", "jpg", "webp"]

	for attempt in attempts:
		var err = _decode_image(image, body, attempt)
		if err == OK:
			return OK
	return ERR_FILE_UNRECOGNIZED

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

func _get_header_value(headers: PackedStringArray, header_name: String) -> String:
	var needle = header_name.to_lower() + ":"
	for header in headers:
		var header_text = str(header)
		if header_text.to_lower().begins_with(needle):
			return header_text.substr(needle.length()).strip_edges()
	return ""
