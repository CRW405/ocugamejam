extends Control

const EnemyFactoryScript = preload("res://entities/enemy/EnemyFactory.gd")
const CardFactoryScript = preload("res://entities/card/CardFactory.gd")
const EntityCardScript = preload("res://entities/card/Card.gd")
const FrameworkCardScript = preload("res://card-framework/card.gd")
const PlayerScript = preload("res://entities/player/Player.gd")

signal battle_won(next_choices: Array, source_url: String, difficulty: int)
signal battle_lost(source_url: String, difficulty: int)
signal battle_start_finished(success: bool, source_url: String, message: String)

@export var background_texture: Texture2D
@export var battle_diff: int = 1
@export var base_card_scene: PackedScene
@export var auto_start_sample_battle: bool = true

@onready var background_rect: TextureRect = $Background
@onready var ui_root: Control = $UI
@onready var enemy_status_label: Label = $UI/EnemyStatus
@onready var run_timer_label: Label = $UI/RunTimer
@onready var run_progress_label: Label = $UI/RunProgress
@onready var instructions_label: Label = $UI/Instructions
@onready var sacrifice_zone: Control = $UI/SacrificeZone
@onready var sacrifice_flash: ColorRect = $UI/SacrificeFlash
@onready var player_status_label: Label = $UI/PlayerStatus
@onready var combat_log: RichTextLabel = $UI/CombatLog/LogMargin/LogText

@onready var card_manager = $CardManager
@onready var enemy_hand = $CardManager/EnemyHand
@onready var player_hand = $CardManager/PlayerHand

var current_encounter_data: Dictionary = {}
var fragment_card_pool: Array = []
var current_enemy_links: Array = []
var current_enemy_reward_pool: Array = []
var pending_reward_choices: Array = []
var pending_shop_choices: Array = []
var player_deck_templates: Array = []
var dynamic_card_index: int = 0
var encounter_resolved: bool = false
var _target_run_level: int = 1
var _target_run_xp: int = 0
var _target_xp_to_next: int = 1700
var _target_run_total_xp: int = 0
var _target_run_points: int = 0
var _display_run_level: int = 1
var _display_run_total_xp: int = 0
var _display_run_points: int = 0
var _display_run_elapsed_centiseconds: int = -1
var _run_progress_initialized: bool = false
var _deck_uid_counter: int = 0
var _base_background_position: Vector2 = Vector2.ZERO
var _base_ui_position: Vector2 = Vector2.ZERO
var _active_screen_offset: Vector2 = Vector2.ZERO
var _shake_time_remaining: float = 0.0
var _shake_duration: float = 0.0
var _shake_strength: float = 0.0
var _sacrifice_flash_tween: Tween
var _scrape_thread: Thread
var _scrape_in_progress: bool = false
var _scrape_requested_url: String = ""

const NEXT_LINK_FALLBACK := [
	"https://example.com",
	"https://godotengine.org",
	"https://github.com"
]
const LEVEL_POWER_BONUS_EVERY := 2
const LEVEL_HEALTH_BONUS_EVERY := 1
const LEVEL_FINISHER_HEAL_EVERY := 4
const BASE_FINISHER_HEAL := 1
const LETHAL_COUNTER_DAMAGE_SCALE := 0.75
const LETHAL_COUNTER_DAMAGE_LEVEL_STEP := 0.02
const LETHAL_COUNTER_DAMAGE_SCALE_MIN := 0.55
const SACRIFICE_BASE_POINTS := 520
const SACRIFICE_POINTS_PER_DIFF := 120
const SACRIFICE_BASE_XP := 160
const SACRIFICE_XP_PER_DIFF := 45
const SACRIFICE_POINTS_PER_STAT := 150
const SACRIFICE_XP_PER_STAT := 28
const SACRIFICE_JS_BONUS_LEVELS := 2
const SACRIFICE_JS_EXTRA_XP := 260
const SACRIFICE_JS_EXTRA_XP_PER_STAT := 60
const SACRIFICE_STAT_BOON_BASE := 1
const SACRIFICE_FLASH_ALPHA := 0.95
const SACRIFICE_FLASH_DURATION := 2.0
const CARD_RECOIL_DISTANCE := 18.0
const CARD_RECOIL_DURATION := 0.14
const ATTACK_SHAKE_BASE_STRENGTH := 8.0
const ATTACK_SHAKE_PER_DAMAGE := 0.8
const ATTACK_SHAKE_DURATION := 0.20
const CARD_LOSS_SHAKE_STRENGTH := 30.0
const CARD_LOSS_SHAKE_DURATION := 0.45
const ENABLE_SCREEN_SHAKE := true
const ENABLE_CARD_RECOIL := false

const SAMPLE_ENCOUNTER := {
	"url": "https://battle.webbox.local",
	"html": {
		"file_size": 24500,
		"title": "Web Box Boss Page",
		"links": [
			"https://example.com",
			"https://godotengine.org"
		]
	},
	"css": [
		{"name": "main.css", "size": 1800, "url": "https://battle.webbox.local/main.css"},
		{"name": "ui.css", "size": 1200, "url": "https://battle.webbox.local/ui.css"}
	],
	"js": [
		{"name": "runtime.js", "size": 4200, "url": "https://battle.webbox.local/runtime.js"}
	],
	"images": [
		{"name": "hero.jpg", "size": 14000, "url": "https://picsum.photos/320/180"}
	],
	"fragments": {
		"divs": [
			"<div class='banner'>BOSS NODE</div>",
			"<div class='panel'>Challenge Mode</div>"
		],
		"ps": [
			"<p>Drag your cards onto enemies to attack.</p>"
		],
		"lists": [
			"<ul><li>Scan</li><li>Fight</li><li>Advance</li></ul>"
		]
	}
}


func _ready() -> void:
	_ensure_fullscreen_layout()
	var viewport = get_viewport()
	if viewport != null and not viewport.size_changed.is_connected(_on_viewport_size_changed):
		viewport.size_changed.connect(_on_viewport_size_changed)
	_apply_background()
	_apply_factory_overrides()
	_base_background_position = background_rect.position
	_base_ui_position = ui_root.position
	_hide_sacrifice_flash()
	set_process(true)
	_refresh_run_timer(true)
	_refresh_run_progress(true)
	if auto_start_sample_battle:
		start_sample_battle()


func _exit_tree() -> void:
	_wait_for_scrape_thread()


func _process(delta: float) -> void:
	_poll_async_scrape_start()
	_update_screen_shake(delta)
	_refresh_run_timer()
	if run_progress_label == null or not _run_progress_initialized:
		return

	var changed = false
	if _display_run_points != _target_run_points:
		_display_run_points = _tick_progress_value(_display_run_points, _target_run_points, delta)
		changed = true
	if _display_run_total_xp != _target_run_total_xp:
		_display_run_total_xp = _tick_progress_value(_display_run_total_xp, _target_run_total_xp, delta)
		changed = true
	if _display_run_level != _target_run_level:
		_display_run_level = _target_run_level
		changed = true

	if changed:
		_render_run_progress_label()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if instructions_label == null:
		return
	instructions_label.visible = not instructions_label.visible
	accept_event()


func _on_viewport_size_changed() -> void:
	_ensure_fullscreen_layout()


func _ensure_fullscreen_layout() -> void:
	var viewport_size = get_viewport_rect().size
	anchor_left = 0.0
	anchor_top = 0.0
	anchor_right = 0.0
	anchor_bottom = 0.0
	offset_left = 0.0
	offset_top = 0.0
	size = viewport_size


func _apply_background() -> void:
	if background_texture != null:
		background_rect.texture = background_texture


func _apply_factory_overrides() -> void:
	if card_manager.card_factory == null:
		return
	if base_card_scene != null and card_manager.card_factory.has_method("set"):
		card_manager.card_factory.default_card_scene = base_card_scene


func set_battle_difficulty(new_difficulty: int) -> void:
	battle_diff = maxi(1, new_difficulty)


func reset_player_deck() -> void:
	_deck_uid_counter = 0
	player_deck_templates = _build_default_player_deck_templates()
	pending_reward_choices.clear()
	pending_shop_choices.clear()


func get_pending_reward_choices() -> Array:
	return pending_reward_choices.duplicate(true)


func get_pending_shop_choices() -> Array:
	return pending_shop_choices.duplicate(true)


