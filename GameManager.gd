extends Node
## Global game manager singleton for storing shared game state

## Current website URL being scraped
var target_url: String = ""

## Web data from current scrape
var current_web_data: Dictionary = {}

## Current player state (placeholder for future expansion)
var player_data: Dictionary = {}

## Current game difficulty
var current_difficulty: int = 1

## Starting difficulty for a new game
var starting_difficulty: int = 1

## Context for where we're loading from ("game_start" or "level_select")
var loading_context: String = "game_start"

## Selected level choice data (from LevelSelect)
var selected_choice: Dictionary = {}

## Run-scoped progression values (persist until a new run starts)
var run_points: int = 0
var run_xp: int = 0
var run_total_xp: int = 0
var run_level: int = 1
var run_started_ticks_ms: int = 0


func reset_run_progress() -> void:
	run_points = 0
	run_xp = 0
	run_total_xp = 0
	run_level = 1
	run_started_ticks_ms = Time.get_ticks_msec()


func ensure_run_timer_started() -> void:
	if run_started_ticks_ms > 0:
		return
	run_started_ticks_ms = Time.get_ticks_msec()


func get_run_elapsed_seconds() -> int:
	ensure_run_timer_started()
	var elapsed_ms = Time.get_ticks_msec() - run_started_ticks_ms
	return maxi(0, int(floor(float(elapsed_ms) / 1000.0)))


func get_run_elapsed_msec() -> int:
	ensure_run_timer_started()
	return maxi(0, Time.get_ticks_msec() - run_started_ticks_ms)


func xp_required_for_next_level(level: int = run_level) -> int:
	var safe_level = maxi(1, level)
	return 1000 + (safe_level * 700)


func xp_required_for_levels(levels_to_gain: int, start_level: int = run_level, start_xp: int = run_xp) -> int:
	var target_levels = maxi(0, levels_to_gain)
	if target_levels <= 0:
		return 0

	var projected_level = maxi(1, start_level)
	var carried_xp = maxi(0, start_xp)
	var total_required = 0

	for _i in range(target_levels):
		var xp_to_next = maxi(0, xp_required_for_next_level(projected_level) - carried_xp)
		total_required += xp_to_next
		projected_level += 1
		carried_xp = 0
	return total_required


func add_xp_for_levels(levels_to_gain: int, extra_xp: int = 0) -> Dictionary:
	var xp_for_levels = xp_required_for_levels(levels_to_gain, run_level, run_xp)
	var xp_total = maxi(0, xp_for_levels + maxi(0, extra_xp))
	return add_xp(xp_total)


func add_points(amount: int) -> int:
	if amount <= 0:
		return run_points
	run_points += amount
	return run_points


func spend_points(amount: int) -> bool:
	if amount <= 0:
		return true
	if run_points < amount:
		return false
	run_points -= amount
	return true


func add_xp(amount: int) -> Dictionary:
	if amount <= 0:
		return {
			"xp_added": 0,
			"levels_gained": 0,
			"level": run_level,
			"xp": run_xp,
			"total_xp": run_total_xp,
			"xp_to_next": xp_required_for_next_level()
		}

	run_xp += amount
	run_total_xp += amount
	var levels_gained = 0
	var next_needed = xp_required_for_next_level()
	while run_xp >= next_needed:
		run_xp -= next_needed
		run_level += 1
		levels_gained += 1
		next_needed = xp_required_for_next_level()

	return {
		"xp_added": amount,
		"levels_gained": levels_gained,
		"level": run_level,
		"xp": run_xp,
		"total_xp": run_total_xp,
		"xp_to_next": next_needed
	}


func _ready() -> void:
	# Ensure this node persists across scene changes
	set_name("GameManager")
