extends Node

@export var health: int = 10
@export var power: int = 5
@export var hand: Array = []
@export var hand_size: int = 3

func _init(health: int = 10, power: int = 5, hand_size: int = 3):
	self.health = health
	self.power = power
	self.hand_size = hand_size
	self.hand = create_starting_hand(hand_size, 1)

func create_starting_hand(size: int, parent_mod: int = 1) -> Array:
	var rand_num = randi() % 11
	var safe_parent_mod = maxi(1, parent_mod)
	var power_bonus = maxi(0, power)
	var health_bonus = maxi(0, health)
	var starter_cards: Array = [
		{
			"title": "Basic HTML Card",
			"content": "<p>This is a basic HTML card.</p>",
			"size": 50+rand_num,
			"type": "html",
			"source": "starter_pack"
		},
		{
			"title": "Basic CSS Card",
			"content": "body { background-color: lightblue; }",
			"size": 50+rand_num,
			"type": "css",
			"source": "starter_pack"
		},
		{
			"title": "Basic JS Card",
			"content": "console.log('Hello, world!');",
			"size": 50+rand_num,
			"type": "js",
			"source": "starter_pack"
		}
	]

	var starting_hand: Array = []
	for i in range(size):
		var card_data = starter_cards[i % starter_cards.size()]
		var card = CardFactory.new_card(card_data, safe_parent_mod)
		card.power = maxi(1, int(card.power) + power_bonus)
		card.health = maxi(1, int(card.health) + health_bonus)
		starting_hand.append(card)
	hand = starting_hand
	return starting_hand
