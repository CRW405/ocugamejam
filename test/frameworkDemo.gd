extends Control

const EnemyFactoryScript = preload("res://entities/enemy/EnemyFactory.gd")

@onready var url_input: LineEdit = $MainHBox/LeftPane/UrlBar/UrlInput
@onready var scrape_button: Button = $MainHBox/LeftPane/UrlBar/ScrapeButton
@onready var sample_button: Button = $MainHBox/LeftPane/UrlBar/SampleButton
@onready var diff_input: SpinBox = $MainHBox/LeftPane/ControlsBar/DiffInput
@onready var build_button: Button = $MainHBox/LeftPane/ControlsBar/BuildButton
@onready var deal_button: Button = $MainHBox/LeftPane/ControlsBar/DealButton
@onready var reset_button: Button = $MainHBox/LeftPane/ControlsBar/ResetButton
@onready var status_label: Label = $MainHBox/LeftPane/StatusLabel
@onready var enemy_summary: RichTextLabel = $MainHBox/LeftPane/SummaryPanel/EnemySummary
@onready var card_details: RichTextLabel = $MainHBox/LeftPane/SummaryPanel/CardDetails

@onready var card_manager = $MainHBox/BoardPane/CardManager
@onready var draw_pile = $MainHBox/BoardPane/CardManager/DrawPile
@onready var table_pile = $MainHBox/BoardPane/CardManager/TablePile
@onready var discard_pile = $MainHBox/BoardPane/CardManager/DiscardPile
@onready var player_hand = $MainHBox/BoardPane/CardManager/PlayerHand

var current_scrape_data: Dictionary = {}
var current_url: String = ""

const SAMPLE_URL := "https://sample.webbox.local"
const SAMPLE_SCRAPE := {
	"html": {
		"file_size": 24761,
		"title": "Web Box Starter Arena",
		"links": [
			"https://example.com",
			"https://godotengine.org",
			"https://github.com"
		]
	},
	"css": [
		{"name": "main.css", "size": 3240, "url": "https://sample.webbox.local/main.css"},
		{"name": "theme.css", "size": 1560, "url": "https://sample.webbox.local/theme.css"}
	],
	"js": [
		{"name": "app.js", "size": 5090, "url": "https://sample.webbox.local/app.js"}
	],
	"images": [
		{"name": "hero.png", "size": 15400, "url": "https://picsum.photos/300/200"}
	],
	"fragments": {
		"divs": [
			"<div class='hero'>WELCOME TO WEB BOX</div>",
			"<div class='cta'>SCAN. BATTLE. DRAFT.</div>"
		],
		"ps": [
			"<p>Prototype data from real websites becomes cards.</p>"
		],
		"lists": [
			"<ul><li>Fight</li><li>Win</li><li>Draft</li></ul>"
		]
	}
}


func _ready() -> void:
	scrape_button.pressed.connect(_on_scrape_pressed)
	sample_button.pressed.connect(_on_sample_pressed)
	build_button.pressed.connect(_on_build_pressed)
	deal_button.pressed.connect(_on_deal_pressed)
	reset_button.pressed.connect(_on_reset_pressed)
	_on_sample_pressed()


func _on_sample_pressed() -> void:
	current_scrape_data = SAMPLE_SCRAPE.duplicate(true)
	current_url = SAMPLE_URL
	url_input.text = SAMPLE_URL
	_build_current_encounter()


func _on_scrape_pressed() -> void:
	var url = url_input.text.strip_edges()
	if url == "":
		_set_status("Enter a URL before scraping.")
		return
	_set_status("Scraping %s ..." % url)
	_scrape_url.call_deferred(url)


func _scrape_url(url: String) -> void:
	var output: Array = []
	var script_path = ProjectSettings.globalize_path("res://scraper/scraper.py")
	var exit_code = OS.execute("python", [script_path, url], output, true, false)

	var raw_output = ""
	for line in output:
		raw_output += str(line)
	raw_output = raw_output.strip_edges()

	if raw_output == "":
		_set_status("Scraper returned no data.")
		return

	var parsed = JSON.parse_string(raw_output)
	if parsed == null or not (parsed is Dictionary):
		_set_status("Scraper output is not valid JSON.")
		return

	var data: Dictionary = parsed
	if data.has("error"):
		_set_status("Scraper error: %s" % str(data.get("error")))
		return

	current_scrape_data = data
	current_url = url
	_build_current_encounter()
	if exit_code != 0:
		_set_status("Encounter built (scraper exit code %d)." % exit_code)


func _on_build_pressed() -> void:
	if current_scrape_data.is_empty():
		_set_status("No scrape data loaded yet.")
		return
	_build_current_encounter()


func _on_deal_pressed() -> void:
	_deal_from_draw_pile(1)


func _on_reset_pressed() -> void:
	_clear_framework_containers()
	enemy_summary.text = "Load sample or scrape a URL, then click [b]Build Encounter[/b]."
	card_details.text = "Click a card to inspect mapped metadata (type, power, health, source, content)."
	_set_status("Board reset.")


