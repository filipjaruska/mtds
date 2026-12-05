extends PanelContainer
class_name ScoreRow
## One score table row: header, team summary or player.

@onready var _rank: Label = $Columns/Rank
@onready var _icon: TextureRect = $Columns/Icon
@onready var _name: Label = $Columns/Name
@onready var _tag: Label = $Columns/Tag
@onready var _kills: Label = $Columns/Kills
@onready var _deaths: Label = $Columns/Deaths
@onready var _damage: Label = $Columns/Damage

func show_header() -> void:
	theme_type_variation = &"ScoreHeader"
	custom_minimum_size.y = 0
	_set_texts("#", "Player", "Kills", "Deaths", "Damage")
	for label in [_rank, _name, _kills, _deaths, _damage]:
		label.theme_type_variation = &"CaptionLabel"
		label.uppercase = true
	_icon.self_modulate = Color(1, 1, 1, 0) # invisible but keeps its width
	_tag.visible = false

func show_player(row: Dictionary, color: Color, is_me: bool, alternate: bool) -> void:
	theme_type_variation = &"ScoreRowMe" if is_me else (&"ScoreRowAlt" if alternate else &"ScoreRow")
	_set_texts(str(row.rank), row.name, str(row.kills), str(row.deaths), str(row.damage))
	_rank.add_theme_color_override("font_color", UiPalette.ACCENT if row.rank == 1 else UiPalette.TEXT_DIM)
	_icon.modulate = color
	_tag.visible = is_me
	_tag.text = "YOU"

func show_team(row: Dictionary, color: Color) -> void:
	theme_type_variation = &"ScoreRowTeam"
	var box := get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	box.border_color = color
	add_theme_stylebox_override("panel", box)
	_set_texts("", "%s team" % TeamRules.NAMES[row.team], str(row.kills), str(row.deaths), str(row.damage))
	_name.uppercase = true
	_name.add_theme_color_override("font_color", color.lightened(0.25))
	_icon.self_modulate = Color(1, 1, 1, 0)
	_tag.visible = row.winning
	_tag.text = "WINNING"

func _set_texts(rank: String, player_name: String, kills: String, deaths: String, damage: String) -> void:
	_rank.text = rank
	_name.text = player_name
	_kills.text = kills
	_deaths.text = deaths
	_damage.text = damage
