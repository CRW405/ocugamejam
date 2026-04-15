extends Node2D

@onready var battle = $Battle
@onready var main_menu_layer: Control = $MainMenuLayer
@onready var start_panel: PanelContainer = $MainMenuLayer/StartPanel
@onready var next_choices_panel: PanelContainer = $MainMenuLayer/NextChoicesPanel
@onready var status_label: Label = $MainMenuLayer/FlowStatus
@onready var url_input: LineEdit = $MainMenuLayer/StartPanel/Margin/VBox/UrlRow/UrlInput
@onready var start_button: Button = $MainMenuLayer/StartPanel/Margin/VBox/StartButton
@onready var choices_title_label: Label = $MainMenuLayer/NextChoicesPanel/Margin/VBox/TitleLabel
@onready var choices_prompt_label: Label = $MainMenuLayer/NextChoicesPanel/Margin/VBox/PromptLabel
@onready var progress_loading_overlay: Control = $MainMenuLayer/ProgressLoadingOverlay
@onready var progress_loading_label: Label = $MainMenuLayer/ProgressLoadingOverlay/Center/Panel/Margin/LoadingLabel
@onready var choice_buttons: Array = [
	$MainMenuLayer/NextChoicesPanel/Margin/VBox/Choice1Button,
	$MainMenuLayer/NextChoicesPanel/Margin/VBox/Choice2Button,
	$MainMenuLayer/NextChoicesPanel/Margin/VBox/Choice3Button
]
@onready var skip_button: Button = $MainMenuLayer/NextChoicesPanel/Margin/VBox/SkipButton

var next_choices: Array = []
var reward_choices: Array = []
var shop_choices: Array = []
var choice_mode: String = ""
var _pending_scrape_context: String = ""
var _pending_choice: Dictionary = {}


func _ready() -> void:
	_connect_battle_signals()
	_connect_ui_signals()
	_set_progress_loading_visible(false)
	if _start_from_game_manager_payload():
		return
	_show_start_menu()
	_set_status("Enter a site URL to generate your first enemy.")


func _connect_battle_signals() -> void:
	if battle == null:
		return
	if battle.has_signal("battle_won") and not battle.battle_won.is_connected(_on_battle_won):
		battle.battle_won.connect(_on_battle_won)
	if battle.has_signal("battle_lost") and not battle.battle_lost.is_connected(_on_battle_lost):
		battle.battle_lost.connect(_on_battle_lost)
	if battle.has_signal("battle_start_finished") and not battle.battle_start_finished.is_connected(_on_battle_start_finished):
		battle.battle_start_finished.connect(_on_battle_start_finished)


func _connect_ui_signals() -> void:
	start_button.pressed.connect(_on_start_pressed)
	for i in range(choice_buttons.size()):
		var button: Button = choice_buttons[i]
		button.pressed.connect(_on_choice_pressed.bind(i))
	skip_button.pressed.connect(_on_skip_pressed)


func _on_start_pressed() -> void:
	var url = url_input.text.strip_edges()
	if url == "":
		_set_status("Please enter a site URL.")
		return
	var game_manager = get_node_or_null("/root/GameManager")
	if game_manager != null and game_manager.has_method("reset_run_progress"):
		game_manager.reset_run_progress()
	battle.reset_player_deck()
	reward_choices.clear()
	shop_choices.clear()
	next_choices.clear()
	_pending_choice.clear()
	_pending_scrape_context = "start"
	_set_progress_loading_visible(true, "Scanning site...\n%s" % url)
	_set_status("Generating enemy from %s ..." % url)
	var started = false
	if battle.has_method("start_battle_from_url_async"):
		started = bool(battle.call("start_battle_from_url_async", url))
	else:
		started = await battle.start_battle_from_url(url)
		_set_progress_loading_visible(false)
	if not started:
		_set_progress_loading_visible(false)
		_pending_scrape_context = ""
		_set_status("Could not start battle from URL. Check site and try again.")
		return
	if not battle.has_method("start_battle_from_url_async"):
		_pending_scrape_context = ""
		_enter_battle_state()
		_set_status("Battle started from %s" % url)


func _on_battle_won(choices: Array, _source_url: String, _difficulty: int) -> void:
	next_choices = choices.duplicate(true)
	reward_choices = battle.get_pending_reward_choices()
	if reward_choices.is_empty():
		_enter_shop_phase()
	else:
		_show_reward_choices()
		_set_status("Enemy defeated. Choose one enemy card to add to your deck.")