func claim_reward_choice(choice_index: int) -> Dictionary:
	if choice_index < 0 or choice_index >= pending_reward_choices.size():
		return {}
	_ensure_deck_template_identities()
	var selected = _ensure_template_deck_uid(_normalize_card_template(pending_reward_choices[choice_index]))
	player_deck_templates.append(selected)
	pending_reward_choices.clear()
	pending_shop_choices.clear()
	_log("[color=green]Reward card added to deck:[/color] %s" % str(selected.get("title", "Card")))
	return selected.duplicate(true)


func get_player_deck_size() -> int:
	return player_deck_templates.size()


func roll_shop_choices(choice_count: int = 3) -> Array:
	pending_shop_choices.clear()
	if player_deck_templates.is_empty():
		return []

	var candidate_offers: Array = []
	for i in range(player_deck_templates.size()):
		var template = _normalize_card_template(player_deck_templates[i])
		candidate_offers.append(_build_shop_offer(template, i))

	if candidate_offers.is_empty():
		return []

	candidate_offers.shuffle()
	var selected_count = mini(maxi(1, choice_count), candidate_offers.size())
	for i in range(selected_count):
		pending_shop_choices.append(candidate_offers[i])
	return pending_shop_choices.duplicate(true)


func purchase_shop_choice(choice_index: int) -> Dictionary:
	if choice_index < 0 or choice_index >= pending_shop_choices.size():
		return {"success": false, "message": "Invalid shop option."}

	var offer_variant = pending_shop_choices[choice_index]
	if typeof(offer_variant) != TYPE_DICTIONARY:
		return {"success": false, "message": "Shop option is invalid."}
	var offer: Dictionary = offer_variant

	var deck_index = int(offer.get("deck_index", -1))
	if deck_index < 0 or deck_index >= player_deck_templates.size():
		return {"success": false, "message": "Card is no longer available."}

	var game_manager = _get_game_manager()
	if game_manager == null:
		return {"success": false, "message": "Game manager is not available."}

	var cost = maxi(0, int(offer.get("cost", 0)))
	var spent = false
	if game_manager.has_method("spend_points"):
		spent = bool(game_manager.call("spend_points", cost))
	else:
		var run_points = int(game_manager.get("run_points"))
		if run_points >= cost:
			game_manager.set("run_points", run_points - cost)
			spent = true
	if not spent:
		return {"success": false, "message": "Not enough points for that upgrade."}

	var template = _normalize_card_template(player_deck_templates[deck_index])
	template = _ensure_template_deck_uid(template)
	var power_gain = maxi(0, int(offer.get("power_gain", 0)))
	var health_gain = maxi(0, int(offer.get("health_gain", 0)))
	template["power"] = maxi(1, int(template.get("power", 1)) + power_gain)
	template["health"] = maxi(1, int(template.get("health", 1)) + health_gain)
	player_deck_templates[deck_index] = template
	pending_shop_choices.clear()
	_refresh_run_progress()

	_log("[color=violet]Shop upgrade:[/color] %s +%d Power +%d Health (Cost %s points)." % [
		str(template.get("title", "Card")),
		power_gain,
		health_gain,
		_format_int(cost)
	])

	return {
		"success": true,
		"title": str(template.get("title", "Card")),
		"power_gain": power_gain,
		"health_gain": health_gain,
		"cost": cost,
		"power": int(template.get("power", 1)),
		"health": int(template.get("health", 1)),
		"points_left": maxi(0, int(game_manager.get("run_points")))
	}


func start_sample_battle() -> bool:
	return start_battle_from_payload(SAMPLE_ENCOUNTER, str(SAMPLE_ENCOUNTER.get("url", "")))


func start_battle_from_url(url: String) -> bool:
	var target_url = url.strip_edges()
	if target_url == "":
		_log("[color=red]Enter a URL before starting a battle.[/color]")
		return false

	var scraped_data = _scrape_url_data(target_url)
	if scraped_data.is_empty():
		return false
	var scraped_source = str(scraped_data.get("url", target_url)).strip_edges()
	if scraped_source == "":
		scraped_source = target_url
	return start_battle_from_payload(scraped_data, scraped_source)


func start_battle_from_url_async(url: String) -> bool:
	var target_url = url.strip_edges()
	if target_url == "":
		return false
	return _begin_async_scrape_start(target_url)


func start_battle_from_payload(payload: Dictionary, source_url: String = "") -> bool:
	if card_manager.card_factory == null:
		_log("[color=red]Card factory is not ready.[/color]")
		return false

	_clear_hands()
	combat_log.clear()
	encounter_resolved = false
	_shake_time_remaining = 0.0
	_shake_duration = 0.0
	_shake_strength = 0.0
	_apply_screen_offset(Vector2.ZERO)
	_hide_sacrifice_flash()

	var encounter_payload = payload.duplicate(true)
	var resolved_source = source_url.strip_edges()
	if resolved_source == "":
		resolved_source = str(encounter_payload.get("url", encounter_payload.get("source", "")))
	if resolved_source == "":
		resolved_source = str(SAMPLE_ENCOUNTER.get("url", ""))

	encounter_payload["url"] = resolved_source
	encounter_payload["source"] = resolved_source
	current_encounter_data = encounter_payload.duplicate(true)
	fragment_card_pool = _extract_fragment_card_pool(encounter_payload, resolved_source)
	dynamic_card_index = 0
	if player_deck_templates.is_empty():
		player_deck_templates = _build_default_player_deck_templates()
	pending_reward_choices.clear()
	pending_shop_choices.clear()

	var enemy = EnemyFactoryScript.new_enemy(encounter_payload, battle_diff)
	if enemy == null:
		_log("[color=red]Failed to build encounter from payload.[/color]")
		return false

	current_enemy_links = _sanitize_links(enemy.links)
	var enemy_defs = _build_enemy_card_defs(enemy)
	current_enemy_reward_pool = _extract_reward_pool(enemy_defs)
	var player_defs = _build_player_card_defs_from_deck()
	var all_defs = enemy_defs + player_defs

	card_manager.card_factory.set_card_catalog(all_defs)
	_spawn_cards(enemy_defs, enemy_hand, "enemy")
	_spawn_cards(player_defs, player_hand, "player")
	_refresh_status()

	_log("[b]Battle ready.[/b] Source: %s" % resolved_source)
	var run_level = _get_run_level()
	if run_level > 1:
		var level_bonus = _get_level_bonus_values(run_level)
		_log("Run level bonus active: Lv %d (+%d Power, +%d Health to player cards this battle)." % [
			run_level,
			int(level_bonus.get("power_bonus", 0)),
			int(level_bonus.get("health_bonus", 0))
		])
	_log("Drag a player card onto an enemy card to attack.")
	_log("Drag a player card onto the red sacrifice square to sacrifice it for boons.")
	_log("Player cards can still be reordered inside the player hand.")
	_log("Fragment pool available: %d" % fragment_card_pool.size())
	_refresh_run_progress()
	return true


func get_next_battle_choices(choice_count: int = 3) -> Array:
	var required = maxi(1, choice_count)
	var link_pool = _build_next_link_pool()
	if link_pool.is_empty():
		return []

	var choices: Array = []
	var shuffled_links: Array = []
	var link_index = 0
	for _i in range(required):
		if shuffled_links.is_empty() or link_index >= shuffled_links.size():
			shuffled_links = link_pool.duplicate()
			shuffled_links.shuffle()
			link_index = 0

		var target_url = str(shuffled_links[link_index])
		link_index += 1
		var next_diff = _roll_neighbor_difficulty()
		choices.append({
			"url": target_url,
			"difficulty": next_diff,
			"modifier": next_diff - battle_diff
		})
	return choices


func start_battle_from_choice(choice: Dictionary) -> bool:
	var target_url = str(choice.get("url", "")).strip_edges()
	if target_url == "":
		_log("[color=red]Cannot start next battle: missing URL.[/color]")
		return false
	var target_diff = int(choice.get("difficulty", battle_diff))
	set_battle_difficulty(target_diff)
	return start_battle_from_url(target_url)


func start_battle_from_choice_async(choice: Dictionary) -> bool:
	var target_url = str(choice.get("url", "")).strip_edges()
	if target_url == "":
		return false
	var target_diff = int(choice.get("difficulty", battle_diff))
	set_battle_difficulty(target_diff)
	return start_battle_from_url_async(target_url)


