extends RefCounted

class_name Enemy

const EntityCardFactory = preload("res://entities/card/CardFactory.gd")

@export var title: String
@export var html_size: int
@export var css_size: int
@export var js_size: int
@export var health: int
@export var power: int
@export var diff_mod: int
@export var source: String
@export var links: Array
@export var fragments: Array
@export var cards: Array

func _init(
	title: String = "",
	html_size: int = 0,
	css_size: int = 0,
	js_size: int = 0,
	diff_mod: int = 0,
	source: String = "",
	links: Array = [],
	fragments: Array = []
	):
	self.title = title
	self.html_size = html_size
	self.css_size = css_size
	self.js_size = js_size
	self.diff_mod = diff_mod
	self.source = source
	self.links = links
	self.fragments = fragments

	self.health = calc_health(self.html_size, self.diff_mod)
	self.power = calc_power(self.css_size + int(self.js_size / 2), self.diff_mod)
	self.cards = generate_cards(self.fragments, self.diff_mod)

func calc_health(html_size_value: int, diff_mod_value: int) -> int:
	var base = 10
	return base + int((html_size_value * diff_mod_value) / 100)

func calc_power(css_size_value: int, diff_mod_value: int) -> int:
	var base = 5
	return base + int((css_size_value * diff_mod_value) / 100)

func generate_cards(fragment_cards: Array, fragment_diff_mod: int) -> Array:
	var generated_cards: Array = []
	for fragment in fragment_cards:
		if fragment is Dictionary:
			generated_cards.append(EntityCardFactory.new_card(fragment, fragment_diff_mod))
	return generated_cards
