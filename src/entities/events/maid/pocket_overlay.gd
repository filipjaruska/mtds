extends CanvasLayer
class_name PocketOverlay
## The maid fight on the fighter's screen. Predicts the meter locally with
## MaidRules between host updates.

signal clicked

var event: MaidEvent

var _meter := MaidRules.START
var _elapsed := 0.0
var _done := false
var _pulse: Tween

@onready var _title: Label = %Title
@onready var _line: Label = %Line
@onready var _bar: ProgressBar = %Meter
@onready var _click: Label = %Click
@onready var _time: Label = %Time

func _ready() -> void:
	if event:
		_line.text = event.line_fight
	_bar.value = _meter

func _process(delta: float) -> void:
	if _done or event == null:
		return
	_elapsed += delta
	_meter = MaidRules.fight_step(_meter, 0, _elapsed, delta, event.push_per_click,
		event.grace_seconds, event.pull_per_second, event.pull_ramp)
	_bar.value = _meter
	_time.text = "%.1f s" % maxf(event.fight_seconds - _elapsed, 0.0)

func _input(input: InputEvent) -> void:
	if _done or event == null:
		return
	if input.is_action_pressed("shoot") or input.is_action_pressed("interact"):
		get_viewport().set_input_as_handled()
		_meter = minf(_meter + event.push_per_click, 1.0)
		_bar.value = _meter
		clicked.emit()
		_bump()

## The host's meter lags, so ease towards it.
func host_update(meter: float, elapsed: float) -> void:
	_meter = lerpf(_meter, meter, 0.35)
	_elapsed = elapsed

func show_result(win: bool, cards: int) -> void:
	_done = true
	_bar.value = 1.0 if win else 0.0
	_title.text = "You broke free!" if win else "She kept you..."
	_title.add_theme_color_override("font_color", UiPalette.GOOD if win else UiPalette.BAD)
	_click.text = ("+%d cards" % cards) if win else "Your cards are gone"
	_time.text = ""
	$Center/Column/Hint.visible = false
	var fade := create_tween()
	fade.tween_interval(0.7)
	fade.tween_property($Backdrop, "modulate:a", 0.0, 0.35)
	fade.parallel().tween_property($Center, "modulate:a", 0.0, 0.35)
	fade.tween_callback(queue_free)

func _bump() -> void:
	if _pulse:
		_pulse.kill()
	_click.pivot_offset = _click.size * 0.5
	_click.scale = Vector2(1.25, 1.25)
	_pulse = create_tween()
	_pulse.tween_property(_click, "scale", Vector2.ONE, 0.12)
