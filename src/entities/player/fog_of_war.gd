extends Node2D
class_name FogOfWar
## The local player's sight. A light with shadows sits on the player, so the
## map behind walls goes dark, and other players, NPCs and pickups out of sight
## are hidden. What blocks sight is physics layer 7 "sight" plus the matching
## occluders: walls, pillars and closed gates; debris, fences and water don't.

const RULES: GameRules = preload("res://src/game_rules.tres")
const PICKUPS := &"pickup"
const HIDDEN_GROUPS: Array[StringName] = [&"Player", CombatServer.SHOOTABLE, PICKUPS]
## Also checks the target's sides, so a shoulder in a doorway shows.
const SIDE := 14.0

var player: Node2D
var _light: PointLight2D
var _clear: Color

static func attach(local_player: Node2D) -> void:
	if not RULES.fog_of_war or DisplayServer.get_name() == "headless":
		return
	var fog := FogOfWar.new()
	fog.name = "FogOfWar"
	fog.player = local_player
	local_player.get_parent().add_child.call_deferred(fog)

static func can_see(space: PhysicsDirectSpaceState2D, from: Vector2, to: Vector2) -> bool:
	var side := (to - from).orthogonal().normalized() * SIDE
	for point in [to, to + side, to - side]:
		var query := PhysicsRayQueryParameters2D.create(from, point, CombatServer.SIGHT_LAYER)
		if space.intersect_ray(query).is_empty():
			return true
	return false

func _ready() -> void:
	var dark := CanvasModulate.new()
	dark.color = RULES.fog_color
	add_child(dark)
	var white := Gradient.new()
	white.colors = PackedColorArray([Color.WHITE, Color.WHITE])
	var texture := GradientTexture2D.new()
	texture.gradient = white
	_light = PointLight2D.new()
	_light.texture = texture
	_light.texture_scale = 100.0 # 6400 px across: past the screen at any zoom
	_light.color = Color(Color.WHITE - RULES.fog_color, 1.0)
	_light.shadow_enabled = true
	_light.shadow_filter = Light2D.SHADOW_FILTER_PCF5
	add_child(_light)
	_clear = RenderingServer.get_default_clear_color()
	RenderingServer.set_default_clear_color(_clear * RULES.fog_color)

func _exit_tree() -> void:
	RenderingServer.set_default_clear_color(_clear)

func _physics_process(_delta: float) -> void:
	if not is_instance_valid(player):
		queue_free()
		return
	var from := player.global_position
	_light.global_position = from
	var space := get_world_2d().direct_space_state
	for group in HIDDEN_GROUPS:
		for thing in get_tree().get_nodes_in_group(group):
			if thing != player and thing is CanvasItem:
				# Hide via visibility layer so `visible` and `modulate` stay free for other code.
				thing.visibility_layer = 1 if can_see(space, from, thing.global_position) else 0