func _on_battle_lost(_source_url: String, _difficulty: int) -> void:
	var game_manager = get_node_or_null("/root/GameManager")
	if game_manager != null and game_manager.has_method("reset_run_progress"):
		game_manager.reset_run_progress()
	next_choices.clear()
	reward_choices.clear()
	shop_choices.clear()
	_pending_choice.clear()
	_pending_scrape_context = ""
	choice_mode = ""
	_show_start_menu()
	_set_status("You were defeated. Enter a site URL to start again.")


func _on_battle_start_finished(success: bool, source_url: String, message: String) -> void:
	_set_progress_loading_visible(false)
	var context = _pending_scrape_context
	_pending_scrape_context = ""
	if not success:
		_set_status(message if message != "" else "Could not start selected encounter.")
		return
	_enter_battle_state()
	if context == "next":
		var target_diff = int(_pending_choice.get("difficulty", battle.battle_diff))
		_set_status("Traveling to %s (difficulty %d) | Deck: %d cards" % [
			source_url,
			target_diff,
			battle.get_player_deck_size()
		])
	else:
		_set_status("Battle started from %s" % source_url)
	_pending_choice.clear()


func _on_choice_pressed(choice_index: int) -> void:
	if choice_mode == "reward":
		if choice_index < 0 or choice_index >= reward_choices.size():
			return
		var reward_choice: Dictionary = reward_choices[choice_index]
		var claimed = battle.claim_reward_choice(choice_index)
		if claimed.is_empty():
			_set_status("Could not claim reward card. Try again.")
			return
		reward_choices.clear()
		_set_status("Added %s to deck." % str(reward_choice.get("title", "card")))
		_enter_shop_phase()
		return
	if choice_mode == "shop":
		if choice_index < 0 or choice_index >= shop_choices.size():
			return
		var purchase_result: Dictionary = battle.purchase_shop_choice(choice_index)
		if not bool(purchase_result.get("success", false)):
			_set_status(str(purchase_result.get("message", "Could not buy upgrade.")))
			return
		_set_status("Upgraded %s (+%d Power, +%d Health) for %s points. Points left: %s." % [
			str(purchase_result.get("title", "card")),
			int(purchase_result.get("power_gain", 0)),
			int(purchase_result.get("health_gain", 0)),
			_format_int(int(purchase_result.get("cost", 0))),
			_format_int(int(purchase_result.get("points_left", 0)))
		])
		_enter_shop_phase()
		return
	if choice_index < 0 or choice_index >= next_choices.size():
		return
	var choice: Dictionary = next_choices[choice_index]
	_pending_choice = choice.duplicate(true)
	_pending_scrape_context = "next"
	var choice_url = str(choice.get("url", ""))
	_set_progress_loading_visible(true, "Loading next site...\n%s" % choice_url)
	_set_status("Loading next site %s ..." % choice_url)
	var started = false
	if battle.has_method("start_battle_from_choice_async"):
		started = bool(battle.call("start_battle_from_choice_async", choice))
	else:
		await get_tree().process_frame
		started = await battle.start_battle_from_choice(choice)
		_set_progress_loading_visible(false)
	if not started:
		_set_progress_loading_visible(false)
		_pending_scrape_context = ""
		_pending_choice.clear()
		_set_status("Could not start selected encounter. Try another choice.")
		return
	if not battle.has_method("start_battle_from_choice_async"):
		_pending_scrape_context = ""
		_enter_battle_state()
		_set_status("Traveling to %s (difficulty %d) | Deck: %d cards" % [
			str(choice.get("url", "")),
			int(choice.get("difficulty", 1)),
			battle.get_player_deck_size()
		])
		_pending_choice.clear()


func _on_skip_pressed() -> void:
	if choice_mode != "shop":
		return
	_enter_next_choice_phase()


func _enter_battle_state() -> void:
	start_panel.visible = false
	next_choices_panel.visible = false
	_set_progress_loading_visible(false)
	main_menu_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _show_start_menu() -> void:
	start_panel.visible = true
	next_choices_panel.visible = false
	_set_progress_loading_visible(false)
	main_menu_layer.mouse_filter = Control.MOUSE_FILTER_PASS
	choice_mode = ""
	skip_button.visible = false
	_reset_choice_buttons()


func _show_next_choices() -> void:
	start_panel.visible = false
	next_choices_panel.visible = true
	main_menu_layer.mouse_filter = Control.MOUSE_FILTER_PASS
	choice_mode = "next"
	skip_button.visible = false
	choices_title_label.text = "CHOOSE NEXT SITE"
	choices_prompt_label.text = "Enemy defeated. Pick one of these links to continue."
	_refresh_choice_buttons()


func _show_reward_choices() -> void:
	start_panel.visible = false
	next_choices_panel.visible = true
	main_menu_layer.mouse_filter = Control.MOUSE_FILTER_PASS
	choice_mode = "reward"
	skip_button.visible = false
	choices_title_label.text = "CHOOSE REWARD CARD"
	choices_prompt_label.text = "Pick one card from the defeated enemy to add to your deck."
	_refresh_choice_buttons()


