extends RefCounted
class_name Rewind
## Lag compensation: shots are checked against where the shooter saw the
## others. The shooter sends the time it drew them at (NetClock.render_time());
## the host moves their hitboxes and riot shields back along their path
## (Player.motion) for the check, then puts them back. Only the physics server
## moves; the nodes stay where they are.

## The furthest back a shot is checked (s). A slower connection gets this much help.
const MAX_BACK := 0.25

var _moved: Array[CollisionObject2D] = []
## Player -> how far its hitbox was moved.
var _shifts: Dictionary = {}

## The time a shot is checked at: `drawn_at` kept within MAX_BACK of `now`. Below zero: now.
static func time_for(drawn_at: float, now: float) -> float:
	if drawn_at < 0.0:
		return now
	return clampf(drawn_at, now - MAX_BACK, now)

## Moves everyone but `shooter` to where they were at `time` (for physics queries).
static func to(tree: SceneTree, time: float, shooter: Node) -> Rewind:
	var rewind := Rewind.new()
	for player in tree.get_nodes_in_group("Player"):
		if player == shooter or not player is Player or player.motion.is_empty():
			continue
		var motion: NetMotion = player.motion
		var shift: Vector2 = motion.position_at(time) - player.global_position
		rewind._shifts[player] = shift
		var hitbox := player.get_node_or_null("HealthComponent/PlayerHitbox") as Area2D
		if hitbox and shift != Vector2.ZERO:
			PhysicsServer2D.area_set_transform(hitbox.get_rid(), hitbox.global_transform.translated(shift))
			rewind._moved.append(hitbox)
		var shield := player.get_node_or_null("PlayerController/RiotShield") as RiotShield
		if shield:
			# Turned with the aim it had then, around where the player stood.
			var controller: Node2D = shield.get_parent()
			var local := controller.global_transform.affine_inverse() * shield.global_transform
			var then := Transform2D(motion.turn_at(time), player.global_position + shift) * local
			PhysicsServer2D.body_set_state(shield.get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, then)
			rewind._moved.append(shield)
	return rewind

## Where `player` stood at the rewound time (its current position if it wasn't moved).
func position_of(player: Node2D) -> Vector2:
	return player.global_position + _shifts.get(player, Vector2.ZERO)

## Puts every hitbox and shield back.
func undo() -> void:
	for thing in _moved:
		if not is_instance_valid(thing):
			continue
		if thing is Area2D:
			PhysicsServer2D.area_set_transform(thing.get_rid(), thing.global_transform)
		else:
			PhysicsServer2D.body_set_state(thing.get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, thing.global_transform)
	_moved.clear()
