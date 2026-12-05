extends Node2D
class_name FishingSpot
## Fishing spot, one player at a time: interact to cast, interact again on a
## bite. Put the Cast marker over the water.

## Walking farther away ends it.
@export_range(30.0, 200.0, 5.0, "suffix:px") var reach: float = 90.0
## A bite comes after a wait between these two.
@export_range(0.5, 20.0, 0.5, "suffix:s") var bite_min_seconds: float = 4.0
@export_range(0.5, 30.0, 0.5, "suffix:s") var bite_max_seconds: float = 10.0
## How long the fish stays on the hook.
@export_range(0.2, 3.0, 0.05, "suffix:s") var bite_seconds: float = 0.9
## Otherwise nothing.
@export_range(0.0, 1.0, 0.01) var card_chance: float = 0.5
@export var line_card: String = "A card!"
@export var line_nothing: String = "Just an old boot"
@export var line_away: String = "It got away"
@export var line_early: String = "Too soon, it swam off"

@onready var _cast: Node2D = $Cast
@onready var _bobber: Node2D = $Cast/Bobber

## Every peer: fishing peer id (0 = nobody).
var fisher := 0
var biting := false

# Host only.
var _bite_msec := 0
var _rng := RandomNumberGenerator.new()

var _map: Node
var _prompt: Label
var _bob: Tween

func _ready() -> void:
	_rng.randomize()
	_map = get_parent()
	while _map != null and not _map is GameMap:
		_map = _map.get_parent()
	_bobber.visible = false
	_prompt = Label.new()
	_prompt.theme_type_variation = &"PromptTag"
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.size = Vector2(140, 24)
	_prompt.z_index = 6
	_prompt.visible = false
	add_child(_prompt)

func _exit_tree() -> void:
	Interactables.leave(self)

func _player(peer: int) -> Node2D:
	return _map.get_node_or_null(str(peer)) as Node2D if _map else null

func _can_fish(player: Node2D) -> bool:
	return player != null and not player.get_health_component().is_dead \
			and player.global_position.distance_to(global_position) <= reach

func _process(_delta: float) -> void:
	if _map == null:
		return
	if multiplayer.is_server() and fisher != 0:
		_watch_line()
	_local_prompt()

# --- Host -------------------------------------------------------------------------------

@rpc("any_peer", "call_local", "reliable")
func request_cast() -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if fisher != 0 or not _can_fish(_player(peer)):
		return
	_bite_msec = Time.get_ticks_msec() + int(_rng.randf_range(bite_min_seconds, bite_max_seconds) * 1000.0)
	_cast_line.rpc(peer)

@rpc("any_peer", "call_local", "reliable")
func request_reel() -> void:
	if not multiplayer.is_server() or multiplayer.get_remote_sender_id() != fisher or fisher == 0:
		return
	match FishingRules.reel(Time.get_ticks_msec(), _bite_msec, bite_seconds):
		FishingRules.Reel.EARLY:
			_end_line.rpc(line_early, false)
		FishingRules.Reel.AWAY:
			_end_line.rpc(line_away, false)
		FishingRules.Reel.HOOKED:
			var card := FishingRules.catch_card(_rng, card_chance)
			if card:
				_player(fisher).get_node("PowerupManager").grant_card.rpc_id(fisher, PowerupDefs.random_id())
			_end_line.rpc(line_card if card else line_nothing, card)

func _watch_line() -> void:
	var player := _player(fisher)
	if player == null or player.get_health_component().is_dead \
			or player.global_position.distance_to(global_position) > reach * 1.5:
		_end_line.rpc("", false)
		return
	var now := Time.get_ticks_msec()
	if not biting and now >= _bite_msec:
		_bite.rpc()
	elif FishingRules.reel(now, _bite_msec, bite_seconds) == FishingRules.Reel.AWAY:
		_end_line.rpc(line_away, false)

# --- Host -> everyone ------------------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _cast_line(peer: int) -> void:
	fisher = peer
	biting = false
	_bobber.visible = true
	_bobber.position = Vector2.ZERO
	_bob = create_tween().set_loops().set_trans(Tween.TRANS_SINE)
	_bob.tween_property(_bobber, "position:y", 2.0, 0.8)
	_bob.tween_property(_bobber, "position:y", -2.0, 0.8)

@rpc("authority", "call_local", "reliable")
func _bite() -> void:
	biting = true
	if _bob:
		_bob.kill()
	_bob = create_tween().set_loops()
	_bob.tween_property(_bobber, "position:y", 7.0, 0.08)
	_bob.tween_property(_bobber, "position:y", 0.0, 0.12)
	_float_text("!", UiPalette.M, UiPalette.WARN, _cast.global_position + Vector2(0, -22))

@rpc("authority", "call_local", "reliable")
func _end_line(line: String, card: bool) -> void:
	if fisher == multiplayer.get_unique_id() and line != "":
		_float_text(line, UiPalette.S if card else UiPalette.XS, UiPalette.GOOD if card else UiPalette.TEXT_DIM, global_position + Vector2(0, -80))
	fisher = 0
	biting = false
	if _bob:
		_bob.kill()
	_bobber.visible = false

func _float_text(text: String, font_size: int, color: Color, at: Vector2) -> void:
	var label := Label.new()
	label.text = text
	label.size = Vector2(180, 24)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.z_index = 6
	UiPalette.world_text(label, font_size, color)
	add_child(label)
	label.global_position = at + Vector2(-90, -12)
	var tween := label.create_tween()
	tween.tween_property(label, "position:y", label.position.y - 18, 0.9)
	tween.parallel().tween_property(label, "modulate:a", 0.0, 0.9).set_delay(0.5)
	tween.tween_callback(label.queue_free)

# --- The local player ---------------------------------------------------------------------

func _local_prompt() -> void:
	var me_id := multiplayer.get_unique_id()
	var me := _player(me_id)
	var mine := fisher == me_id
	if (fisher == 0 or mine) and _can_fish(me):
		Interactables.enter(self, me)
	else:
		Interactables.leave(self)
		_prompt.visible = false
		return
	_prompt.visible = Interactables.focused(self)
	if not _prompt.visible:
		return
	var key := GameSettings.get_action_binding_text("interact")
	_prompt.text = "[%s] %s" % [key, "Reel!" if biting else "Reel" if mine else "Fish"]
	_prompt.global_position = global_position + Vector2(-70, 30)
	if InputManager.is_interact_pressed():
		if mine:
			request_reel.rpc_id(1)
		else:
			request_cast.rpc_id(1)
