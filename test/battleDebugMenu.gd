extends Control

@export var battle_path: NodePath = NodePath("../Battle")

var battle = null
var next_choices: Array = []

@onready var url_input: LineEdit = $DebugPanel/Margin/VBox/UrlRow/UrlInput
@onready var difficulty_input: SpinBox = $DebugPanel/Margin/VBox/DifficultyRow/DifficultyInput
@onready var start_url_button: Button = $DebugPanel/Margin/VBox/UrlRow/StartUrlButton
@onready var sample_button: Button = $DebugPanel/Margin/VBox/ButtonRow/SampleButton
@onready var add_player_button: Button = $DebugPanel/Margin/VBox/ButtonRow/AddPlayerButton
@onready var add_enemy_button: Button = $DebugPanel/Margin/VBox/ButtonRow/AddEnemyButton
@onready var roll_choices_button: Button = $DebugPanel/Margin/VBox/NextChoicesButton
@onready var choice_buttons: Array = [
	$DebugPanel/Margin/VBox/ChoiceButtons/Choice1Button,
	$DebugPanel/Margin/VBox/ChoiceButtons/Choice2Button,
	$DebugPanel/Margin/VBox/ChoiceButtons/Choice3Button
]
@onready var status_label: Label = $DebugPanel/Margin/VBox/StatusLabel


func _ready() -> void:
	battle = get_node_or_null(battle_path)
	start_url_button.pressed.connect(_on_start_url_pressed)
	sample_button.pressed.connect(_on_sample_pressed)
	add_player_button.pressed.connect(_on_add_player_pressed)
	add_enemy_button.pressed.connect(_on_add_enemy_pressed)
	roll_choices_button.pressed.connect(_on_roll_next_choices_pressed)
	for i in range(choice_buttons.size()):
		choice_buttons[i].pressed.connect(_on_choice_button_pressed.bind(i))
	difficulty_input.value_changed.connect(_on_difficulty_changed)
	url_input.text = "https://example.com"
	difficulty_input.value = 1
	_apply_selected_difficulty(_get_battle_node())
	_refresh_choice_buttons()
	_set_status("Ready. Enter a URL or load sample battle.")


func _on_start_url_pressed() -> void:
	var url = url_input.text.strip_edges()
	if url == "":
		_set_status("Enter a URL before starting a battle.")
		return
	_set_status("Starting battle from %s ..." % url)
	_start_battle_from_url.call_deferred(url)


func _start_battle_from_url(url: String) -> void:
	var target_battle = _get_battle_node()
	if target_battle == null:
		_set_status("Could not find Battle node at %s." % String(battle_path))
		return
	_apply_selected_difficulty(target_battle)
	if not target_battle.has_method("start_battle_from_url"):
		_set_status("Battle scene is missing start_battle_from_url().")
		return
	var started = await target_battle.start_battle_from_url(url)
	if started:
		next_choices.clear()
		_refresh_choice_buttons()
		_set_status("Started new battle from %s" % url)
	else:
		_set_status("Failed to start battle from URL. Check battle log.")


func _on_sample_pressed() -> void:
	var target_battle = _get_battle_node()
	if target_battle == null:
		_set_status("Could not find Battle node at %s." % String(battle_path))
		return
	_apply_selected_difficulty(target_battle)
	if not target_battle.has_method("start_sample_battle"):
		_set_status("Battle scene is missing start_sample_battle().")
		return
	var started = target_battle.start_sample_battle()
	if started:
		next_choices.clear()
		_refresh_choice_buttons()
		_set_status("Loaded sample battle.")
	else:
		_set_status("Failed to load sample battle.")


func _on_add_player_pressed() -> void:
	_add_fragment_to_hand("player")


func _on_add_enemy_pressed() -> void:
	_add_fragment_to_hand("enemy")


