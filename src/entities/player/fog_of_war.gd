extends Node2D
class_name FogOfWar
## The local player's sight, inside or outside. A building's outer walls part
## the two: from outside you see into it only through its doorways, from inside
## you see out only through them. Walls within a building don't block sight,
## and walls themselves are always drawn lit.
##
## Which tiles are walls for this: the ones with an occluder in their tile set
## (walls, pillars; not debris, fences or water). Closed room gates block too.
## Out of sight the map goes dark and players, NPCs and pickups are hidden.

const RULES: GameRules = preload("res://src/game_rules.tres")
const PICKUPS := &"pickup"
const HIDDEN_GROUPS: Array[StringName] = [&"Player", CombatServer.SHOOTABLE, PICKUPS]
## Also checks the target's sides, so a shoulder in a doorway shows.
const SIDE := 14.0
const TILE := 64
## Light mask of walls: lit by their own light, which casts no shadows.
const WALL_LIGHT := 2

var player: Node2D
var _light: PointLight2D
var _wall_light: PointLight2D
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

## A wall surrounded only by its own room's tiles is interior and doesn't block.
static func outer_walls(walls: Dictionary, owners: Dictionary) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for cell: Vector2i in walls:
		var room = walls[cell]
		var inside := room != null
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				if inside and owners.get(cell + Vector2i(dx, dy)) != room:
					inside = false
		if not inside:
			out.append(cell)
	return out

## Merges cells into row rectangles to keep shape count low.
static func merge_rows(cells: Array[Vector2i]) -> Array[Rect2i]:
	var sorted := cells.duplicate()
	sorted.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	var out: Array[Rect2i] = []
	for cell in sorted:
		if not out.is_empty() and out[-1].position.y == cell.y and out[-1].end.x == cell.x:
			out[-1].size.x += 1
		else:
			out.append(Rect2i(cell, Vector2i.ONE))
	return out

func _ready() -> void:
	var dark := CanvasModulate.new()
	dark.color = RULES.fog_color
	add_child(dark)
	_light = _add_light(1)
	_light.shadow_enabled = true
	_light.shadow_filter = Light2D.SHADOW_FILTER_PCF5
	_wall_light = _add_light(WALL_LIGHT)
	_build_sight()
	_clear = RenderingServer.get_default_clear_color()
	RenderingServer.set_default_clear_color(_clear * RULES.fog_color)

func _exit_tree() -> void:
	RenderingServer.set_default_clear_color(_clear)

func _add_light(item_mask: int) -> PointLight2D:
	var white := Gradient.new()
	white.colors = PackedColorArray([Color.WHITE, Color.WHITE])
	var texture := GradientTexture2D.new()
	texture.gradient = white
	var light := PointLight2D.new()
	light.texture = texture
	light.texture_scale = 100.0 # 6400 px across: past the screen at any zoom
	light.color = Color(Color.WHITE - RULES.fog_color, 1.0)
	light.range_item_cull_mask = item_mask
	add_child(light)
	return light

func _build_sight() -> void:
	var map := get_parent()
	var owners := {}
	var walls := {}
	for layer: TileMapLayer in map.find_children("*", "TileMapLayer", true, false):
		if layer.tile_set == null:
			continue
		layer.occlusion_enabled = false
		var room := _room_of(layer)
		for cell in layer.get_used_cells():
			var at := Vector2i((to_local(layer.to_global(layer.map_to_local(cell))) / TILE).floor())
			if owners.get(at) == null:
				owners[at] = room
			var data := layer.get_cell_tile_data(cell)
			if data and data.get_occluder_polygons_count(0) > 0:
				walls[at] = room
				layer.light_mask = WALL_LIGHT
	for gate in map.find_children("*", "RoomGate", true, false):
		gate.light_mask = WALL_LIGHT
	var body := StaticBody2D.new()
	body.name = "Sight"
	body.collision_layer = CombatServer.SIGHT_LAYER
	body.collision_mask = 0
	add_child(body)
	for rect in merge_rows(outer_walls(walls, owners)):
		var area := Rect2(Vector2(rect.position * TILE), Vector2(rect.size * TILE))
		var shape := CollisionShape2D.new()
		shape.shape = RectangleShape2D.new()
		shape.shape.size = area.size
		shape.position = area.get_center()
		body.add_child(shape)
		var occluder := LightOccluder2D.new()
		occluder.occluder = OccluderPolygon2D.new()
		occluder.occluder.polygon = PackedVector2Array([area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)])
		add_child(occluder)

func _room_of(node: Node) -> MapRoom:
	while node != null and not node is MapRoom:
		node = node.get_parent()
	return node as MapRoom

func _physics_process(_delta: float) -> void:
	if not is_instance_valid(player):
		queue_free()
		return
	var from := player.global_position
	_light.global_position = from
	_wall_light.global_position = from
	var space := get_world_2d().direct_space_state
	for group in HIDDEN_GROUPS:
		for thing in get_tree().get_nodes_in_group(group):
			if thing != player and thing is CanvasItem:
				# Hide via visibility layer so `visible` and `modulate` stay free for other code.
				thing.visibility_layer = 1 if can_see(space, from, thing.global_position) else 0
