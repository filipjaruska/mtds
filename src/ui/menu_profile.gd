extends Control
## Profile: stats on the left, match history on the right.

const HISTORY_ROW := preload("res://src/ui/library/history_row.tscn")

@onready var _player_name: Label = %PlayerName
@onready var _level_label: Label = %LevelLabel
@onready var _xp_bar: ProgressBar = %XpBar
@onready var _xp_label: Label = %XpLabel
@onready var _tiles: GridContainer = %Tiles
@onready var _rows: VBoxContainer = %Rows


func _ready() -> void:
	PlayerProgress.load_progress()
	_player_name.text = GameSettings.player_name
	var standing := PlayerProgress.standing()
	_level_label.text = "Level %d" % standing.level
	_xp_bar.value = float(standing.into) / float(standing.needed)
	_xp_label.text = "%d / %d XP" % [standing.into, standing.needed]
	_fill_stats(PlayerProgress.totals)
	_fill_history(PlayerProgress.history)


func _fill_stats(totals: Dictionary) -> void:
	var matches := int(totals.get("matches", 0))
	var kills := int(totals.get("kills", 0))
	var deaths := int(totals.get("deaths", 0))
	var damage := int(totals.get("damage", 0))
	var seconds := int(totals.get("seconds", 0))
	var each := func(value: int) -> String: return "–" if matches == 0 else str(roundi(float(value) / matches))
	for tile in [
		[str(matches), "Matches"],
		[str(totals.get("wins", 0)), "Wins"],
		[ProgressRules.share(int(totals.get("wins", 0)), matches), "Win rate"],
		[str(kills), "Kills"],
		[str(deaths), "Deaths"],
		["–" if matches == 0 else ProgressRules.kd(kills, deaths), "K/D"],
		[str(damage), "Damage"],
		[each.call(damage), "Damage / match"],
		[str(totals.get("best_kills", 0)), "Most kills"],
		[ProgressRules.duration(seconds), "Time played"],
		["–" if matches == 0 else ProgressRules.duration(roundi(float(seconds) / matches)), "Match length"],
		[str(PlayerProgress.xp), "Total XP"],
	]:
		_tiles.add_child(_tile(tile[0], tile[1]))


func _tile(value: String, caption: String) -> Control:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"InsetPanel"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var pad := MarginContainer.new()
	for side in ["left", "right"]:
		pad.add_theme_constant_override("margin_" + side, 14)
	for side in ["top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 10)
	panel.add_child(pad)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	pad.add_child(box)
	var number := Label.new()
	number.theme_type_variation = &"HudValueLabel"
	number.text = value
	box.add_child(number)
	var label := Label.new()
	label.theme_type_variation = &"CaptionLabel"
	label.uppercase = true
	label.text = caption
	box.add_child(label)
	return panel


func _fill_history(history: Array) -> void:
	var header: HistoryRow = HISTORY_ROW.instantiate()
	_rows.add_child(header)
	header.show_header()
	var index := 0
	for entry in history:
		if not entry is Dictionary:
			continue
		var row: HistoryRow = HISTORY_ROW.instantiate()
		_rows.add_child(row)
		row.show_match(entry, index % 2 == 1)
		index += 1
	if index == 0:
		var empty := Label.new()
		empty.theme_type_variation = &"MutedLabel"
		empty.text = "No matches yet."
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.custom_minimum_size.y = 60
		empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_rows.add_child(empty)
