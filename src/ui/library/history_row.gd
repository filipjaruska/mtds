extends PanelContainer
class_name HistoryRow
## One row of the profile's match history (or its header).

@onready var _result: Label = $Columns/Result
@onready var _mode: Label = $Columns/Mode
@onready var _kills: Label = $Columns/Kills
@onready var _deaths: Label = $Columns/Deaths
@onready var _damage: Label = $Columns/Damage
@onready var _xp: Label = $Columns/Xp
@onready var _date: Label = $Columns/Date

func show_header() -> void:
	theme_type_variation = &"ScoreHeader"
	custom_minimum_size.y = 0
	_set_texts(["Result", "Mode", "Kills", "Deaths", "Damage", "XP", "Date"])
	for label in _labels():
		label.theme_type_variation = &"CaptionLabel"
		label.uppercase = true
		label.remove_theme_color_override("font_color")

func show_match(entry: Dictionary, alternate: bool) -> void:
	theme_type_variation = &"ScoreRowAlt" if alternate else &"ScoreRow"
	_set_texts([str(entry.get("result", "?")), str(entry.get("mode", "")), str(entry.get("kills", 0)),
		str(entry.get("deaths", 0)), str(entry.get("damage", "–")), "+%d" % int(entry.get("xp", 0)),
		str(entry.get("date", ""))])
	var won: bool = entry.get("outcome", "") == "win" or entry.get("result", "") == "Victory"
	_result.add_theme_color_override("font_color", UiPalette.ACCENT if won else UiPalette.TEXT)
	_xp.add_theme_color_override("font_color", UiPalette.ACCENT)

func _labels() -> Array[Label]:
	return [_result, _mode, _kills, _deaths, _damage, _xp, _date]

func _set_texts(texts: Array) -> void:
	var labels := _labels()
	for i in labels.size():
		labels[i].text = texts[i]
