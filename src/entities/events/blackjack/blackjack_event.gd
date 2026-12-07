extends RoomGameEvent
class_name BlackjackEvent
## Blackjack room game. Rules are in BlackjackRules.

const CARD_SIZE := Vector2(30, 42) # src/ui/library/playing_card.tscn
const HAND := preload("res://src/entities/events/blackjack/blackjack_hand.tscn")
const CARD_GAP := 14.0

@export_group("Blackjack")
## Seconds between cards.
@export_range(0.1, 2.0, 0.05, "suffix:s") var deal_step_seconds: float = 0.6
## Players draw below this. 0 = keep the first two cards.
@export_range(0, 21) var player_stand_on: int = 17
## The dealer draws while under this.
@export_range(2, 21) var dealer_stand_on: int = 17
@export_group("Sounds")
@export var deal_sound: AudioStream
## Only you hear it.
@export var win_sound: AudioStream
## Only you hear it.
@export var lose_sound: AudioStream
@export_group("")

var hands: Array = []
var dealer_hand: Array[int] = []
var steps: Array = []

var _dealt_msec := 0
var _step_msec := 600
var _shown := 0
var _views: Array = [] # per hand, dealer last: {root, cards, total}

func play_game(players: int) -> Dictionary:
	var game := BlackjackRules.play(players, player_stand_on, dealer_stand_on, rng)
	var outcome: Array[int] = []
	outcome.assign(game.rewards)
	# One extra step so the dealer's total stays on screen.
	return {"results": outcome, "seconds": deal_step_seconds * (game.steps.size() + 2),
		"players": game.players, "dealer": game.dealer, "steps": game.steps, "step": deal_step_seconds}

func _game_started(game: Dictionary) -> void:
	hands = game.players
	dealer_hand.assign(game.dealer)
	steps = game.steps
	_step_msec = int(float(game.step) * 1000.0)
	_dealt_msec = Time.get_ticks_msec()
	_shown = 0
	for view in _views:
		view.root.queue_free()
	_views.clear()
	for i in range(seated.size()):
		_views.append(_hand_view(table.seat_spot(seats[i])))
	_views.append(_hand_view(table.host_spot()))

func _hand_view(spot: Vector2) -> Dictionary:
	var root: Node2D = HAND.instantiate()
	add_child(root)
	root.global_position = spot
	return {"root": root, "cards": [], "total": root.get_node("Total")}

func _game_tick() -> void:
	if steps.is_empty() or _views.is_empty() or table == null:
		return
	var due := steps.size()
	if phase == Phase.PLAYING:
		due = mini(int((Time.get_ticks_msec() - _dealt_msec) / float(maxi(_step_msec, 1))) + 1, steps.size())
	if due == _shown and _shown > 0:
		return
	_shown = due
	for i in range(_views.size()):
		var dealer := i == seated.size()
		var hand: Array = dealer_hand if dealer else hands[i]
		var faces := BlackjackRules.showing(hand, BlackjackRules.DEALER if dealer else i, steps, _shown)
		_lay_cards(_views[i], faces)
		var total: Label = _views[i].total
		var value := BlackjackRules.hand_value(faces)
		if faces.is_empty():
			total.text = ""
		elif value > BlackjackRules.LIMIT:
			total.text = "BUST"
			total.add_theme_color_override("font_color", UiPalette.BAD)
		else:
			total.text = str(value)
	_update_hud()

func _lay_cards(view: Dictionary, faces: Array[int]) -> void:
	var cards: Array = view.cards
	var root: Node2D = view.root
	var laid := cards.size()
	while cards.size() < faces.size():
		var card := PlayingCardView.create()
		root.add_child(card)
		card.position = root.to_local(table.host().global_position) - CARD_SIZE * 0.5
		cards.append(card)
		AudioManager.play_at(deal_sound, root.global_position)
	for k in range(cards.size()):
		var card: PlayingCardView = cards[k]
		var target := Vector2((k - (cards.size() - 1) * 0.5) * CARD_GAP, 0) - CARD_SIZE * 0.5
		if not card.position.is_equal_approx(target):
			create_tween().tween_property(card, "position", target, 0.18).set_ease(Tween.EASE_OUT)
		if card.card != faces[k]:
			if k < laid:
				AudioManager.play_at(deal_sound, root.global_position)
			card.flip_to(faces[k], 0.12)

func _game_over() -> void:
	_game_tick()
	for i in range(mini(seated.size(), _views.size())):
		var total: Label = _views[i].total
		total.text += "  " + result_text(results[i])
		total.add_theme_color_override("font_color", UiPalette.BAD if results[i] == LOSE_ALL else UiPalette.GOOD)
		if seated[i] == multiplayer.get_unique_id():
			AudioManager.play_flat(lose_sound if results[i] == LOSE_ALL else win_sound)

func hud_line(seat: int) -> String:
	var you := BlackjackRules.showing(hands[seat], seat, steps, _shown)
	var dealer := BlackjackRules.showing(dealer_hand, BlackjackRules.DEALER, steps, _shown)
	return "You %s  ·  Dealer %s" % [_total_text(you), _total_text(dealer)]

static func _total_text(faces: Array[int]) -> String:
	if faces.is_empty():
		return "-"
	var value := BlackjackRules.hand_value(faces)
	return "bust" if value > BlackjackRules.LIMIT else str(value)

func _game_cleared() -> void:
	for view in _views:
		view.root.queue_free()
	_views.clear()
