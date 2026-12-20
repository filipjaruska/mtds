extends Control
## Home screen: name, level and color picker.

const SWATCH_SIZE := Vector2(52, 52)

@onready var _preview: TextureRect = %Preview
@onready var _swatches: GridContainer = %Swatches
@onready var _name_edit: LineEdit = %NameEdit
@onready var _level_label: Label = %LevelLabel
@onready var _xp_bar: ProgressBar = %XpBar
@onready var _xp_label: Label = %XpLabel

var _group := ButtonGroup.new()

func _ready() -> void:
	var standing := PlayerProgress.standing()
	_level_label.text = "Level %d" % standing.level
	_xp_bar.value = float(standing.into) / float(standing.needed)
	_xp_label.text = "%d / %d XP" % [standing.into, standing.needed]
	# Old color-wheel colors or locked colors snap to the closest unlocked one.
	var color := ProgressRules.allowed_color(PlayerProgress.SPEC, GameSettings.player_color, standing.level)
	if not color.is_equal_approx(GameSettings.player_color):
		GameSettings.set_player_color(color)
	_preview.modulate = color
	_fill_swatches(standing.level, color)
	_name_edit.text = GameSettings.player_name
	_name_edit.text_submitted.connect(func(_text: String) -> void: _save_name())
	_name_edit.focus_exited.connect(_save_name)

## Locked colors are dimmed and show their level.
func _fill_swatches(level: int, current: Color) -> void:
	for entry in PlayerProgress.SPEC.colors:
		if entry == null:
			continue
		var open := entry.level <= level
		var button := Button.new()
		button.custom_minimum_size = SWATCH_SIZE
		button.toggle_mode = true
		button.button_group = _group
		button.disabled = not open
		button.tooltip_text = entry.name if open else "%s · level %d" % [entry.name, entry.level]
		button.focus_mode = Control.FOCUS_ALL
		var swatch := ColorRect.new()
		swatch.color = entry.color if open else Color(entry.color, 0.18)
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		swatch.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 7)
		button.add_child(swatch)
		if not open:
			var lock := Label.new()
			lock.text = str(entry.level)
			lock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			lock.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			lock.mouse_filter = Control.MOUSE_FILTER_IGNORE
			lock.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			lock.add_theme_color_override("font_color", UiPalette.TEXT_MUTED)
			button.add_child(lock)
		button.button_pressed = open and entry.color.is_equal_approx(current)
		button.pressed.connect(_pick.bind(entry.color))
		_swatches.add_child(button)

func _pick(color: Color) -> void:
	_preview.modulate = color
	GameSettings.set_player_color(color)

## Saved on Enter, focus loss and screen close.
func _save_name() -> void:
	GameSettings.set_player_name(_name_edit.text)
	_name_edit.text = GameSettings.player_name

func _exit_tree() -> void:
	_save_name()
