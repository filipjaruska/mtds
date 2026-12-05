extends Control
class_name EventStripUI
## Event rows under the match clock: running events, plus the next one shortly
## before it starts.

const RULES: GameRules = preload("res://src/game_rules.tres")
const ROW := preload("res://src/ui/event_strip_row.tscn")
## Max rows for running events (the next event always gets one).
const MAX_RUNNING := 3

var _rows: Array = [] # {panel, icon, name, status, bar, event}

@onready var _column: VBoxContainer = $Rows

func _ready() -> void:
	for i in range(MAX_RUNNING + 1):
		var panel: Control = ROW.instantiate()
		_column.add_child(panel)
		_rows.append({"panel": panel, "icon": panel.get_node("Column/Row/Icon"), "name": panel.get_node("Column/Row/Name"),
			"status": panel.get_node("Column/Row/Status"), "bar": panel.get_node("Column/Bar/Fill"), "event": null})
	visible = false
	EventManager.game_event_started.connect(_on_event_started)

func _director() -> EventDirector:
	# PlayerUI's owner: EventStrip -> PlayerUI -> PlayerCamera -> CameraComponent -> Player -> map.
	var player := get_parent().get_parent().get_parent().get_parent()
	var map := player.get_parent() if player else null
	return map.get_node_or_null("Events") as EventDirector if map else null

func _process(_delta: float) -> void:
	var director := _director()
	if director == null or not GameManager.is_state(GameManager.GameState.PLAYING):
		visible = false
		return
	var running: Array = director.active.filter(func(e): return is_instance_valid(e))
	running = running.slice(maxi(running.size() - MAX_RUNNING, 0))
	var used := 0
	for event in running:
		_show_running(_rows[used], event)
		used += 1
	var coming := director.next_index >= 0 and director.next_index < director.specs.size() \
		and (director.next_at_msec - Time.get_ticks_msec()) / 1000.0 <= RULES.event_announce_seconds
	if coming:
		_show_next(_rows[used], director)
		used += 1
	for i in range(_rows.size()):
		_rows[i].panel.visible = i < used
		if i >= used:
			_rows[i].event = null
	visible = used > 0

func _show_running(row: Dictionary, event: GameEvent) -> void:
	_fill(row, event.spec, true)
	row.event = event
	var left := event.time_left()
	var text := event.status_text()
	var fraction := 1.0
	if left >= 0.0:
		text = _clock(left) + " left" if text == "" else text
		fraction = clampf(left / event.spec.lasts_seconds, 0.0, 1.0) if event.spec.lasts_seconds > 0.0 else 1.0
	row.status.text = text if text != "" else "now"
	row.bar.anchor_right = fraction

func _show_next(row: Dictionary, director: EventDirector) -> void:
	_fill(row, director.specs[director.next_index], false)
	row.event = null
	var wait := maxf((director.next_at_msec - Time.get_ticks_msec()) / 1000.0, 0.0)
	row.status.text = "in " + _clock(wait)
	var span := minf(director.next_wait, RULES.event_announce_seconds)
	var fraction := 1.0 - wait / span if span > 0.0 else 1.0
	row.bar.anchor_right = clampf(fraction, 0.0, 1.0)

func _fill(row: Dictionary, spec: EventSpec, live: bool) -> void:
	row.name.text = spec.display_name
	row.icon.texture = spec.icon
	row.icon.visible = spec.icon != null
	row.name.add_theme_color_override("font_color", UiPalette.ACCENT if live else UiPalette.TEXT)
	row.status.add_theme_color_override("font_color", UiPalette.TEXT if live else UiPalette.TEXT_DIM)

static func _clock(seconds: float) -> String:
	var whole := ceili(seconds)
	@warning_ignore("integer_division")
	return "%d:%02d" % [whole / 60, whole % 60]

func _on_event_started(event: Node) -> void:
	await get_tree().process_frame
	for row in _rows:
		if row.event == event:
			var panel: PanelContainer = row.panel
			panel.pivot_offset = panel.size * 0.5
			panel.scale = Vector2(1.25, 1.25)
			panel.modulate = Color(1.6, 1.6, 1.6)
			var tween := create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tween.tween_property(panel, "scale", Vector2.ONE, 0.45)
			tween.tween_property(panel, "modulate", Color.WHITE, 0.6)
