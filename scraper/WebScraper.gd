extends Node

## Pure-GDScript web scraper that replaces scraper/scraper.py.
## Fetches a URL via Godot's HTTPRequest stack and extracts the same payload
## schema the Python scraper produced, so all downstream code (EnemyFactory,
## CardFactory, Battle) works without modification.
##
## Usage (as Autoload named "WebScraper"):
##   var payload = await WebScraper.scrape_url("https://example.com")

const FALLBACK_URLS: Array = [
	"https://godotengine.org",
	"https://github.com",
	"https://wikipedia.org",
]

const MAX_RESOURCES_PER_TYPE: int = 18
const MAX_HTML_LINKS: int = 160
const MAX_DIVS: int = 10
const MAX_PS: int = 10
const MAX_LISTS: int = 5
const RESOURCE_BUDGET_MSEC: int = 6000

var _http: AwaitableHTTPRequest


func _ready() -> void:
	_http = AwaitableHTTPRequest.new()
	_http.use_threads = true
	add_child(_http)


## Fetch [param url] and return a payload Dictionary matching the scraper.py schema.
## On network failure the scraper falls back to a random fallback URL.
## Returns an empty Dictionary on unrecoverable error.
func scrape_url(url: String) -> Dictionary:
	var target: String = url.strip_edges()
	if target == "":
		push_error("WebScraper: no URL provided")
		return {}

	var resp: HTTPResult = await _http.async_request(target)
	var fallback_used := false
	var scraped_url := target

	if not resp.success() or not resp.status_ok():
		scraped_url = _pick_fallback(target)
		fallback_used = true
		resp = await _http.async_request(scraped_url)
		if not resp.success() or not resp.status_ok():
			push_error("WebScraper: failed to fetch target and fallback URL")
			return {}

	var html := resp.body_as_string()
	var html_size := resp.bytes.size()

	var payload := await _build_payload(scraped_url, html, html_size)

	if fallback_used:
		payload["requested_url"] = target
		payload["fallback_used"] = true

	return payload


# ---------------------------------------------------------------------------
# Payload builder
# ---------------------------------------------------------------------------

func _build_payload(base_url: String, html: String, html_size: int) -> Dictionary:
	var title := _extract_title(html)
	var links := _extract_links(html, base_url)
	var css_urls := _extract_css_urls(html, base_url)
	var js_urls := _extract_js_urls(html, base_url)
	var img_urls := _extract_img_urls(html, base_url)
	var fragments := _extract_fragments(html)

	var css_resources := await _fetch_resources(css_urls)
	var js_resources := await _fetch_resources(js_urls)
	var img_resources := await _fetch_resources(img_urls)

	return {
		"url": base_url,
		"html": {
			"file_size": html_size,
			"title": title,
			"links": links,
		},
		"css": css_resources,
		"js": js_resources,
		"images": img_resources,
		"fragments": fragments,
	}


# ---------------------------------------------------------------------------
# HEAD requests — reuse the same node serially, honour time budget
# ---------------------------------------------------------------------------

func _fetch_resources(urls: Array) -> Array:
	var results: Array = []
	var budget_start := Time.get_ticks_msec()
	for url in urls:
		if Time.get_ticks_msec() - budget_start > RESOURCE_BUDGET_MSEC:
			break
		if results.size() >= MAX_RESOURCES_PER_TYPE:
			break
		var r = await _http.async_request(url, PackedStringArray(), HTTPClient.METHOD_HEAD)
		var size := 0
		if r.success():
			size = int(r.headers.get("content-length", "0"))
		results.append({
			"name": _filename_from_url(url),
			"size": size,
			"url": url,
		})
	return results


# ---------------------------------------------------------------------------
# HTML parsing helpers (RegEx-based)
# ---------------------------------------------------------------------------

func _extract_title(html: String) -> String:
	var re := RegEx.new()
	re.compile("(?i)<title[^>]*>([^<]+)</title>")
	var m := re.search(html)
	if m:
		return m.get_string(1).strip_edges()
	return "No Title"


func _extract_links(html: String, base_url: String) -> Array:
	var re := RegEx.new()
	re.compile("href=[\"']([^\"'#][^\"']*)[\"']")
	var seen: Dictionary = {}
	var links: Array = []
	for m in re.search_all(html):
		if links.size() >= MAX_HTML_LINKS:
			break
		var href := m.get_string(1).strip_edges()
		var resolved := _resolve_url(base_url, href)
		if resolved != "" and not seen.has(resolved):
			seen[resolved] = true
			links.append(resolved)
	return links


func _extract_css_urls(html: String, base_url: String) -> Array:
	# Match both attribute orderings: rel before href, and href before rel
	var patterns := [
		"(?i)<link[^>]+rel=[\"']stylesheet[\"'][^>]+href=[\"']([^\"']+)[\"']",
		"(?i)<link[^>]+href=[\"']([^\"']+)[\"'][^>]+rel=[\"']stylesheet[\"']",
	]
	return _extract_urls_by_patterns(html, base_url, patterns)