func _build_current_encounter() -> void:
	var encounter_payload = current_scrape_data.duplicate(true)
	encounter_payload["url"] = current_url
	encounter_payload["source"] = current_url

	var enemy = EnemyFactoryScript.new_enemy(encounter_payload, int(diff_input.value))
	if enemy == null:
		_set_status("Enemy generation failed.")
		return

	var framework_cards = _map_enemy_to_framework_cards(enemy)
	_load_cards_into_draw_pile(framework_cards)
	_update_enemy_summary(enemy, framework_cards.size())
	_deal_from_draw_pile(5)


func _map_enemy_to_framework_cards(enemy) -> Array:
	var cards: Array = []
	cards.append({
		"id": "site_core",
		"title": enemy.title if enemy.title != "" else "Site Core",
		"type": "html",
		"size": enemy.html_size,
		"power": enemy.power,
		"health": enemy.health,
		"source": enemy.source,
		"content": "Enemy core card generated from site-level stats."
	})

	for i in range(enemy.cards.size()):
		var source_card = enemy.cards[i]
		if typeof(source_card) != TYPE_OBJECT:
			continue
		var framework_type = _legacy_type_to_string(int(source_card.type)).to_lower()
		cards.append({
			"id": "web_%d" % i,
			"title": source_card.title if source_card.title != "" else "Card %d" % (i + 1),
			"type": framework_type,
			"size": source_card.size,
			"power": source_card.power,
			"health": source_card.health,
			"source": source_card.source,
			"content": source_card.content
		})
	return cards


func _load_cards_into_draw_pile(card_defs: Array) -> void:
	_clear_framework_containers()
	var factory = card_manager.card_factory
	if factory == null:
		_set_status("Card manager factory is not ready.")
		return

	factory.set_card_catalog(card_defs)
	for card_data in card_defs:
		var card_id = str(card_data.get("id", ""))
		if card_id == "":
			continue
		var card = factory.create_card(card_id, draw_pile)
		if card != null:
			card.gui_input.connect(_on_framework_card_gui_input.bind(card))

	draw_pile.shuffle()
	_set_status("Loaded %d cards into draw pile. Drag cards between zones to test flow." % card_defs.size())


func _clear_framework_containers() -> void:
	draw_pile.clear_cards()
	table_pile.clear_cards()
	discard_pile.clear_cards()
	player_hand.clear_cards()


func _deal_from_draw_pile(card_count: int) -> void:
	var cards = draw_pile.get_top_cards(card_count)
	if cards.is_empty():
		return
	player_hand.move_cards(cards, -1, false)


func _update_enemy_summary(enemy, card_count: int) -> void:
	var links_preview = "None"
	if not enemy.links.is_empty():
		var links = enemy.links.slice(0, min(enemy.links.size(), 5))
		links_preview = "\n- " + "\n- ".join(_to_string_array(links))

	enemy_summary.text = (
		"[b]Encounter Source[/b]\n%s\n\n" % enemy.source
		+ "[b]Enemy[/b] %s  |  [b]Power[/b] %d  |  [b]Health[/b] %d\n" % [enemy.title, enemy.power, enemy.health]
		+ "[b]HTML[/b] %d  [b]CSS[/b] %d  [b]JS[/b] %d\n" % [enemy.html_size, enemy.css_size, enemy.js_size]
		+ "[b]Generated Framework Cards[/b] %d\n\n" % card_count
		+ "[b]Next Encounter Link Choices[/b] (%d): %s" % [enemy.links.size(), links_preview]
	)


func _on_framework_card_gui_input(event: InputEvent, framework_card) -> void:
	if not (event is InputEventMouseButton):
		return
	var mouse_event := event as InputEventMouseButton
	if mouse_event.button_index != MOUSE_BUTTON_LEFT or not mouse_event.is_pressed():
		return

	var info: Dictionary = framework_card.card_info
	card_details.text = (
		"[b]%s[/b]\nType: %s\nPower: %d\nHealth: %d\nSize: %d\nSource: %s\n\n%s" % [
			str(info.get("title", "Untitled")),
			str(info.get("type", "html")).to_upper(),
			int(info.get("power", 0)),
			int(info.get("health", 0)),
			int(info.get("size", 0)),
			str(info.get("source", "")),
			_truncate(str(info.get("content", "")), 280)
		]
	)


func _set_status(message: String) -> void:
	status_label.text = "Status: %s" % message


func _to_string_array(values: Array) -> Array:
	var result: Array = []
	for value in values:
		result.append(str(value))
	return result


func _truncate(text: String, limit: int) -> String:
	if text.length() <= limit:
		return text
	return text.substr(0, limit) + "..."


func _legacy_type_to_string(card_type: int) -> String:
	match card_type:
		0:
			return "HTML"
		1:
			return "CSS"
		2:
			return "JS"
		3:
			return "IMAGE"
		4:
			return "P"
		5:
			return "DIV"
		6:
			return "SPAN"
		7:
			return "LIST"
		_:
			return "HTML"