func add_random_fragment_card_to_hand(owner: String) -> bool:
	var owner_key = owner.strip_edges().to_lower()
	var target_hand = _resolve_hand_for_owner(owner_key)
	if target_hand == null:
		_log("[color=red]Unknown hand '%s'. Use 'player' or 'enemy'.[/color]" % owner)
		return false

	if fragment_card_pool.is_empty():
		_log("[color=red]No fragment cards available for this encounter.[/color]")
		return false

	if card_manager.card_factory == null:
		_log("[color=red]Card factory is not ready.[/color]")
		return false

	var selected = fragment_card_pool[randi() % fragment_card_pool.size()]
	if not (selected is Dictionary):
		_log("[color=red]Fragment pool entry is invalid.[/color]")
		return false

	var entity_card = CardFactoryScript.new_card(selected, battle_diff)
	var card_id = _next_dynamic_card_id(owner_key)
	var card_def = _entity_card_to_framework_dict(entity_card, card_id)
	if str(card_def.get("source", "")) == "":
		card_def["source"] = str(current_encounter_data.get("url", ""))

	if not _register_card_definition(card_def):
		_log("[color=red]Card factory does not support dynamic card insertion.[/color]")
		return false

	var card = card_manager.card_factory.create_card(card_id, target_hand)
	if card == null:
		_log("[color=red]Failed to create card from selected fragment.[/color]")
		return false

	_configure_spawned_card(card, owner_key)
	_refresh_status()
	_log("Added random %s fragment to %s hand: %s" % [
		str(card_def.get("type", "html")).to_upper(),
		owner_key,
		str(card_def.get("title", "Fragment"))
	])
	return true


func _scrape_url_data(url: String) -> Dictionary:
	var result = _scrape_url_data_result(url)
	if not bool(result.get("success", false)):
		var error_text = str(result.get("error", "Scraper failed for %s" % url))
		_log("[color=red]%s[/color]" % error_text)
		return {}

	var data = result.get("payload", {})
	if typeof(data) != TYPE_DICTIONARY:
		_log("[color=red]Scraper returned invalid payload for %s[/color]" % url)
		return {}
	var typed_data: Dictionary = data
	_log_scrape_result_messages(url, typed_data, int(result.get("exit_code", 0)))
	return typed_data


func _scrape_url_data_result(url: String) -> Dictionary:
	var output: Array = []
	var script_path = ProjectSettings.globalize_path("res://scraper/scraper.py")
	var exit_code = OS.execute("python", [script_path, url], output, true, false)

	var raw_output = ""
	for line in output:
		raw_output += str(line)
	raw_output = raw_output.strip_edges()

	if raw_output == "":
		return {
			"success": false,
			"error": "Scraper returned no output for %s" % url
		}

	var parsed = JSON.parse_string(raw_output)
	if parsed == null or not (parsed is Dictionary):
		return {
			"success": false,
			"error": "Scraper returned invalid JSON for %s" % url
		}

	var data: Dictionary = parsed
	if data.has("error"):
		return {
			"success": false,
			"error": "Scraper error: %s" % str(data.get("error"))
		}

	var scraped_source = str(data.get("url", url)).strip_edges()
	if scraped_source == "":
		scraped_source = url

	return {
		"success": true,
		"payload": data,
		"source_url": scraped_source,
		"exit_code": exit_code
	}


func _log_scrape_result_messages(requested_url: String, payload: Dictionary, exit_code: int) -> void:
	if bool(payload.get("fallback_used", false)):
		_log("[color=yellow]Primary scrape failed for %s. Using fallback source %s.[/color]" % [
			requested_url,
			str(payload.get("url", "unknown"))
		])
	if exit_code != 0:
		_log("[color=yellow]Scraper exited with code %d. Using returned payload.[/color]" % exit_code)


func _begin_async_scrape_start(target_url: String) -> bool:
	if _scrape_in_progress:
		return false
	_wait_for_scrape_thread()
	_scrape_requested_url = target_url
	_scrape_in_progress = true
	_scrape_thread = Thread.new()
	var start_error = _scrape_thread.start(_scrape_url_data_result.bind(target_url))
	if start_error != OK:
		_scrape_in_progress = false
		_scrape_thread = null
		return false
	return true


func _poll_async_scrape_start() -> void:
	if not _scrape_in_progress or _scrape_thread == null:
		return
	if _scrape_thread.is_alive():
		return

	var result_variant = _scrape_thread.wait_to_finish()
	_scrape_thread = null
	_scrape_in_progress = false
	var requested_url = _scrape_requested_url
	_scrape_requested_url = ""

	if typeof(result_variant) != TYPE_DICTIONARY:
		emit_signal("battle_start_finished", false, requested_url, "Scraper finished with invalid result data.")
		return
	var result: Dictionary = result_variant
	if not bool(result.get("success", false)):
		var failure_message = str(result.get("error", "Could not scrape site %s" % requested_url))
		_log("[color=red]%s[/color]" % failure_message)
		emit_signal("battle_start_finished", false, requested_url, failure_message)
		return

	var payload_variant = result.get("payload", {})
	if typeof(payload_variant) != TYPE_DICTIONARY:
		emit_signal("battle_start_finished", false, requested_url, "Scraper returned invalid payload.")
		return
	var payload: Dictionary = payload_variant
	var source_url = str(result.get("source_url", requested_url)).strip_edges()
	if source_url == "":
		source_url = requested_url

	_log_scrape_result_messages(requested_url, payload, int(result.get("exit_code", 0)))
	var started = start_battle_from_payload(payload, source_url)
	if not started:
		emit_signal("battle_start_finished", false, source_url, "Could not build battle from scraped data.")
		return
	emit_signal("battle_start_finished", true, source_url, "")


func _wait_for_scrape_thread() -> void:
	if _scrape_thread == null:
		return
	if _scrape_thread.is_started():
		_scrape_thread.wait_to_finish()
	_scrape_thread = null
	_scrape_in_progress = false


func _extract_fragment_card_pool(encounter_payload: Dictionary, source: String) -> Array:
	var pool: Array = []
	var raw_fragments = encounter_payload.get("fragments", {})
	if raw_fragments is Dictionary:
		for key in raw_fragments.keys():
			var fragment_type = _normalize_fragment_type(str(key))
			var group = raw_fragments[key]
			if group is Array:
				for fragment in group:
					var content = str(fragment)
					if content == "":
						continue
					pool.append({
						"title": "%s Fragment" % fragment_type.to_upper(),
						"content": content,
						"size": content.length(),
						"type": fragment_type,
						"source": source
					})
	elif raw_fragments is Array:
		for fragment in raw_fragments:
			if fragment is Dictionary:
				var fragment_type = _normalize_fragment_type(str(fragment.get("type", "html")))
				var content = str(fragment.get("content", fragment.get("raw", "")))
				if content == "" and fragment.has("html"):
					content = str(fragment.get("html", ""))
				if content == "":
					continue
				pool.append({
					"title": str(fragment.get("title", "%s Fragment" % fragment_type.to_upper())),
					"content": content,
					"size": int(fragment.get("size", content.length())),
					"type": fragment_type,
					"source": str(fragment.get("source", source))
				})
			else:
				var fallback_content = str(fragment)
				if fallback_content == "":
					continue
				pool.append({
					"title": "HTML Fragment",
					"content": fallback_content,
					"size": fallback_content.length(),
					"type": "html",
					"source": source
				})
	return pool


func _normalize_fragment_type(fragment_type: String) -> String:
	match fragment_type.to_lower().strip_edges():
		"div", "divs":
			return "div"
		"p", "ps", "paragraph", "paragraphs":
			return "p"
		"list", "lists", "ul", "ol":
			return "list"
		"span", "spans":
			return "span"
		_:
			return "html"


func _build_next_link_pool() -> Array:
	var links = _sanitize_links(current_enemy_links)
	if links.is_empty():
		var html_data = current_encounter_data.get("html", {})
		if html_data is Dictionary:
			links = _sanitize_links(html_data.get("links", []))
	if links.is_empty():
		links = NEXT_LINK_FALLBACK.duplicate()
	return links


