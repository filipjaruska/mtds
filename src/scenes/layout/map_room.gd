@tool
extends Node2D
class_name MapRoom
## A room with its own Floor and Walls tile layers. Keep it on the 64 px grid.
## RoomDoor children mark doorways; unused ones are walled up each match.
## Gated rooms stay closed (no spawning) until an event opens them.

const TILE := 64

## Rooms with the same swap group trade places each match. Empty = stays put.
## Give swapping rooms doorways on several sides: a room only goes where a
## doorway faces the rest of the map.
@export var swap_group: StringName = &"":
	set(value):
		swap_group = value
		_changed()
@export_group("Optional")
## How often this room is in the map (1 = every match). Its spawn points don't
## count toward the map's minimum.
@export_range(0.0, 1.0, 0.05) var chance: float = 1.0:
	set(value):
		chance = value
		_changed()
@export_group("Semi-permanent")
## Closed until an event opens it.
@export var gated: bool = false:
	set(value):
		gated = value
		_changed()
## Name events use to open it.
@export var gate: StringName = &"":
	set(value):
		gate = value
		_changed()
@export_group("Sealing")
## Wall tile for unused doorways: source id and atlas coords.
@export var seal_source_id: int = 2
@export var seal_atlas_coords: Vector2i = Vector2i.ZERO

var gates: Array[RoomGate] = []
var opened := false

func floor_layer() -> TileMapLayer:
	return get_node_or_null("Floor") as TileMapLayer

func walls_layer() -> TileMapLayer:
	return get_node_or_null("Walls") as TileMapLayer

func doors() -> Array[RoomDoor]:
	var out: Array[RoomDoor] = []
	for node in find_children("*", "RoomDoor", true, false):
		out.append(node)
	return out

## Closed semi-permanent room: no spawning here, no way in.
func is_closed() -> bool:
	return gated and not opened

func set_gates_open(open: bool) -> void:
	opened = open
	for g in gates:
		g.set_open(open)

func cells() -> Dictionary:
	var out := {}
	for layer in [floor_layer(), walls_layer()]:
		if layer == null:
			continue
		var shift := Vector2i((layer.position / TILE).round())
		for cell in layer.get_used_cells():
			out[cell + shift] = true
	return out

func used_rect() -> Rect2i:
	var all := cells()
	if all.is_empty():
		return Rect2i()
	var first: Vector2i = all.keys()[0]
	var rect := Rect2i(first, Vector2i.ONE)
	for cell in all:
		rect = rect.expand(cell).expand(cell + Vector2i.ONE)
	return rect

# --- Applying a layout ---------------------------------------------------------------

## Walls up a doorway except the tiles a corridor uses.
func seal_door(door: RoomDoor, keep_open: Array = []) -> void:
	var walls := walls_layer()
	if walls == null:
		return
	var gap := door.cells(door.gap_width())
	for i in range(gap.size()):
		if not keep_open.has(i):
			walls.set_cell(gap[i], seal_source_id, seal_atlas_coords)

## A gate over the doorway tiles (by index along it) a corridor uses.
func add_gate(door: RoomDoor, open: Array) -> void:
	var all := door.cells(door.gap_width())
	var gap: Array[Vector2i] = []
	for i in open:
		gap.append(all[i])
	var rect := Rect2(Vector2(gap[0]) * TILE, Vector2(TILE, TILE))
	for cell in gap:
		rect = rect.merge(Rect2(Vector2(cell) * TILE, Vector2(TILE, TILE)))
	var g := RoomGate.create(rect)
	g.name = "Gate_%s" % door.name
	add_child(g)
	gates.append(g)

# --- Editor ---------------------------------------------------------------------------

func _ready() -> void:
	if Engine.is_editor_hint():
		set_notify_local_transform(true)

func _notification(what: int) -> void:
	if what == NOTIFICATION_LOCAL_TRANSFORM_CHANGED and Engine.is_editor_hint():
		update_configuration_warnings()

func _changed() -> void:
	if is_inside_tree():
		queue_redraw()
		update_configuration_warnings()

func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	var rect := used_rect()
	if rect.size == Vector2i.ZERO:
		return
	var box := Rect2(Vector2(rect.position) * TILE, Vector2(rect.size) * TILE)
	var color := Color(1.0, 0.6, 0.15) if gated else (Color(0.55, 0.75, 1.0) if swap_group != &"" else Color(1, 1, 1, 0.6))
	draw_rect(box, color, false, 4.0)
	var label := String(name)
	if swap_group != &"":
		label += "  ⇄ " + swap_group
	if gated:
		label += "  ·  semi-permanent (%s)" % gate
	if chance < 1.0:
		label += "  ·  %d%% of matches" % roundi(chance * 100.0)
	draw_string(ThemeDB.fallback_font, box.position + Vector2(8, -12), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, color)

func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if floor_layer() == null or walls_layer() == null:
		warnings.append("Needs a TileMapLayer named Floor and one named Walls, painted where the room is.")
	if not (position / TILE).is_equal_approx((position / TILE).round()):
		warnings.append("Not on the tile grid: its position must be a multiple of %d." % TILE)
	if doors().is_empty():
		warnings.append("No doorways: add RoomDoor nodes where corridors may attach.")
	if gated and gate == &"":
		warnings.append("Semi-permanent rooms need a gate name, which events use to open them.")
	if chance < 1.0 and (gate != &"" or not find_children("*", "BossLair", true, false).is_empty() \
			or not find_children("*", "RoomGameTable", true, false).is_empty()):
		warnings.append("An event uses this room (a gate, a boss's lair or a game table): keep its Chance at 1, or the event has nowhere to happen in matches without it.")
	return warnings

func _validate_property(property: Dictionary) -> void:
	InspectorTidy.hide_builtin(property)
