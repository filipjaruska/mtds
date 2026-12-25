extends Area2D
## A weapon on the ground. The host checks distance and grants it.

const PICKUP_RANGE := 120.0

@export var weapon_def: WeaponDef

@onready var label: Label = get_node_or_null("Label")
@onready var placeholder_sprite: Sprite2D = get_node_or_null("Sprite2D")

var _view: Node2D = null
var _local_player_inside: Node = null
var _taken := false
## Host: what the weapon had when it was dropped. Below zero = full.
var _ammo := -1
var _shoots_at := 0 # msec

func _ready() -> void:
	add_to_group(FogOfWar.PICKUPS)
	if label:
		label.visible = false
	if placeholder_sprite:
		placeholder_sprite.visible = false
	_refresh()

func setup(def: WeaponDef) -> void:
	weapon_def = def
	if is_inside_tree():
		_refresh()

func _refresh() -> void:
	if is_instance_valid(_view):
		_view.queue_free()
	_view = null
	if weapon_def == null:
		return
	if weapon_def.view_scene:
		_view = weapon_def.view_scene.instantiate()
		add_child(_view)
	if label:
		label.text = _prompt()

func _prompt() -> String:
	return "[%s] %s" % [GameSettings.get_action_binding_text("interact"), weapon_def.get_display_name()]

## Host: it was dropped with this much ammo and `wait` msec until its next shot.
func keep_state(ammo: int, wait: int) -> void:
	_ammo = ammo
	_shoots_at = Time.get_ticks_msec() + wait

func _process(_delta: float) -> void:
	if _local_player_inside and not is_instance_valid(_local_player_inside):
		_local_player_inside = null
		Interactables.leave(self)
	if _local_player_inside == null or _taken or weapon_def == null:
		return
	# Only the nearest thing shows its prompt and takes the interact key.
	var focused := Interactables.focused(self)
	var holder: WeaponHolder = _local_player_inside.get_weapon_holder()
	if label:
		label.visible = focused
		if focused:
			label.text = "Already have one" if holder and LoadoutRules.has_only_one(holder.loadout, weapon_def) else _prompt()
	if not focused or not InputManager.is_interact_pressed():
		return
	if holder and holder.can_pick_up(weapon_def):
		NetClock.ask_host(self, &"request_pickup")

@rpc("any_peer", "call_local", "reliable")
func request_pickup() -> void:
	if not multiplayer.is_server() or _taken or weapon_def == null:
		return
	var sender := multiplayer.get_remote_sender_id()
	var player := _find_player(sender)
	if player == null or player.global_position.distance_to(global_position) > PICKUP_RANGE:
		return
	var holder: WeaponHolder = player.get_weapon_holder()
	if holder == null or not holder.can_pick_up(weapon_def):
		return
	_taken = true
	holder.grant_weapon.rpc_id(sender, weapon_def.id, _ammo, maxi(_shoots_at - Time.get_ticks_msec(), 0))
	despawn.rpc()

## Host: gone for everyone after `seconds`, unless someone takes it first.
func despawn_after(seconds: float) -> void:
	var timer := Timer.new()
	timer.one_shot = true
	timer.wait_time = seconds
	timer.autostart = true
	timer.timeout.connect(func() -> void:
		if not _taken:
			despawn.rpc())
	add_child(timer)

@rpc("authority", "call_local", "reliable")
func despawn() -> void:
	_taken = true
	queue_free()

func _find_player(peer_id: int) -> Node2D:
	for node in get_tree().get_nodes_in_group("Player"):
		if node.get_multiplayer_authority() == peer_id:
			return node
	return null

# Only the local player reads input here.
func _on_body_entered(body: Node) -> void:
	if body.is_in_group("Player") and body.is_multiplayer_authority():
		_local_player_inside = body
		Interactables.enter(self, body)

func _on_body_exited(body: Node) -> void:
	if body == _local_player_inside:
		_local_player_inside = null
		Interactables.leave(self)
		if label:
			label.visible = false
