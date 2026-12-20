extends CanvasLayer
## End-of-match screen: outcome, podium, score table, XP.

signal continue_pressed

const AUTO_CONTINUE_SECONDS: float = 12.0
## Continue is locked this long so a late shot click doesn't skip the screen.
const CONTINUE_GRACE_SECONDS: float = 1.0
const PODIUM_CARD := preload("res://src/ui/library/podium_card.tscn")
## How long the XP bar takes to fill with what the match earned.
const FILL_SECONDS := 1.4

@onready var continue_button: Button = %ContinueButton
@onready var timer_label: Label = %TimerLabel
@onready var _auto_bar: ProgressBar = %AutoBar
@onready var _eyebrow: Label = %Eyebrow
@onready var _title: Label = %Title
@onready var _subtitle: Label = %Subtitle
@onready var _podium: HBoxContainer = %Podium
@onready var _table: ScoreTable = %Table
@onready var _progress: Control = %Progress
@onready var _level_label: Label = %LevelLabel
@onready var _xp_bar: ProgressBar = %XpBar
@onready var _gain_label: Label = %GainLabel
@onready var _parts_label: Label = %PartsLabel
@onready var _unlocks: HBoxContainer = %Unlocks
var _shown_level := 0

var _time_remaining: float = AUTO_CONTINUE_SECONDS
var _continued: bool = false

func _ready() -> void:
	add_to_group(&"MatchResults") # music listens for this
	continue_button.pressed.connect(_on_continue_pressed)

## `earned` from PlayerProgress.finish_match; empty = nothing to show.
func setup(results: Array, earned: Dictionary = {}) -> void:
	var team_mode := GameManager.is_team_mode()
	var my_id := multiplayer.get_unique_id()
	var head := ResultsFormat.headline(results, team_mode, my_id)
	_eyebrow.text = "Match over  ·  %s" % ("Team deathmatch" if team_mode else "Deathmatch")
	_title.text = head.title
	_title.add_theme_color_override("font_color", UiPalette.ACCENT if head.outcome == "win" else UiPalette.TEXT)
	_subtitle.text = head.subtitle
	_fill_podium(results, team_mode, my_id)
	_table.show_results(results, team_mode, my_id)
	_show_progress(earned)

	_time_remaining = AUTO_CONTINUE_SECONDS
	_continued = false
	continue_button.disabled = true
	get_tree().create_timer(CONTINUE_GRACE_SECONDS).timeout.connect(func() -> void:
		if is_instance_valid(continue_button):
			continue_button.disabled = false)
	_update_timer_label()
	set_process(true)

## Level-ups on the way show their unlocks.
func _show_progress(earned: Dictionary) -> void:
	_progress.visible = not earned.is_empty()
	if earned.is_empty():
		return
	_gain_label.text = "+%d XP" % (int(earned.after) - int(earned.before))
	_gain_label.add_theme_color_override("font_color", UiPalette.ACCENT)
	var parts: PackedStringArray = []
	for part in earned.parts:
		parts.append("%s %d" % [part.what, part.xp])
	_parts_label.text = "  ·  ".join(parts)
	for child in _unlocks.get_children():
		child.queue_free()
	_shown_level = 0
	_set_bar(float(earned.before))
	var fill := create_tween()
	fill.tween_interval(0.5)
	fill.tween_method(_set_bar, float(earned.before), float(earned.after), FILL_SECONDS) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _set_bar(xp: float) -> void:
	var at := ProgressRules.level_of(PlayerProgress.SPEC, int(xp))
	_xp_bar.value = (float(at.into) + fposmod(xp, 1.0)) / float(at.needed)
	if at.level == _shown_level:
		return
	if _shown_level > 0:
		_level_label.add_theme_color_override("font_color", UiPalette.ACCENT)
		for unlock in ProgressRules.unlocked_between(PlayerProgress.SPEC, _shown_level, at.level):
			_show_unlock(unlock)
	_shown_level = at.level
	_level_label.text = "Level %d" % at.level

func _show_unlock(unlock: ColorUnlock) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var swatch := ColorRect.new()
	swatch.color = unlock.color
	swatch.custom_minimum_size = Vector2(18, 18)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(swatch)
	var label := Label.new()
	label.text = unlock.name
	label.add_theme_color_override("font_color", UiPalette.ACCENT)
	row.add_child(label)
	row.modulate.a = 0.0
	_unlocks.add_child(row)
	create_tween().tween_property(row, "modulate:a", 1.0, 0.3)

## Laid out 2nd, 1st, 3rd.
func _fill_podium(results: Array, team_mode: bool, my_id: int) -> void:
	for child in _podium.get_children():
		child.queue_free()
	var top := ResultsFormat.rows(results, false).slice(0, 3)
	for place in [2, 1, 3]:
		if place > top.size():
			continue
		var row: Dictionary = top[place - 1]
		var card: PodiumCard = PODIUM_CARD.instantiate()
		_podium.add_child(card)
		var color: Color = TeamRules.COLORS[row.team] if team_mode else ScoreTable.player_color(row.id)
		card.show_player(row, place, color, row.id == my_id)

func _process(delta: float) -> void:
	_time_remaining = maxf(0.0, _time_remaining - delta)
	_update_timer_label()
	if _time_remaining <= 0.0:
		_on_continue_pressed()

func _update_timer_label() -> void:
	timer_label.text = "Back to the lobby in %d" % [int(ceil(_time_remaining))]
	_auto_bar.value = _time_remaining / AUTO_CONTINUE_SECONDS

func _on_continue_pressed() -> void:
	if _continued:
		return
	_continued = true
	set_process(false)
	continue_pressed.emit()
