@tool
extends Node2D
class_name WeaponSpawner
## Weapon spot. The host respawns the weapon after it's taken. Pickups are
## named Weapon_<n> so RPC paths match on every peer.

const WEAPON_PICKUP_SCENE := preload("res://src/entities/weapons/weapon_pickup.tscn")

## A file from src/entities/weapons/defs.
@export var weapon_def: WeaponDef:
	set(value):
		weapon_def = value
		queue_redraw()
		update_configuration_warnings()
## Seconds before it comes back.
@export var respawn_time: float = 20.0

var _timer: Timer
var _count := 0

func _ready() -> void:
	if Engine.is_editor_hint():
		return
	if weapon_def == null:
		push_warning("WeaponSpawner %s has no weapon_def" % name)
		return
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_on_respawn_timeout)
	add_child(_timer)
	_place(0)

func _on_respawn_timeout() -> void:
	_respawn.rpc(_count + 1)

@rpc("authority", "call_local", "reliable")
func _respawn(index: int) -> void:
	_place(index)

func _place(index: int) -> void:
	_count = index
	var pickup = WEAPON_PICKUP_SCENE.instantiate()
	pickup.name = "Weapon_%d" % index
	pickup.setup(weapon_def)
	pickup.tree_exiting.connect(_on_pickup_taken)
	add_child(pickup)

func _on_pickup_taken() -> void:
	# Also fires when the map is freed or the connection is gone.
	if not _timer.is_inside_tree() or not multiplayer.has_multiplayer_peer():
		return
	if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	if multiplayer.is_server():
		_timer.start(respawn_time)

func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	var color := Color(1.0, 0.6, 0.15) if weapon_def else Color.RED
	draw_arc(Vector2.ZERO, 30.0, 0.0, TAU, 32, color, 3.0)
	# WeaponDef's script doesn't run in the editor, so only read properties.
	var label := "no weapon"
	if weapon_def:
		label = str(weapon_def.get("display_name"))
		if label.is_empty():
			label = str(weapon_def.get("id")).capitalize()
	draw_string(ThemeDB.fallback_font, Vector2(-80, -38), label, HORIZONTAL_ALIGNMENT_CENTER, 160.0, 18, color)

func _get_configuration_warnings() -> PackedStringArray:
	if weapon_def == null:
		return PackedStringArray(["Pick a weapon in Weapon Def (a file from src/entities/weapons/defs)."])
	return PackedStringArray()

func _validate_property(property: Dictionary) -> void:
	InspectorTidy.hide_builtin(property)