func _show_shop_choices() -> void:
	start_panel.visible = false
	next_choices_panel.visible = true
	main_menu_layer.mouse_filter = Control.MOUSE_FILTER_PASS
	choice_mode = "shop"
	skip_button.visible = true
	skip_button.text = "SKIP SHOP / CONTINUE"
	choices_title_label.text = "CARD UPGRADE SHOP"
	choices_prompt_label.text = "Spend points to upgrade deck cards before the next battle."
	_refresh_choice_buttons()


func _enter_shop_phase() -> void:
	shop_choices = battle.roll_shop_choices(choice_buttons.size())
	if shop_choices.is_empty():
		_enter_next_choice_phase()
		return
	_show_shop_choices()
	var game_manager = get_node_or_null("/root/GameManager")
	var points = int(game_manager.get("run_points")) if game_manager != null else 0
	_set_status("Shop open. Points available: %s. Buy upgrades or skip to continue." % _format_int(maxi(0, points)))


func _enter_next_choice_phase() -> void:
	if next_choices.is_empty():
		_show_start_menu()
		_set_status("No next links available. Enter a new URL to continue.")
		return
	_show_next_choices()
	_set_status("Choose the next site.")


func _refresh_choice_buttons() -> void:
	var active_choices: Array = []
	if choice_mode == "reward":
		active_choices = reward_choices
	elif choice_mode == "shop":
		active_choices = shop_choices
	else:
		active_choices = next_choices
	for i in range(choice_buttons.size()):
		var button: Button = choice_buttons[i]
		if i >= active_choices.size():
			button.disabled = true
			button.text = "Choice %d unavailable" % (i + 1)
			continue
		var choice: Dictionary = active_choices[i]
		if choice_mode == "reward":
			button.disabled = false
			button.text = "%d) %s | P:%d H:%d" % [
				i + 1,
				str(choice.get("title", "Unknown Card")),
				int(choice.get("power", 0)),
				int(choice.get("health", 0))
			]
		elif choice_mode == "shop":
			var affordable = bool(choice.get("affordable", false))
			button.disabled = not affordable
			button.text = "%d) %s | +P:%d +H:%d | Cost %s%s" % [
				i + 1,
				str(choice.get("title", "Unknown Card")),
				int(choice.get("power_gain", 0)),
				int(choice.get("health_gain", 0)),
				_format_int(int(choice.get("cost", 0))),
				"" if affordable else " (need more points)"
			]
		else:
			button.disabled = false
			button.text = "%d) %s | diff %d" % [
				i + 1,
				str(choice.get("url", "")),
				int(choice.get("difficulty", 1))
			]


func _reset_choice_buttons() -> void:
	for i in range(choice_buttons.size()):
		var button: Button = choice_buttons[i]
		button.disabled = true
		button.text = "Choice %d unavailable" % (i + 1)


func _start_from_game_manager_payload() -> bool:
	var game_manager = get_node_or_null("/root/GameManager")
	if game_manager == null:
		return false
	var payload_variant = game_manager.get("current_web_data")
	if typeof(payload_variant) != TYPE_DICTIONARY:
		return false
	var payload: Dictionary = payload_variant
	if payload.is_empty():
		return false

	var source_url = str(game_manager.get("target_url")).strip_edges()
	if source_url == "":
		source_url = str(payload.get("url", "")).strip_edges()
	var loaded_difficulty = int(game_manager.get("current_difficulty"))
	if loaded_difficulty <= 0:
		loaded_difficulty = 1
	battle.reset_player_deck()
	battle.set_battle_difficulty(maxi(1, loaded_difficulty))
	reward_choices.clear()
	shop_choices.clear()
	next_choices.clear()

	var started = battle.start_battle_from_payload(payload, source_url)
	game_manager.set("current_web_data", {})
	if not started:
		return false

	_enter_battle_state()
	_set_status("Battle started from %s" % source_url)
	return true


func _set_status(message: String) -> void:
	status_label.text = "Status: %s" % message


func _set_progress_loading_visible(visible: bool, label_text: String = "Loading next site...") -> void:
	if progress_loading_overlay == null:
		return
	progress_loading_overlay.visible = visible
	if progress_loading_label != null:
		progress_loading_label.text = label_text


func _format_int(value: int) -> String:
	var is_negative = value < 0
	var digits = str(abs(value))
	var out = ""
	while digits.length() > 3:
		out = "," + digits.substr(digits.length() - 3, 3) + out
		digits = digits.substr(0, digits.length() - 3)
	out = digits + out
	return "-" + out if is_negative else out