func _sanitize_links(raw_links: Variant) -> Array:
	var links: Array = []
	var seen := {}
	if raw_links is Array:
		for raw_link in raw_links:
			var url = str(raw_link).strip_edges()
			if url == "":
				continue
			if seen.has(url):
				continue
			seen[url] = true
			links.append(url)
	return links


func _roll_neighbor_difficulty() -> int:
	var diff_offset = randi_range(0, 1)
	return maxi(1, battle_diff + diff_offset)


func _resolve_hand_for_owner(owner_key: String):
	match owner_key:
		"enemy":
			return enemy_hand
		"player":
			return player_hand
		_:
			return null


func _next_dynamic_card_id(owner_key: String) -> String:
	dynamic_card_index += 1
	return "%s_fragment_%d" % [owner_key, dynamic_card_index]


func _register_card_definition(card_def: Dictionary) -> bool:
	if card_manager.card_factory.has_method("add_card_def"):
		return card_manager.card_factory.add_card_def(card_def)

	var card_id = str(card_def.get("id", ""))
	var catalog_variant = card_manager.card_factory.get("card_catalog")
	if card_id != "" and catalog_variant is Dictionary:
		var catalog: Dictionary = catalog_variant
		catalog[card_id] = card_def.duplicate(true)
		card_manager.card_factory.set("card_catalog", catalog)
		return true
	return false


func _build_enemy_card_defs(enemy) -> Array:
	var templates: Array = []
	for i in range(enemy.cards.size()):
		var source_card = enemy.cards[i]
		if typeof(source_card) != TYPE_OBJECT:
			continue
		var template = _entity_card_to_framework_dict(source_card, "enemy_template_%d" % i)
		template.erase("id")
		templates.append(template)

	if templates.is_empty():
		templates = _build_fallback_enemy_templates(enemy)

	var required_count = maxi(1, 4 + battle_diff)
	var defs: Array = []
	var draw_pool: Array = []
	for i in range(required_count):
		if draw_pool.is_empty():
			draw_pool = templates.duplicate(true)
			draw_pool.shuffle()
		var template: Dictionary = draw_pool.pop_back()
		var card_def = template.duplicate(true)
		card_def["id"] = "enemy_%d" % i
		defs.append(card_def)
	return defs


func _build_fallback_enemy_templates(enemy) -> Array:
	var fallback_source = str(enemy.source).strip_edges()
	if not (fallback_source.begins_with("http://") or fallback_source.begins_with("https://")):
		fallback_source = "https://example.com"

	var image_content = fallback_source
	if not (image_content.begins_with("http://") or image_content.begins_with("https://")):
		image_content = "https://picsum.photos/320/180"

	var archetypes: Array = [
		{
			"title": enemy.title if enemy.title != "" else "HTML Core",
			"type": "html",
			"size": maxi(140, int(enemy.html_size / 6)),
			"content": "<div>Fallback HTML core fragment.</div>"
		},
		{
			"title": "Stylesheet Echo",
			"type": "css",
			"size": maxi(120, int(enemy.css_size / 3)),
			"content": ".fallback { border: 1px solid #fff; }"
		},
		{
			"title": "Script Echo",
			"type": "js",
			"size": maxi(120, int(enemy.js_size / 3)),
			"content": "console.log('fallback enemy script');"
		},
		{
			"title": "Asset Echo",
			"type": "image",
			"size": maxi(160, int(enemy.html_size / 4)),
			"content": image_content
		}
	]

	var templates: Array = []
	for archetype in archetypes:
		for _i in range(2):
			var varied = archetype.duplicate(true)
			var base_size = int(varied.get("size", 120))
			var variance = randi_range(-maxi(10, int(base_size * 0.2)), maxi(10, int(base_size * 0.2)))
			varied["size"] = maxi(40, base_size + variance + (battle_diff * 10))
			varied["source"] = fallback_source
			var entity_card = CardFactoryScript.new_card(varied, battle_diff)
			var card_def = _entity_card_to_framework_dict(entity_card, "")
			card_def.erase("id")
			templates.append(card_def)

	return templates


func _build_default_player_deck_templates() -> Array:
	var player = PlayerScript.new()
	var player_hand = player.create_starting_hand(player.hand_size, battle_diff)
	var templates: Array = []
	for i in range(player_hand.size()):
		var entity_card = player_hand[i]
		if typeof(entity_card) != TYPE_OBJECT:
			continue
		templates.append(_ensure_template_deck_uid(_card_template_from_entity(entity_card)))
	return templates


func _build_player_card_defs_from_deck() -> Array:
	if player_deck_templates.is_empty():
		player_deck_templates = _build_default_player_deck_templates()
	_ensure_deck_template_identities()
	var run_level = _get_run_level()
	var defs: Array = []
	for i in range(player_deck_templates.size()):
		var template = _ensure_template_deck_uid(player_deck_templates[i])
		player_deck_templates[i] = template
		template = _apply_level_bonus_to_template(template, run_level)
		template["id"] = "player_%d" % i
		defs.append(template)
	return defs


func _get_run_level() -> int:
	var game_manager = _get_game_manager()
	if game_manager == null:
		return 1
	return maxi(1, int(game_manager.get("run_level")))


func _apply_level_bonus_to_template(template: Dictionary, run_level: int) -> Dictionary:
	var boosted = template.duplicate(true)
	var bonus_values = _get_level_bonus_values(run_level)
	var power_bonus = int(bonus_values.get("power_bonus", 0))
	var health_bonus = int(bonus_values.get("health_bonus", 0))
	if power_bonus <= 0 and health_bonus <= 0:
		return boosted

	# Keep permanent card upgrades intact across encounters; only apply run-level bonus.
	boosted["power"] = maxi(1, int(boosted.get("power", 1)) + power_bonus)
	boosted["health"] = maxi(1, int(boosted.get("health", 1)) + health_bonus)
	return boosted


func _get_level_bonus_values(run_level: int) -> Dictionary:
	var bonus_levels = maxi(0, run_level - 1)
	return {
		"power_bonus": int(floor(float(bonus_levels) / float(LEVEL_POWER_BONUS_EVERY))),
		"health_bonus": int(floor(float(bonus_levels) / float(LEVEL_HEALTH_BONUS_EVERY)))
	}


func _get_lethal_counter_damage_scale(run_level: int) -> float:
	var bonus_levels = maxi(0, run_level - 1)
	var scaled = LETHAL_COUNTER_DAMAGE_SCALE - (float(bonus_levels) * LETHAL_COUNTER_DAMAGE_LEVEL_STEP)
	return clampf(scaled, LETHAL_COUNTER_DAMAGE_SCALE_MIN, LETHAL_COUNTER_DAMAGE_SCALE)


func _get_finisher_heal_amount(run_level: int) -> int:
	var bonus_levels = maxi(0, run_level - 1)
	var level_bonus = int(floor(float(bonus_levels) / float(LEVEL_FINISHER_HEAL_EVERY)))
	var difficulty_bonus = int(floor(float(maxi(0, battle_diff - 1)) / 3.0))
	return BASE_FINISHER_HEAL + level_bonus + difficulty_bonus


func _entity_card_to_framework_dict(entity_card, card_id: String) -> Dictionary:
	var card_dict = _card_template_from_entity(entity_card)
	card_dict["id"] = card_id
	return card_dict


func _card_template_from_entity(entity_card) -> Dictionary:
	return {
		"title": str(entity_card.title),
		"type": _legacy_type_to_string(int(entity_card.type)).to_lower(),
		"size": int(entity_card.size),
		"power": int(entity_card.power),
		"health": int(entity_card.health),
		"source": str(entity_card.source),
		"content": str(entity_card.content)
	}


func _normalize_card_template(card_def: Dictionary) -> Dictionary:
	var normalized := {
		"title": str(card_def.get("title", "Unknown Card")),
		"type": str(card_def.get("type", "html")).to_lower(),
		"size": int(card_def.get("size", 0)),
		"power": maxi(1, int(card_def.get("power", 1))),
		"health": maxi(1, int(card_def.get("health", 1))),
		"source": str(card_def.get("source", "")),
		"content": str(card_def.get("content", ""))
	}
	var deck_uid = str(card_def.get("deck_uid", "")).strip_edges()
	if deck_uid != "":
		normalized["deck_uid"] = deck_uid
	return normalized


