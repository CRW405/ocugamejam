extends Control
## Main menu for game startup

@onready var title_label: TextureRect = $CenterContainer/VBoxContainer/Title
@onready var url_input: LineEdit = $CenterContainer/VBoxContainer/UrlInput
@onready var new_game_button: Button = $CenterContainer/VBoxContainer/NewGameButton
@onready var quit_button: Button = $CenterContainer/VBoxContainer/QuitButton

func _ready() -> void:
	new_game_button.pressed.connect(_on_new_game_pressed)
	quit_button.pressed.connect(_on_quit_pressed)

func _on_new_game_pressed() -> void:
	# Reset game state and pick a random starting URL
	var entered_url = url_input.text.strip_edges()
	GameManager.target_url = entered_url if entered_url != "" else _get_random_starting_url()
	GameManager.current_web_data = {}
	GameManager.current_difficulty = 1
	GameManager.starting_difficulty = 1
	GameManager.loading_context = "game_start"
	if GameManager.has_method("reset_run_progress"):
		GameManager.reset_run_progress()
	# Transition to LoadingScreen
	get_tree().change_scene_to_file("res://transitions/LoadingScreen.tscn")

func _on_quit_pressed() -> void:
	get_tree().quit()

func _get_random_starting_url() -> String:
	var starting_urls = [
		"https://www.godotengine.org",
		"https://www.github.com",
		"https://www.wikipedia.org",
		"https://www.reddit.com",
		"https://www.stackoverflow.com"
	]
	return starting_urls[randi() % starting_urls.size()]
