@tool
extends "res://src/scenes/scene_manager.gd"
## The tutorial map. {action} in a sign's text shows the key bound to it.
## Shady Fella only appears in the events room and keeps coming back.

## The events room, in tiles.
@export var events_room := Rect2i(135, 1, 26, 10):
	set(value):
		events_room = value
		queue_redraw()
## Seconds before he comes back.
const FELLA_AGAIN_MSEC := 2000

var _fella_again_at := 0

func _ready() -> void:
	if Engine.is_editor_hint():
		super._ready()
		return
	var token := RegEx.create_from_string("\\{(\\w+)\\}")
	for board in $Signs.get_children():
		var text: String = board.text
		for found in token.search_all(text):
			var action := found.get_string(1)
			if InputMap.has_action(action):
				text = text.replace(found.get_string(), "[%s]" % GameSettings.get_action_binding_text(action))
		board.text = text
		# The signs keep their size from the scene; the look comes from the palette.
		board.remove_theme_color_override("font_color")
		UiPalette.world_text(board, UiPalette.L, UiPalette.TEXT)
	super._ready()

func _process(_delta: float) -> void:
	if Engine.is_editor_hint() or not multiplayer.is_server():
		return
	var director := get_node_or_null("Events") as EventDirector
	if director == null or director.specs.is_empty():
		return
	var now := Time.get_ticks_msec()
	if not director.active.is_empty():
		_fella_again_at = now + FELLA_AGAIN_MSEC
		return
	if now >= _fella_again_at and _player_in_events_room():
		director.start_now(0)

func _player_in_events_room() -> bool:
	var room := Rect2(Vector2(events_room.position) * MapRoom.TILE, Vector2(events_room.size) * MapRoom.TILE)
	for player in get_tree().get_nodes_in_group("Player"):
		if room.has_point(player.global_position):
			return true
	return false

func random_walkable_point(rng: RandomNumberGenerator, fallback: Vector2 = Vector2.ZERO) -> Vector2:
	var grid := walk_grid()
	for attempt in range(200):
		var cell := Vector2i(rng.randi_range(events_room.position.x, events_room.end.x - 1), rng.randi_range(events_room.position.y, events_room.end.y - 1))
		if grid.is_in_boundsv(cell) and not grid.is_point_solid(cell):
			return grid.get_point_position(cell)
	return fallback

func _draw() -> void:
	if Engine.is_editor_hint():
		var room := Rect2(Vector2(events_room.position) * MapRoom.TILE, Vector2(events_room.size) * MapRoom.TILE)
		draw_rect(room, Color(1.0, 0.75, 0.2, 0.8), false, 6.0)
		draw_string(ThemeDB.fallback_font, room.position + Vector2(12, 40), "Events room (Shady Fella)", HORIZONTAL_ALIGNMENT_LEFT, -1, 32, Color(1.0, 0.75, 0.2))