func _ensure_template_deck_uid(template: Dictionary) -> Dictionary:
	var normalized = _normalize_card_template(template)
	var deck_uid = str(normalized.get("deck_uid", "")).strip_edges()
	if deck_uid != "":
		if deck_uid.begins_with("deck_"):
			var uid_suffix = deck_uid.substr(5)
			if uid_suffix.is_valid_int():
				_deck_uid_counter = maxi(_deck_uid_counter, int(uid_suffix))
		return normalized
	_deck_uid_counter += 1
	normalized["deck_uid"] = "deck_%d" % _deck_uid_counter
	return normalized


func _ensure_deck_template_identities() -> void:
	for i in range(player_deck_templates.size()):
		player_deck_templates[i] = _ensure_template_deck_uid(player_deck_templates[i])


func _extract_reward_pool(enemy_defs: Array) -> Array:
	var rewards: Array = []
	for enemy_card_def in enemy_defs:
		if typeof(enemy_card_def) != TYPE_DICTIONARY:
			continue
		rewards.append(_normalize_card_template(enemy_card_def))
	return rewards


func _build_reward_choices(choice_count: int = 3) -> Array:
	if current_enemy_reward_pool.is_empty():
		return []
	var selected_count = mini(maxi(1, choice_count), current_enemy_reward_pool.size())
	var pool = current_enemy_reward_pool.duplicate(true)
	pool.shuffle()
	var rewards: Array = []
	for i in range(selected_count):
		rewards.append(_normalize_card_template(pool[i]))
	return rewards


func _build_shop_offer(template: Dictionary, deck_index: int) -> Dictionary:
	var power_gain = 0
	var health_gain = 0
	var roll = randi_range(0, 99)
	if roll < 45:
		power_gain = randi_range(1, 3)
	elif roll < 85:
		health_gain = randi_range(1, 4)
	else:
		power_gain = randi_range(1, 2)
		health_gain = randi_range(1, 2)

	var base_power = maxi(1, int(template.get("power", 1)))
	var base_health = maxi(1, int(template.get("health", 1)))
	var cost = 900 + (battle_diff * 220) + (base_power * 180) + (base_health * 90) + ((power_gain + health_gain) * 130)
	var game_manager = _get_game_manager()
	var points_available = maxi(0, int(game_manager.get("run_points"))) if game_manager != null else 0

	return {
		"deck_index": deck_index,
		"title": str(template.get("title", "Card")),
		"type": str(template.get("type", "html")),
		"base_power": base_power,
		"base_health": base_health,
		"power_gain": power_gain,
		"health_gain": health_gain,
		"next_power": base_power + power_gain,
		"next_health": base_health + health_gain,
		"cost": cost,
		"affordable": points_available >= cost
	}


func _spawn_cards(card_defs: Array, target_hand, owner: String) -> void:
	for card_def in card_defs:
		var card_id = str(card_def.get("id", ""))
		if card_id == "":
			continue
		var card = card_manager.card_factory.create_card(card_id, target_hand)
		if card == null:
			continue
		_configure_spawned_card(card, owner)


func _configure_spawned_card(card, owner: String) -> void:
	card.card_info["owner"] = owner
	if owner == "enemy":
		card.can_be_interacted_with = false
	else:
		card.can_be_interacted_with = true
		card.gui_input.connect(_on_player_card_gui_input.bind(card))


func _on_player_card_gui_input(event: InputEvent, attacker_card) -> void:
	if encounter_resolved:
		return
	if str(attacker_card.card_info.get("owner", "")).to_lower() != "player":
		return
	if not (event is InputEventMouseButton):
		return
	var mouse_event := event as InputEventMouseButton
	if not mouse_event.is_released():
		return
	if mouse_event.button_index != MOUSE_BUTTON_LEFT:
		return

	var release_point = mouse_event.global_position
	var sacrifice_requested = _is_point_in_sacrifice_zone(release_point)
	var captured_defender = null
	if not sacrifice_requested:
		captured_defender = _find_enemy_card_at_global_point(release_point)
	call_deferred(
		"_resolve_player_card_release",
		attacker_card,
		release_point,
		sacrifice_requested,
		captured_defender
	)


func _resolve_player_card_release(attacker_card, _release_point: Vector2, sacrifice_requested: bool, captured_defender) -> void:
	if encounter_resolved:
		return
	if attacker_card == null or not is_instance_valid(attacker_card) or attacker_card.is_queued_for_deletion():
		return
	if str(attacker_card.card_info.get("owner", "")).to_lower() != "player":
		return

	if sacrifice_requested:
		_settle_player_card_in_hand(attacker_card)
		_attempt_card_sacrifice(attacker_card)
		call_deferred("_reconcile_player_cards_to_player_hand")
		return

	if captured_defender == null or not is_instance_valid(captured_defender) or captured_defender.is_queued_for_deletion():
		_settle_player_card_in_hand(attacker_card)
		call_deferred("_reconcile_player_cards_to_player_hand")
		return
	if not _is_enemy_card(captured_defender):
		_settle_player_card_in_hand(attacker_card)
		call_deferred("_reconcile_player_cards_to_player_hand")
		return

	_resolve_attack(attacker_card, captured_defender)
	call_deferred("_return_player_card_after_attack", attacker_card)
	call_deferred("_reconcile_player_cards_to_player_hand")


func _find_enemy_card_at_global_point(global_point: Vector2):
	var cards_node = enemy_hand.get_node_or_null("Cards")
	if cards_node == null:
		return null

	var hit_card = null
	var highest_z = -999999
	for child in cards_node.get_children():
		if not (child is Control):
			continue
		var enemy_card = child as Control
		if enemy_card.get_global_rect().has_point(global_point):
			if enemy_card.z_index >= highest_z:
				highest_z = enemy_card.z_index
				hit_card = child
	return hit_card


func _is_point_in_sacrifice_zone(global_point: Vector2) -> bool:
	if sacrifice_zone == null or not sacrifice_zone.visible:
		return false
	return sacrifice_zone.get_global_rect().has_point(global_point)


func _is_enemy_card(card) -> bool:
	if card == null or not is_instance_valid(card) or card.is_queued_for_deletion():
		return false
	var card_info_variant = card.get("card_info")
	if typeof(card_info_variant) != TYPE_DICTIONARY:
		return false
	var card_info: Dictionary = card_info_variant
	return str(card_info.get("owner", "")).to_lower() == "enemy"


func _ensure_card_in_player_hand(card) -> bool:
	if card == null or not is_instance_valid(card) or card.is_queued_for_deletion():
		return false
	if card.get("card_container") == player_hand:
		return true
	if player_hand == null or not player_hand.has_method("move_cards"):
		return false
	var moved = bool(player_hand.move_cards([card], -1, false))
	if not moved:
		var current_container = card.get("card_container")
		if current_container != null and current_container.has_method("remove_card"):
			current_container.remove_card(card)
		if player_hand.has_method("add_card"):
			player_hand.add_card(card)
	return card.get("card_container") == player_hand


func _settle_player_card_in_hand(card) -> bool:
	var ensured = _ensure_card_in_player_hand(card)
	if ensured and player_hand != null and player_hand.has_method("update_card_ui"):
		player_hand.update_card_ui()
	return ensured


func _return_player_card_after_attack(attacker_card) -> void:
	if encounter_resolved:
		return
	if attacker_card == null or not is_instance_valid(attacker_card) or attacker_card.is_queued_for_deletion():
		return
	if str(attacker_card.card_info.get("owner", "")).to_lower() != "player":
		return
	_settle_player_card_in_hand(attacker_card)


func _reconcile_player_cards_to_player_hand() -> void:
	if player_hand == null or enemy_hand == null:
		return
	var moved_any = false
	var enemy_cards = _get_hand_cards(enemy_hand)
	for card in enemy_cards:
		if card == null or not is_instance_valid(card) or card.is_queued_for_deletion():
			continue
		var card_info_variant = card.get("card_info")
		if typeof(card_info_variant) != TYPE_DICTIONARY:
			continue
		var card_info: Dictionary = card_info_variant
		if str(card_info.get("owner", "")).to_lower() != "player":
			continue
		moved_any = _ensure_card_in_player_hand(card) or moved_any
	if moved_any:
		_refresh_status()


