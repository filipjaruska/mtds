extends Control
class_name PlayingCardView
## A playing card (int encoding in PlayingCards). -1 shows the back.

const SCENE := "res://src/ui/library/playing_card.tscn"
const SUIT_ICONS := [
	preload("res://src/assets/cards/suits/spades (tmp).png"),
	preload("res://src/assets/cards/suits/hearts (tmp).png"),
	preload("res://src/assets/cards/suits/diamonds (tmp).png"),
	preload("res://src/assets/cards/suits/clubs (tmp).png"),
]
@export var red: Color = Color("d62828")
@export var black: Color = Color("1c1c22")

var card := -1 # -1 = face down

@onready var _face: Control = $Face
@onready var _rank: Label = $Face/Rank
@onready var _suit: TextureRect = $Face/Suit
@onready var _back: Control = $Back

static func create() -> PlayingCardView:
	return load(SCENE).instantiate()

## No animation.
func show_card(value: int) -> void:
	card = value
	var face_up := value >= 0
	_face.visible = face_up
	_back.visible = not face_up
	if not face_up:
		return
	_rank.text = PlayingCards.RANKS[PlayingCards.rank_of(value)]
	_rank.add_theme_color_override("font_color", red if PlayingCards.is_red(value) else black)
	_suit.texture = SUIT_ICONS[PlayingCards.suit_of(value)]

func flip_to(value: int, delay: float = 0.0) -> void:
	if value == card:
		return
	var tween := create_tween()
	tween.tween_interval(delay)
	tween.tween_property(self, "scale:x", 0.0, 0.12).set_ease(Tween.EASE_IN)
	tween.tween_callback(show_card.bind(value))
	tween.tween_property(self, "scale:x", 1.0, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
