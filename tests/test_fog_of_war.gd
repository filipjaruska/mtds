extends "res://tests/test_case.gd"
## Fog of war: a building's outer walls part inside from outside; walls
## within a building don't block sight.

const TILE_SETS := [
	"res://src/assets/maps/catacombs/tiles.tres",
	"res://src/assets/maps/debug/tiles.tres",
	"res://src/assets/maps/tutorial/tiles.tres",
	"res://src/assets/maps/tokyo_ruins/tiles.tres",
]

func test_walls_are_marked_in_tile_sets() -> void:
	for path in TILE_SETS:
		var tiles: TileSet = load(path)
		var blocking := 0
		for s in tiles.get_source_count():
			var source := tiles.get_source(tiles.get_source_id(s)) as TileSetAtlasSource
			var data := source.get_tile_data(Vector2i.ZERO, 0)
			if tiles.get_occlusion_layers_count() > 0 and data.get_occluder_polygons_count(0) > 0:
				blocking += 1
				check(data.get_collision_polygons_count(0) > 0, "%s source %d blocks sight but not walking" % [path.get_file(), s])
		check(blocking > 0, "%s: nothing blocks sight" % path.get_file())

## A 5x5 room "a" (walls round, a pillar in the middle) next to a corridor.
func test_only_outer_walls_block() -> void:
	var owners := {}
	var walls := {}
	for x in 5:
		for y in 5:
			owners[Vector2i(x, y)] = "a"
			if x == 0 or y == 0 or x == 4 or y == 4:
				walls[Vector2i(x, y)] = "a"
	walls[Vector2i(2, 2)] = "a" # pillar
	walls[Vector2i(7, 0)] = null # corridor wall
	var outer := FogOfWar.outer_walls(walls, owners)
	check(not outer.has(Vector2i(2, 2)), "a pillar inside the room")
	check(outer.has(Vector2i(0, 2)) and outer.has(Vector2i(4, 4)), "the room's border")
	check(outer.has(Vector2i(7, 0)), "a wall outside any room")
	check_eq(outer.size(), 17, "border and corridor wall")

func test_rows_merge() -> void:
	var cells: Array[Vector2i] = [Vector2i(2, 0), Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(3, 1)]
	check_eq(FogOfWar.merge_rows(cells), [Rect2i(0, 0, 3, 1), Rect2i(0, 1, 1, 1), Rect2i(3, 1, 1, 1)], "rows")

func test_walls_hide_what_is_behind() -> void:
	var space := PhysicsServer2D.space_create()
	PhysicsServer2D.space_set_active(space, true)
	var shape := PhysicsServer2D.rectangle_shape_create()
	PhysicsServer2D.shape_set_data(shape, Vector2(32, 200))
	var wall := PhysicsServer2D.body_create()
	PhysicsServer2D.body_set_mode(wall, PhysicsServer2D.BODY_MODE_STATIC)
	PhysicsServer2D.body_add_shape(wall, shape)
	PhysicsServer2D.body_set_collision_layer(wall, CombatServer.SIGHT_LAYER)
	PhysicsServer2D.body_set_state(wall, PhysicsServer2D.BODY_STATE_TRANSFORM, Transform2D(0, Vector2(100, 0)))
	PhysicsServer2D.body_set_space(wall, space)
	var state := PhysicsServer2D.space_get_direct_state(space)
	check(not FogOfWar.can_see(state, Vector2.ZERO, Vector2(200, 0)), "behind the wall")
	check(FogOfWar.can_see(state, Vector2.ZERO, Vector2(0, 200)), "beside the wall")
	check(FogOfWar.can_see(state, Vector2.ZERO, Vector2(200, 580)), "a shoulder past its end")
	PhysicsServer2D.body_set_collision_layer(wall, CombatServer.WALL_LAYER)
	check(FogOfWar.can_see(state, Vector2.ZERO, Vector2(200, 0)), "a wall off the sight layer")
	PhysicsServer2D.free_rid(wall)
	PhysicsServer2D.free_rid(shape)
	PhysicsServer2D.free_rid(space)
