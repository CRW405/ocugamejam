extends Node

class_name EnemyFactory

const EnemyScript = preload("res://entities/enemy/Enemy.gd")

static func create_enemy_from_json(json_str: String, diff: int):
	var data = parse_enemy_data(json_str)
	if data.is_empty():
		return null
	return new_enemy(data, diff)

static func parse_enemy_data(json_str: String) -> Dictionary:
	var parsed_data = JSON.parse_string(json_str)
	if parsed_data == null or not (parsed_data is Dictionary):
		push_error("Failed to parse enemy data.")
		return {}
	return parsed_data

static func new_enemy(data: Dictionary, diff: int):
	var html_data: Dictionary = data.get("html", {})
	var title = str(data.get("title", html_data.get("title", "Unknown Enemy")))
	var html_size = int(data.get("html_size", html_data.get("file_size", 0)))
	var css_size = int(data.get("css_size", _sum_resource_size(data.get("css", []))))
	var js_size = int(data.get("js_size", _sum_resource_size(data.get("js", []))))
	var source = str(data.get("source", data.get("url", "")))
	var links = _normalize_links(data, html_data)
	var fragments = _normalize_fragments(data.get("fragments", []), source)
	fragments.append_array(_normalize_resource_cards(data.get("css", []), "css", source))
	fragments.append_array(_normalize_resource_cards(data.get("js", []), "js", source))
	fragments.append_array(_normalize_resource_cards(data.get("images", []), "image", source))

	return EnemyScript.new(title, html_size, css_size, js_size, diff, source, links, fragments)

static func _sum_resource_size(resources: Variant) -> int:
	var total = 0
	if resources is Array:
		for resource in resources:
			if resource is Dictionary:
				total += int(resource.get("size", 0))
	return total

static func _normalize_links(data: Dictionary, html_data: Dictionary) -> Array:
	if data.get("links", null) is Array:
		return data["links"].duplicate()
	if html_data.get("links", null) is Array:
		return html_data["links"].duplicate()
	return []

static func _normalize_fragments(raw_fragments: Variant, source: String) -> Array:
	var fragments: Array = []
	if raw_fragments is Array:
		for fragment in raw_fragments:
			if fragment is Dictionary:
				fragments.append(_normalize_fragment_data(fragment, "html", source))
			else:
				fragments.append(_fragment_to_card_data("html", str(fragment), source))
	elif raw_fragments is Dictionary:
		for key in raw_fragments.keys():
			var fragment_type = _normalize_fragment_type(str(key))
			var group = raw_fragments[key]
			if group is Array:
				for fragment in group:
					fragments.append(_fragment_to_card_data(fragment_type, str(fragment), source))
	return fragments

static func _normalize_fragment_data(fragment_data: Dictionary, fallback_type: String, source: String) -> Dictionary:
	var normalized = fragment_data.duplicate()
	var fragment_type = _normalize_fragment_type(str(normalized.get("type", fallback_type)))
	var content = str(normalized.get("content", normalized.get("raw", "")))
	if content == "" and normalized.has("html"):
		content = str(normalized["html"])

	normalized["type"] = fragment_type
	normalized["content"] = content
	normalized["size"] = int(normalized.get("size", content.length()))
	normalized["source"] = str(normalized.get("source", source))
	normalized["title"] = str(normalized.get("title", "%s Fragment" % fragment_type.to_upper()))
	return normalized

static func _fragment_to_card_data(fragment_type: String, content: String, source: String) -> Dictionary:
	return {
		"title": "%s Fragment" % fragment_type.to_upper(),
		"content": content,
		"size": content.length(),
		"type": fragment_type,
		"source": source
	}

static func _normalize_resource_cards(raw_resources: Variant, fallback_type: String, source: String) -> Array:
	var cards: Array = []
	if raw_resources is Array:
		for resource in raw_resources:
			if resource is Dictionary:
				var url = str(resource.get("url", ""))
				cards.append({
					"title": str(resource.get("name", "%s Resource" % fallback_type.to_upper())),
					"content": url,
					"size": int(resource.get("size", url.length())),
					"type": fallback_type,
					"source": url if url != "" else source
				})
	return cards

static func _normalize_fragment_type(fragment_type: String) -> String:
	match fragment_type.to_lower().strip_edges():
		"div", "divs":
			return "div"
		"p", "ps", "paragraph", "paragraphs":
			return "p"
		"list", "lists", "ul", "ol":
			return "list"
		"span", "spans":
			return "span"
		"css":
			return "css"
		"js":
			return "js"
		"image", "img":
			return "image"
		_:
			return "html"
