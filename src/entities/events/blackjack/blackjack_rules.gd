extends RefCounted
class_name BlackjackRules
## Blackjack with no player choices: players draw to their stand-on total, the
## dealer to 17. Ties lose. A win pays one card per card in the hand, 21 pays
## BLACKJACK_CARDS. Cards are PlayingCards ints.

const DEALER := -1
const LIMIT := 21
const BLACKJACK_CARDS := 4

## Ace counts 11 here; hand_value drops it to 1 when needed.
static func card_points(card: int) -> int:
	var rank := PlayingCards.rank_of(card)
	if rank <= 8:
		return rank + 2
	return 11 if rank == 12 else 10

## Face-down cards (-1) don't count.
static func hand_value(cards: Array) -> int:
	var total := 0
	var soft_aces := 0
	for card in cards:
		if card < 0:
			continue
		total += card_points(card)
		if PlayingCards.rank_of(card) == 12:
			soft_aces += 1
	while total > LIMIT and soft_aces > 0:
		total -= 10
		soft_aces -= 1
	return total

static func is_bust(cards: Array) -> bool:
	return hand_value(cards) > LIMIT

static func should_draw(cards: Array, stand_on: int) -> bool:
	return hand_value(cards) < stand_on

static func wins(player: Array, dealer: Array) -> bool:
	if is_bust(player):
		return false
	return is_bust(dealer) or hand_value(player) > hand_value(dealer)

## -1 = lost (lose every card), otherwise cards won.
static func reward(player: Array, dealer: Array) -> int:
	if hand_value(player) == LIMIT:
		return BLACKJACK_CARDS
	return player.size() if wins(player, dealer) else -1

## Plays a whole game for `seats` players. Returns
##   players: Array of hands (Array[int]), one per seat
##   dealer:  the dealer's hand
##   wins:    Array[bool], one per seat
##   rewards: Array[int], one per seat (see reward)
##   steps:   deal order, [seat, card index, face up]. The dealer's second card
##            is dealt face down and flipped later.
static func play(seats: int, player_stand_on: int, dealer_stand_on: int, rng: RandomNumberGenerator) -> Dictionary:
	var table := {"deck": PlayingCards.new_deck(rng), "in_play": [], "steps": [], "rng": rng}
	var players: Array = []
	for seat in range(seats):
		players.append([] as Array[int])
	var dealer: Array[int] = []
	for round_number in range(2):
		for seat in range(seats):
			_deal(table, players[seat], seat, true)
		_deal(table, dealer, DEALER, round_number == 0)
	for seat in range(seats):
		while should_draw(players[seat], player_stand_on):
			_deal(table, players[seat], seat, true)
	table.steps.append([DEALER, 1, true])
	while should_draw(dealer, dealer_stand_on):
		_deal(table, dealer, DEALER, true)
	var results: Array[bool] = []
	var rewards: Array[int] = []
	for hand in players:
		results.append(wins(hand, dealer))
		rewards.append(reward(hand, dealer))
	return {"players": players, "dealer": dealer, "wins": results, "rewards": rewards, "steps": table.steps}

static func _deal(table: Dictionary, hand: Array[int], seat: int, face_up: bool) -> void:
	var drawn := PlayingCards.draw(table.deck, table.in_play, table.rng)
	table.deck = drawn.deck
	hand.append(drawn.card)
	table.in_play.append(drawn.card)
	table.steps.append([seat, hand.size() - 1, face_up])

## The hand after `shown` steps: -1 for face down, undealt cards left out.
static func showing(hand: Array, seat: int, steps: Array, shown: int) -> Array[int]:
	var faces: Array[int] = []
	for i in range(mini(shown, steps.size())):
		var step: Array = steps[i]
		if step[0] != seat or step[1] >= hand.size():
			continue
		if step[1] >= faces.size():
			faces.resize(step[1] + 1)
		faces[step[1]] = hand[step[1]] if step[2] else -1
	return faces
