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
	var output: Array = []
	var script_path = ProjectSettings.globalize_path("res://scraper/scraper.py")
	
	# Run the scraper
	var exit_code = OS.execute("python", [script_path, GameManager.target_url], output, true)

	var raw_output := ""
	for line in output:
		raw_output += str(line)
	raw_output = raw_output.strip_edges()
	if raw_output == "":
		await _handle_error("Scraper returned no output.")
		return

	var parsed = JSON.parse_string(raw_output)
	if parsed == null or not (parsed is Dictionary):
		await _handle_error("Failed to parse website data.")
		return

	var json_data: Dictionary = parsed
	if json_data.has("error"):
		await _handle_error(str(json_data.get("error", "Scraper failed.")))
		return

	if exit_code != 0:
		await _handle_error("Scraper failed to connect.")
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