func _extract_js_urls(html: String, base_url: String) -> Array:
	var re := RegEx.new()
	re.compile("(?i)<script[^>]+src=[\"']([^\"']+)[\"']")
	return _collect_unique_urls(re.search_all(html), base_url)


func _extract_img_urls(html: String, base_url: String) -> Array:
	var re := RegEx.new()
	re.compile("(?i)<img[^>]+src=[\"']([^\"']+)[\"']")
	return _collect_unique_urls(re.search_all(html), base_url)


func _extract_urls_by_patterns(html: String, base_url: String, patterns: Array) -> Array:
	var seen: Dictionary = {}
	var urls: Array = []
	for pattern in patterns:
		var re := RegEx.new()
		re.compile(pattern)
		for m in re.search_all(html):
			var resolved := _resolve_url(base_url, m.get_string(1).strip_edges())
			if resolved != "" and not seen.has(resolved):
				seen[resolved] = true
				urls.append(resolved)
	return urls


func _collect_unique_urls(matches: Array, base_url: String) -> Array:
	var seen: Dictionary = {}
	var urls: Array = []
	for m in matches:
		var resolved := _resolve_url(base_url, m.get_string(1).strip_edges())
		if resolved != "" and not seen.has(resolved):
			seen[resolved] = true
			urls.append(resolved)
	return urls


func _extract_fragments(html: String) -> Dictionary:
	return {
		"divs": _extract_tag_fragments(html, "div", MAX_DIVS),
		"ps": _extract_tag_fragments(html, "p", MAX_PS),
		"lists": _extract_list_fragments(html, MAX_LISTS),
	}


## Extract up to [param max_count] outer occurrences of [param tag].
## Uses a simple character-walk to handle one level of self-nesting.
func _extract_tag_fragments(html: String, tag: String, max_count: int) -> Array:
	var fragments: Array = []
	var open_tag := "<" + tag
	var close_tag := "</" + tag + ">"
	var html_lower := html.to_lower()
	var search_from := 0

	while fragments.size() < max_count:
		var start := html_lower.find(open_tag, search_from)
		if start == -1:
			break
		# find the matching close tag (skip one level of nesting)
		var depth := 1
		var pos := html_lower.find(">", start) + 1
		while depth > 0 and pos < html_lower.length():
			var next_open := html_lower.find(open_tag, pos)
			var next_close := html_lower.find(close_tag, pos)
			if next_close == -1:
				break
			if next_open != -1 and next_open < next_close:
				depth += 1
				pos = html_lower.find(">", next_open) + 1
			else:
				depth -= 1
				if depth == 0:
					var end := next_close + close_tag.length()
					fragments.append(html.substr(start, end - start))
					search_from = end
					break
				else:
					pos = next_close + close_tag.length()
		if depth != 0:
			# Could not find matching close tag; skip past the open tag
			search_from = start + open_tag.length()

	return fragments


func _extract_list_fragments(html: String, max_count: int) -> Array:
	var fragments: Array = []
	for tag in ["ul", "ol"]:
		if fragments.size() >= max_count:
			break
		var remaining := max_count - fragments.size()
		fragments.append_array(_extract_tag_fragments(html, tag, remaining))
	return fragments


# ---------------------------------------------------------------------------
# URL utilities
# ---------------------------------------------------------------------------

## Resolve a potentially-relative URL against a base URL (mirrors Python urljoin).
func _resolve_url(base: String, relative: String) -> String:
	if relative == "":
		return ""
	# Already absolute
	if relative.begins_with("http://") or relative.begins_with("https://"):
		return relative
	# Protocol-relative
	if relative.begins_with("//"):
		var scheme := base.substr(0, base.find("//"))
		return scheme + relative
	# Root-relative
	if relative.begins_with("/"):
		var origin := _get_origin(base)
		return origin + relative
	# Fragment or query only — skip
	if relative.begins_with("#") or relative.begins_with("?"):
		return ""
	# Relative path
	var dir := _get_directory(base)
	return dir + relative


func _get_origin(url: String) -> String:
	# Returns scheme + "://" + host, e.g. "https://example.com"
	var parts := url.split("/")
	if parts.size() >= 3:
		return parts[0] + "//" + parts[2]
	return url


func _get_directory(url: String) -> String:
	var last_slash := url.rfind("/")
	if last_slash > 8:  # past "https://"
		return url.substr(0, last_slash + 1)
	return url + "/"


func _filename_from_url(url: String) -> String:
	var path := url.split("?")[0]  # strip query string
	var parts := path.split("/")
	var name := parts[-1] if parts.size() > 0 else ""
	return name if name != "" else "index.html"


func _pick_fallback(failed_url: String) -> String:
	var eligible: Array = []
	for u in FALLBACK_URLS:
		if u != failed_url:
			eligible.append(u)
	if eligible.is_empty():
		eligible = FALLBACK_URLS.duplicate()
	eligible.shuffle()
	return eligible[0]
