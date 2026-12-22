extends Node
class_name VisualSmoother
## Smooths the visuals of remote players and NPCs; the body and hitbox stay put.
## `turning`: a node with synced rotation (aim). Not for your own player.
## With a NetMotion (players) it draws them along their stamped path at
## NetClock.render_time(); otherwise it glides between updates as they come.

var body: Node2D
var visuals: Array[CanvasItem] = []
var turning: Node2D
var motion: NetMotion

var _glide: Glide
var _offset := Vector2.ZERO
var _turn: Glide
var _turn_written := 0.0

## Adds a smoother to `body` for the drawn nodes `drawn` (CanvasItems).
static func attach(target: Node2D, drawn: Array, turns: Node2D = null, path: NetMotion = null) -> VisualSmoother:
	var smoother := VisualSmoother.new()
	smoother.name = "Smoother"
	smoother.body = target
	for node in drawn:
		if node is CanvasItem:
			smoother.visuals.append(node)
	smoother.turning = turns
	smoother.motion = path
	target.add_child(smoother)
	return smoother

## Everything except collision shapes, bodies and areas.
static func drawn_children(target: Node) -> Array:
	var out: Array = []
	for child in target.get_children():
		if child is CanvasItem and not child is CollisionObject2D and not child is CollisionShape2D \
				and not child is CollisionPolygon2D:
			out.append(child)
	return out

func _ready() -> void:
	# Runs first so the sprite reads the smoothed rotation.
	process_priority = -10
	_glide = Glide.new(body.global_position)
	if turning:
		_turn_written = turning.rotation
		_turn = Glide.new(Vector2.from_angle(_turn_written), INF)

func _process(delta: float) -> void:
	var at := body.global_position
	var time := NetClock.render_time()
	var shown := _glide.step(at, delta) if motion == null or motion.is_empty() else motion.draw(time, delta)
	var offset := body.global_transform.basis_xform_inv(shown - at)
	if offset != _offset:
		for node in visuals:
			if is_instance_valid(node):
				node.set("position", node.get("position") + offset - _offset)
		_offset = offset
	if turning and motion and not motion.is_empty():
		turning.rotation = motion.turn_at(time)
	elif turning:
		# A new aim arrived if the rotation isn't what we wrote last.
		var aim := Vector2.from_angle(turning.rotation) if turning.rotation != _turn_written else _turn.target()
		_turn_written = _turn.step(aim, delta).angle()
		turning.rotation = _turn_written

func _exit_tree() -> void:
	for node in visuals:
		if is_instance_valid(node):
			node.set("position", node.get("position") - _offset)
	_offset = Vector2.ZERO