func _attempt_card_sacrifice(player_card) -> void:
	var sacrifice_result = _apply_card_sacrifice(player_card)
	if not bool(sacrifice_result.get("success", false)):
		_log("[color=red]%s[/color]" % str(sacrifice_result.get("message", "Sacrifice failed.")))
		return
	_play_sacrifice_flash()

	_log("[color=violet]Sacrifice:[/color] %s (%s)." % [
		str(sacrifice_result.get("title", "Card")),
		str(sacrifice_result.get("type", "HTML")).to_upper()
	])
	_log("[color=cyan]+%s points[/color] [color=yellow]+%s XP[/color] from sacrifice." % [
		_format_int(int(sacrifice_result.get("points_gain", 0))),
		_format_int(int(sacrifice_result.get("xp_gain", 0)))
	])

	var js_bonus_xp_gain = int(sacrifice_result.get("js_bonus_xp_gain", 0))
	if js_bonus_xp_gain > 0:
		_log("[color=yellow]JS boon:[/color] +%s XP (2 levels + bonus)." % _format_int(js_bonus_xp_gain))

	var power_bonus = int(sacrifice_result.get("power_bonus", 0))
	var health_bonus = int(sacrifice_result.get("health_bonus", 0))
	if power_bonus > 0 or health_bonus > 0:
		_log("[color=green]Sacrifice boon:[/color] +%d Power, +%d Health to all remaining player cards." % [
			power_bonus,
			health_bonus
		])
	_refresh_status()


func _apply_card_sacrifice(player_card) -> Dictionary:
	if encounter_resolved:
		return {"success": false, "message": "Battle is already over."}
	if player_card == null or not is_instance_valid(player_card) or player_card.is_queued_for_deletion():
		return {"success": false, "message": "Card cannot be sacrificed."}

	var card_info_variant = player_card.get("card_info")
	if typeof(card_info_variant) != TYPE_DICTIONARY:
		return {"success": false, "message": "Card data is invalid."}
	var card_info: Dictionary = card_info_variant

	var sacrificed_power = maxi(0, int(card_info.get("power", 0)))
	var sacrificed_health = maxi(0, int(card_info.get("health", 0)))
	var sacrificed_stat_total = sacrificed_power + sacrificed_health
	var normalized_type = _normalize_sacrifice_type(str(card_info.get("type", "html")))
	var stat_boons = _get_sacrifice_stat_boons(normalized_type, sacrificed_power, sacrificed_health)
	var power_bonus = int(stat_boons.get("power_bonus", 0))
	var health_bonus = int(stat_boons.get("health_bonus", 0))
	var points_gain = (
		SACRIFICE_BASE_POINTS
		+ (battle_diff * SACRIFICE_POINTS_PER_DIFF)
		+ (sacrificed_stat_total * SACRIFICE_POINTS_PER_STAT)
	)
	var xp_gain = (
		SACRIFICE_BASE_XP
		+ (battle_diff * SACRIFICE_XP_PER_DIFF)
		+ (sacrificed_stat_total * SACRIFICE_XP_PER_STAT)
	)
	var js_bonus_xp_gain = 0

	var game_manager = _get_game_manager()
	if game_manager != null:
		if game_manager.has_method("add_points"):
			game_manager.call("add_points", points_gain)
		if game_manager.has_method("add_xp"):
			game_manager.call("add_xp", xp_gain)

	_remove_player_card_from_deck(card_info)
	player_hand.remove_card(player_card)
	player_card.queue_free()

	_apply_sacrifice_boons_to_player_deck(power_bonus, health_bonus)
	_apply_sacrifice_boons_to_active_cards(power_bonus, health_bonus)
	_trigger_screen_shake(CARD_LOSS_SHAKE_STRENGTH, CARD_LOSS_SHAKE_DURATION)

	if normalized_type == "js" and game_manager != null:
		var js_bonus_result: Dictionary = {}
		var js_extra_xp = SACRIFICE_JS_EXTRA_XP + (sacrificed_stat_total * SACRIFICE_JS_EXTRA_XP_PER_STAT)
		if game_manager.has_method("add_xp_for_levels"):
			var js_bonus_variant = game_manager.call("add_xp_for_levels", SACRIFICE_JS_BONUS_LEVELS, js_extra_xp)
			if typeof(js_bonus_variant) == TYPE_DICTIONARY:
				js_bonus_result = js_bonus_variant
		elif game_manager.has_method("add_xp"):
			var fallback_xp = js_extra_xp
			if game_manager.has_method("xp_required_for_levels"):
				fallback_xp += int(game_manager.call(
					"xp_required_for_levels",
					SACRIFICE_JS_BONUS_LEVELS,
					int(game_manager.get("run_level")),
					int(game_manager.get("run_xp"))
				))
			var js_bonus_variant_fallback = game_manager.call("add_xp", fallback_xp)
			if typeof(js_bonus_variant_fallback) == TYPE_DICTIONARY:
				js_bonus_result = js_bonus_variant_fallback
		js_bonus_xp_gain = int(js_bonus_result.get("xp_added", 0))

	return {
		"success": true,
		"title": str(card_info.get("title", "Card")),
		"type": normalized_type,
		"points_gain": points_gain,
		"xp_gain": xp_gain,
		"js_bonus_xp_gain": js_bonus_xp_gain,
		"power_bonus": power_bonus,
		"health_bonus": health_bonus
	}


func _normalize_sacrifice_type(raw_type: String) -> String:
	match raw_type.strip_edges().to_lower():
		"css":
			return "css"
		"js":
			return "js"
		"image", "img", "images":
			return "image"
		"div":
			return "div"
		"p":
			return "p"
		"span":
			return "span"
		"list":
			return "list"
		_:
			return "html"


func _get_sacrifice_stat_boons(normalized_type: String, sacrificed_power: int, sacrificed_health: int) -> Dictionary:
	match normalized_type:
		"css":
			return {
				"power_bonus": 0,
				"health_bonus": _scale_sacrifice_stat_bonus(sacrificed_health, 2, SACRIFICE_STAT_BOON_BASE)
			}
		"image":
			return {
				"power_bonus": _scale_sacrifice_stat_bonus(sacrificed_power, 2, SACRIFICE_STAT_BOON_BASE),
				"health_bonus": _scale_sacrifice_stat_bonus(sacrificed_health, 2, SACRIFICE_STAT_BOON_BASE)
			}
		"js":
			return {
				"power_bonus": _scale_sacrifice_stat_bonus(sacrificed_power, 2, SACRIFICE_STAT_BOON_BASE),
				"health_bonus": _scale_sacrifice_stat_bonus(sacrificed_health, 2, SACRIFICE_STAT_BOON_BASE)
			}
		_:
			return {"power_bonus": _scale_sacrifice_stat_bonus(sacrificed_power, 2, SACRIFICE_STAT_BOON_BASE), "health_bonus": 0}


func _scale_sacrifice_stat_bonus(stat_value: int, divisor: int, base_bonus: int = 0) -> int:
	var scaled = int(ceil(float(maxi(0, stat_value)) / float(maxi(1, divisor))))
	return maxi(1, base_bonus + scaled)


func _play_sacrifice_flash() -> void:
	if sacrifice_flash == null:
		return
	if _sacrifice_flash_tween != null:
		_sacrifice_flash_tween.kill()
		_sacrifice_flash_tween = null
	sacrifice_flash.visible = true
	sacrifice_flash.modulate = Color(1, 1, 1, 0.0)
	_sacrifice_flash_tween = create_tween()
	_sacrifice_flash_tween.tween_property(sacrifice_flash, "modulate:a", SACRIFICE_FLASH_ALPHA, 0.12)
	_sacrifice_flash_tween.tween_property(sacrifice_flash, "modulate:a", 0.0, SACRIFICE_FLASH_DURATION - 0.12)
	_sacrifice_flash_tween.finished.connect(_hide_sacrifice_flash)


func _hide_sacrifice_flash() -> void:
	if sacrifice_flash == null:
		return
	sacrifice_flash.visible = false
	sacrifice_flash.modulate = Color(1, 1, 1, 0.0)
	_sacrifice_flash_tween = null


func _play_attack_recoil(attacker_card, defender_card, damage_to_enemy: int, damage_to_player: int) -> void:
	if not ENABLE_CARD_RECOIL:
		return
	if damage_to_enemy > 0:
		_punch_card(defender_card, Vector2(0, -1), _scale_recoil_distance(damage_to_enemy))
	if damage_to_player > 0:
		_punch_card(attacker_card, Vector2(0, 1), _scale_recoil_distance(damage_to_player))