func _add_fragment_to_hand(owner: String) -> void:
	var target_battle = _get_battle_node()
	if target_battle == null:
		_set_status("Could not find Battle node at %s." % String(battle_path))
		return
	_apply_selected_difficulty(target_battle)
	if not target_battle.has_method("add_random_fragment_card_to_hand"):
		_set_status("Battle scene is missing add_random_fragment_card_to_hand().")
		return
	var added = target_battle.add_random_fragment_card_to_hand(owner)
	if added:
		_set_status("Added random fragment card to %s hand." % owner)
	else:
		_set_status("Could not add random fragment card to %s hand." % owner)


func _set_status(message: String) -> void:
	status_label.text = "Status: %s" % message


func _get_battle_node():
	if battle == null:
		battle = get_node_or_null(battle_path)
	return battle


func _on_difficulty_changed(_value: float) -> void:
	var target_battle = _get_battle_node()
	_apply_selected_difficulty(target_battle)
	_set_status("Difficulty set to %d. Enemy cards will spawn as 4 + difficulty." % int(difficulty_input.value))


func _on_roll_next_choices_pressed() -> void:
	var target_battle = _get_battle_node()
	if target_battle == null:
		_set_status("Could not find Battle node at %s." % String(battle_path))
		return
	_apply_selected_difficulty(target_battle)
	if not target_battle.has_method("get_next_battle_choices"):
		_set_status("Battle scene is missing get_next_battle_choices().")
		return

	next_choices = target_battle.get_next_battle_choices(3)
	_refresh_choice_buttons()
	if next_choices.is_empty():
		_set_status("No link choices available from current enemy.")
	else:
		_set_status("Rolled 3 next encounter choices. Pick one to continue.")


func _on_choice_button_pressed(choice_index: int) -> void:
	if choice_index < 0 or choice_index >= next_choices.size():
		return
	var choice: Dictionary = next_choices[choice_index]
	var next_diff = int(choice.get("difficulty", int(difficulty_input.value)))
	difficulty_input.value = float(next_diff)
	_set_status("Starting selected encounter choice %d ..." % (choice_index + 1))
	_start_battle_from_choice.call_deferred(choice)


func _start_battle_from_choice(choice: Dictionary) -> void:
	var target_battle = _get_battle_node()
	if target_battle == null:
		_set_status("Could not find Battle node at %s." % String(battle_path))
		return

	var started = false
	if target_battle.has_method("start_battle_from_choice"):
		started = await target_battle.start_battle_from_choice(choice)
	elif target_battle.has_method("start_battle_from_url"):
		_apply_selected_difficulty(target_battle)
		started = await target_battle.start_battle_from_url(str(choice.get("url", "")))

	if started:
		next_choices.clear()
		_refresh_choice_buttons()
		_set_status("Loaded selected encounter: %s (difficulty %d)" % [
			str(choice.get("url", "")),
			int(choice.get("difficulty", int(difficulty_input.value)))
		])
	else:
		_set_status("Failed to load selected encounter choice.")


func _refresh_choice_buttons() -> void:
	for i in range(choice_buttons.size()):
		var button: Button = choice_buttons[i]
		if i >= next_choices.size():
			button.disabled = true
			button.text = " Choice %d unavailable " % (i + 1)
			continue

		var choice: Dictionary = next_choices[i]
		var next_diff = int(choice.get("difficulty", int(difficulty_input.value)))
		var modifier = int(choice.get("modifier", next_diff - int(difficulty_input.value)))
		var modifier_text = str(modifier)
		if modifier > 0:
			modifier_text = "+" + modifier_text
		button.disabled = false
		button.text = " %d) diff %d (%s) | %s " % [
			i + 1,
			next_diff,
			modifier_text,
			str(choice.get("url", ""))
		]


func _apply_selected_difficulty(target_battle) -> void:
	if target_battle == null:
		return
	var selected_diff = int(difficulty_input.value)
	if target_battle.has_method("set_battle_difficulty"):
		target_battle.set_battle_difficulty(selected_diff)
	else:
		target_battle.battle_diff = selected_diff
