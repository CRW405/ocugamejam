extends Control

@onready var status_label = $CenterContainer/VBoxContainer/Label

func _ready() -> void:
	if GameManager.target_url.is_empty():
		_handle_error("No URL provided.")
		return
	
	status_label.text = "Downloading Data from:\n" + GameManager.target_url
	# Wait one frame for the UI to actually draw before freezing for the script
	await get_tree().process_frame
	await start_the_scrape()

func start_the_scrape() -> void:
	var json_data: Dictionary = await WebScraper.scrape_url(GameManager.target_url)

	if json_data.is_empty():
		await _handle_error("Failed to fetch website data.")
		return

	GameManager.current_web_data = json_data
	# Data ready! Go to the main battle scene.
	status_label.text = "Battle Starting...\nPreparing encounter..."
	await get_tree().create_timer(0.5).timeout
	get_tree().change_scene_to_file("res://main.tscn")

func _handle_error(msg: String) -> void:
	status_label.text = msg
	await get_tree().create_timer(2.0).timeout
	get_tree().change_scene_to_file("res://transitions/MainMenu.tscn")