func _scale_recoil_distance(damage: int) -> float:
	return CARD_RECOIL_DISTANCE + minf(12.0, float(maxi(0, damage)))


func _punch_card(card, direction: Vector2, distance: float) -> void:
	if card == null or not is_instance_valid(card) or card.is_queued_for_deletion():
		return
	var safe_direction = direction.normalized()
	if safe_direction == Vector2.ZERO:
		safe_direction = Vector2.UP
	var start_position = card.position
	var impact_position = start_position + (safe_direction * distance)
	var tween = create_tween()
	tween.tween_property(card, "position", impact_position, CARD_RECOIL_DURATION * 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(card, "position", start_position, CARD_RECOIL_DURATION * 0.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)


func _trigger_screen_shake(strength: float, duration: float) -> void:
	if not ENABLE_SCREEN_SHAKE:
		_shake_strength = 0.0
		_shake_duration = 0.0
		_shake_time_remaining = 0.0
		_apply_screen_offset(Vector2.ZERO)
		return
	if duration <= 0.0 or strength <= 0.0:
		return
	_shake_strength = maxf(_shake_strength, strength)
	_shake_duration = maxf(_shake_duration, duration)
	_shake_time_remaining = maxf(_shake_time_remaining, duration)


func _update_screen_shake(delta: float) -> void:
	if not ENABLE_SCREEN_SHAKE:
		_apply_screen_offset(Vector2.ZERO)
		return
	if _is_card_drag_in_progress():
		_apply_screen_offset(Vector2.ZERO)
		return

	if _shake_time_remaining <= 0.0:
		if _active_screen_offset != Vector2.ZERO:
			_apply_screen_offset(Vector2.ZERO)
		return

	_shake_time_remaining = maxf(0.0, _shake_time_remaining - delta)
	var remaining_ratio = (_shake_time_remaining / _shake_duration) if _shake_duration > 0.0 else 0.0
	var amplitude = _shake_strength * remaining_ratio
	var next_offset = Vector2(
		randf_range(-amplitude, amplitude),
		randf_range(-amplitude, amplitude)
	)
	_apply_screen_offset(next_offset)
	if _shake_time_remaining <= 0.0:
		_apply_screen_offset(Vector2.ZERO)


func _apply_screen_offset(offset: Vector2) -> void:
	if _active_screen_offset == offset:
		return
	_active_screen_offset = offset
	if background_rect != null:
		background_rect.position = _base_background_position + offset
	if ui_root != null:
		ui_root.position = _base_ui_position + offset


func _is_card_drag_in_progress() -> bool:
	return int(FrameworkCardScript.holding_card_count) > 0


func _apply_sacrifice_boons_to_player_deck(power_bonus: int, health_bonus: int) -> void:
	if power_bonus <= 0 and health_bonus <= 0:
		return
	for i in range(player_deck_templates.size()):
		var template = _ensure_template_deck_uid(_normalize_card_template(player_deck_templates[i]))
		if power_bonus > 0:
			template["power"] = maxi(1, int(template.get("power", 1)) + power_bonus)
		if health_bonus > 0:
			template["health"] = maxi(1, int(template.get("health", 1)) + health_bonus)
		player_deck_templates[i] = template


func _apply_sacrifice_boons_to_active_cards(power_bonus: int, health_bonus: int) -> void:
	if power_bonus <= 0 and health_bonus <= 0:
		return
	for card in _get_hand_cards(player_hand):
		var info_variant = card.get("card_info")
		if typeof(info_variant) != TYPE_DICTIONARY:
			continue
		var info: Dictionary = info_variant
		if power_bonus > 0:
			info["power"] = maxi(0, int(info.get("power", 0)) + power_bonus)
		if health_bonus > 0:
			info["health"] = maxi(0, int(info.get("health", 0)) + health_bonus)
		if card.has_method("refresh_display"):
			card.refresh_display()


func _resolve_attack(attacker_card, defender_card) -> void:
	var attacker_info: Dictionary = attacker_card.card_info
	var defender_info: Dictionary = defender_card.card_info

	var run_level = _get_run_level()
	var attacker_power = int(attacker_info.get("power", 0))
	var attacker_health = int(attacker_info.get("health", 0))
	var defender_power = int(defender_info.get("power", 0))
	var defender_health = int(defender_info.get("health", 0))

	var damage_to_enemy = maxi(0, attacker_power)
	var damage_to_player = maxi(0, defender_power)
	var enemy_defeated = damage_to_enemy >= defender_health
	var lethal_counter_scale = _get_lethal_counter_damage_scale(run_level)
	if enemy_defeated and damage_to_player > 0:
		damage_to_player = maxi(1, int(floor(float(damage_to_player) * lethal_counter_scale)))

	var updated_defender_health = maxi(defender_health - damage_to_enemy, 0)
	var updated_attacker_health = maxi(attacker_health - damage_to_player, 0)
	var heal_on_kill = 0
	if enemy_defeated:
		heal_on_kill = _get_finisher_heal_amount(run_level)
		var healed_health = mini(attacker_health, updated_attacker_health + heal_on_kill)
		heal_on_kill = maxi(0, healed_health - updated_attacker_health)
		updated_attacker_health = healed_health

	defender_info["health"] = updated_defender_health
	attacker_info["health"] = updated_attacker_health
	var attack_shake = ATTACK_SHAKE_BASE_STRENGTH + (float(damage_to_enemy + damage_to_player) * ATTACK_SHAKE_PER_DAMAGE)
	_trigger_screen_shake(attack_shake, ATTACK_SHAKE_DURATION)
	_play_attack_recoil(attacker_card, defender_card, damage_to_enemy, damage_to_player)
	if defender_card.has_method("refresh_display"):
		defender_card.refresh_display()
	if attacker_card.has_method("refresh_display"):
		attacker_card.refresh_display()

	_log("%s attacks %s" % [
		str(attacker_info.get("title", "Player Card")),
		str(defender_info.get("title", "Enemy Card"))
	])
	_log("Enemy card took %d (HP %d -> %d) | Player card took %d (HP %d -> %d)" % [
		damage_to_enemy, defender_health, updated_defender_health,
		damage_to_player, attacker_health, updated_attacker_health
	])
	if enemy_defeated and defender_power > 0:
		_log("Lethal strike reduced return damage to %d." % damage_to_player)
	if heal_on_kill > 0:
		_log("[color=green]Finisher heal:[/color] +%d HP to %s." % [
			heal_on_kill,
			str(attacker_info.get("title", "Player Card"))
		])
	_award_combat_progress(
		damage_to_enemy,
		damage_to_player,
		updated_defender_health <= 0,
		updated_attacker_health <= 0
	)

	if updated_defender_health <= 0:
		_remove_defeated_card(defender_card, enemy_hand, "Enemy")
	if updated_attacker_health <= 0:
		_remove_defeated_card(attacker_card, player_hand, "Player")

	_refresh_status()


func _remove_defeated_card(card, hand, owner_label: String) -> void:
	var card_title = str(card.card_info.get("title", "Card"))
	if hand == player_hand:
		_remove_player_card_from_deck(card.card_info)
	hand.remove_card(card)
	card.queue_free()
	_trigger_screen_shake(CARD_LOSS_SHAKE_STRENGTH, CARD_LOSS_SHAKE_DURATION)
	_log("[color=orange]%s card defeated:[/color] %s" % [owner_label, card_title])


func _refresh_status() -> void:
	var enemy_cards = _get_hand_cards(enemy_hand)
	var player_cards = _get_hand_cards(player_hand)

	enemy_status_label.text = "Enemy Cards: %d | Total HP: %d" % [
		enemy_cards.size(),
		_sum_card_health(enemy_cards)
	]
	player_status_label.text = "Player Cards: %d | Total HP: %d" % [
		player_cards.size(),
		_sum_card_health(player_cards)
	]
	_refresh_run_progress()
	_maybe_emit_battle_outcome(enemy_cards.size(), player_cards.size())


func _get_hand_cards(hand) -> Array:
	var cards_node = hand.get_node_or_null("Cards")
	if cards_node == null:
		return []
	var cards: Array = []
	for child in cards_node.get_children():
		if not (child is Node):
			continue
		var child_node := child as Node
		if child_node.is_queued_for_deletion():
			continue
		var info = child_node.get("card_info")
		if typeof(info) != TYPE_DICTIONARY:
			continue
		cards.append(child_node)
	return cards


func _sum_card_health(cards: Array) -> int:
	var total = 0
	for card in cards:
		var info = card.get("card_info")
		if typeof(info) != TYPE_DICTIONARY:
			continue
		total += int(info.get("health", 0))
	return total


func _clear_hands() -> void:
	enemy_hand.clear_cards()
	player_hand.clear_cards()


func _maybe_emit_battle_outcome(enemy_card_count: int, player_card_count: int) -> void:
	if encounter_resolved:
		return
	if enemy_card_count <= 0:
		encounter_resolved = true
		pending_reward_choices = _build_reward_choices(3)
		var choices = get_next_battle_choices(3)
		emit_signal("battle_won", choices, str(current_encounter_data.get("url", "")), battle_diff)
		return
	if player_card_count <= 0:
		encounter_resolved = true
		emit_signal("battle_lost", str(current_encounter_data.get("url", "")), battle_diff)


func _remove_player_card_from_deck(card_info: Dictionary) -> void:
	if player_deck_templates.is_empty():
		return
	_ensure_deck_template_identities()

	var target_deck_uid = str(card_info.get("deck_uid", "")).strip_edges()
	if target_deck_uid != "":
		for i in range(player_deck_templates.size()):
			var template_with_uid = _normalize_card_template(player_deck_templates[i])
			if str(template_with_uid.get("deck_uid", "")).strip_edges() != target_deck_uid:
				continue
			player_deck_templates.remove_at(i)
			_log("[color=red]Permanent loss:[/color] %s removed from run deck." % str(template_with_uid.get("title", "Card")))
			return

	var normalized = _normalize_card_template(card_info)
	for i in range(player_deck_templates.size()):
		var template = _normalize_card_template(player_deck_templates[i])
		if (
			str(template.get("title", "")) == str(normalized.get("title", ""))
			and str(template.get("type", "")) == str(normalized.get("type", ""))
			and int(template.get("size", 0)) == int(normalized.get("size", 0))
			and str(template.get("source", "")) == str(normalized.get("source", ""))
			and str(template.get("content", "")) == str(normalized.get("content", ""))
		):
			player_deck_templates.remove_at(i)
			_log("[color=red]Permanent loss:[/color] %s removed from run deck." % str(normalized.get("title", "Card")))
			return


func _award_combat_progress(damage_to_enemy: int, damage_to_player: int, enemy_killed: bool, player_card_killed: bool) -> void:
	var game_manager = _get_game_manager()
	if game_manager == null:
		return

	var points_delta = (damage_to_enemy * 180) + (damage_to_player * 90) + (battle_diff * 75) + 25
	if enemy_killed:
		points_delta += 1200 + (battle_diff * 220)
	if player_card_killed:
		points_delta += 400 + (battle_diff * 120)

	var xp_delta = (damage_to_enemy * 12) + (battle_diff * 8)
	if enemy_killed:
		xp_delta += 320 + (battle_diff * 60)

	if game_manager.has_method("add_points"):
		game_manager.add_points(points_delta)

	var xp_result: Dictionary = {}
	if game_manager.has_method("add_xp"):
		xp_result = game_manager.add_xp(xp_delta)

	_log("[color=cyan]+%s points[/color] [color=yellow]+%s XP[/color]" % [
		_format_int(points_delta),
		_format_int(xp_delta)
	])

	var levels_gained = int(xp_result.get("levels_gained", 0))
	if levels_gained > 0:
		_log("[color=green]LEVEL UP![/color] Run level is now %s." % _format_int(int(xp_result.get("level", 1))))


func _refresh_run_progress(force_snap: bool = false) -> void:
	if run_progress_label == null:
		return
	var game_manager = _get_game_manager()
	if game_manager == null:
		_target_run_level = 1
		_target_run_xp = 0
		_target_xp_to_next = 1700
		_target_run_total_xp = 0
		_target_run_points = 0
		_display_run_level = 1
		_display_run_total_xp = 0
		_display_run_points = 0
		_run_progress_initialized = true
		_render_run_progress_label()
		return

	var run_level = int(game_manager.get("run_level"))
	if run_level <= 0:
		run_level = 1
	var run_xp = maxi(0, int(game_manager.get("run_xp")))
	var run_total_xp = maxi(0, int(game_manager.get("run_total_xp")))
	var run_points = maxi(0, int(game_manager.get("run_points")))
	var xp_to_next = 0
	if game_manager.has_method("xp_required_for_next_level"):
		xp_to_next = int(game_manager.call("xp_required_for_next_level", run_level))
	if xp_to_next <= 0:
		xp_to_next = 1700

	_target_run_level = run_level
	_target_run_xp = run_xp
	_target_xp_to_next = xp_to_next
	_target_run_total_xp = run_total_xp
	_target_run_points = run_points

	var should_snap = (
		force_snap
		or not _run_progress_initialized
		or _target_run_points < _display_run_points
		or _target_run_total_xp < _display_run_total_xp
		or _target_run_level < _display_run_level
	)
	if should_snap:
		_display_run_level = _target_run_level
		_display_run_total_xp = _target_run_total_xp
		_display_run_points = _target_run_points
		_run_progress_initialized = true

	_render_run_progress_label()


func _tick_progress_value(current_value: int, target_value: int, delta: float) -> int:
	if current_value == target_value:
		return current_value

	var gap = abs(target_value - current_value)
	var step = maxi(1, int(ceil(float(gap) * clampf(delta * 9.0, 0.08, 0.45))))
	if gap > 200000:
		step = maxi(step, 4000)
	elif gap > 50000:
		step = maxi(step, 1400)
	elif gap > 10000:
		step = maxi(step, 300)

	if current_value < target_value:
		return mini(target_value, current_value + step)
	return maxi(target_value, current_value - step)


func _render_run_progress_label() -> void:
	run_progress_label.text = "Run Lv %s | XP %s (%s/%s) | Points %s" % [
		_format_int(_display_run_level),
		_format_int(_display_run_total_xp),
		_format_int(_target_run_xp),
		_format_int(_target_xp_to_next),
		_format_int(_display_run_points)
	]


func _refresh_run_timer(force_render: bool = false) -> void:
	if run_timer_label == null:
		return

	var elapsed_msec = 0
	var game_manager = _get_game_manager()
	if game_manager != null:
		if game_manager.has_method("get_run_elapsed_msec"):
			elapsed_msec = maxi(0, int(game_manager.call("get_run_elapsed_msec")))
		elif game_manager.has_method("get_run_elapsed_seconds"):
			elapsed_msec = maxi(0, int(game_manager.call("get_run_elapsed_seconds")) * 1000)
		else:
			var started_ticks = int(game_manager.get("run_started_ticks_ms"))
			if started_ticks > 0:
				elapsed_msec = maxi(0, Time.get_ticks_msec() - started_ticks)

	var elapsed_centiseconds = int(floor(float(elapsed_msec) / 10.0))
	if not force_render and elapsed_centiseconds == _display_run_elapsed_centiseconds:
		return
	_display_run_elapsed_centiseconds = elapsed_centiseconds
	_render_run_timer_label()


func _render_run_timer_label() -> void:
	if run_timer_label == null:
		return
	run_timer_label.text = _format_elapsed_time(_display_run_elapsed_centiseconds)


func _format_elapsed_time(total_centiseconds: int) -> String:
	var safe_centiseconds = maxi(0, total_centiseconds)
	var total_seconds = int(floor(float(safe_centiseconds) / 100.0))
	var minutes = int(floor(float(total_seconds) / 60.0))
	var seconds = total_seconds % 60
	var centiseconds = safe_centiseconds % 100
	return "%02d:%02d.%02d" % [minutes, seconds, centiseconds]


func _get_game_manager():
	return get_node_or_null("/root/GameManager")


func _format_int(value: int) -> String:
	var is_negative = value < 0
	var digits = str(abs(value))
	var out = ""
	while digits.length() > 3:
		out = "," + digits.substr(digits.length() - 3, 3) + out
		digits = digits.substr(0, digits.length() - 3)
	out = digits + out
	return "-" + out if is_negative else out


func _log(message: String) -> void:
	if combat_log.text != "":
		combat_log.append_text("\n")
	combat_log.append_text(message)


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
