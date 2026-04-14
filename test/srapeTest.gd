extends Control

@onready var title_label: Label = $MainVBox/TitleLabel
@onready var content_label: RichTextLabel = $MainVBox/ContentScroll/ContentLabel
@onready var next_button: Button = $MainVBox/NavBar/NextButton
@onready var prev_button: Button = $MainVBox/NavBar/PrevButton
@onready var url_input: LineEdit = $MainVBox/URLBar/URLInput
@onready var scrape_button: Button = $MainVBox/URLBar/ScrapeButton
@onready var category_label: Label = $MainVBox/CategoryLabel

var pages: Array = []
var cur_page: int = 0

func _ready():
	scrape_button.pressed.connect(_on_scrape_pressed)
	next_button.pressed.connect(_on_next_pressed)
	prev_button.pressed.connect(_on_prev_pressed)

func _on_scrape_pressed():
	var url = url_input.text.strip_edges()
	if url == "":
		return
	category_label.text = "SCANNING..."
	scrape.call_deferred(url)

func scrape(url: String):
	var output: Array = []
	var script_path = ProjectSettings.globalize_path("res://scraper/scraper.py")
	OS.execute("python", [script_path, url], output, true, false)

	var raw_output = ""
	for line in output:
		raw_output += str(line)
	raw_output = raw_output.strip_edges()

	if raw_output == "":
		content_label.text = "Python script didn't return any data."
		return

	var parsed = JSON.parse_string(raw_output)
	if parsed == null or not (parsed is Dictionary):
		content_label.text = "Error: Invalid scraper output."
		return

	var data: Dictionary = parsed
	if data.has("error"):
		content_label.text = "Error: " + str(data.get("error", "Unknown"))
		return

	update_menu(data)

func update_menu(data: Dictionary):
	pages.clear()
	cur_page = 0

	var html_data: Dictionary = data.get("html", {})
	var html_links = html_data.get("links", [])

	pages.append({
		"cat": "HTML",
		"title": str(html_data.get("title", "No Title")),
		"content": "Size: %d bytes\nLinks: %d" % [int(html_data.get("file_size", 0)), html_links.size() if html_links is Array else 0]
	})

	for type in ["css", "js", "images"]:
		var resources = data.get(type, [])
		if resources is Array:
			for item in resources:
				if item is Dictionary:
					pages.append({
						"cat": type.to_upper(),
						"title": str(item.get("name", "Unnamed")),
						"content": "Size: %d bytes\nURL: %s" % [int(item.get("size", 0)), str(item.get("url", ""))]
					})

	var fragments = data.get("fragments", {})
	if fragments is Dictionary:
		for type in fragments.keys():
			var group = fragments[type]
			if group is Array:
				for frag in group:
					pages.append({
						"cat": "FRAG: " + str(type).to_upper(),
						"title": "Raw Element",
						"content": "[code]" + str(frag) + "[/code]"
					})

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
		return
	var page = pages[cur_page]
	category_label.text = "[ %s ] (%d/%d)" % [page.cat, cur_page + 1, pages.size()]
	title_label.text = str(page.title)
	content_label.clear()
	content_label.append_text(str(page.content))
