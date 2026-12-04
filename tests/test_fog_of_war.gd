extends "res://tests/test_case.gd"
## Fog of war: what casts a shadow also hides players behind it, and the other
## way round, so you never see a shadow with someone visible in it.

const TILE_SETS := [
	"res://src/assets/maps/catacombs/tiles.tres",
	"res://src/assets/maps/debug/tiles.tres",
	"res://src/assets/maps/tutorial/tiles.tres",
	"res://src/assets/maps/tokyo_ruins/tiles.tres",
]

func _sight_layer(tiles: TileSet) -> int:
	for i in tiles.get_physics_layers_count():
		if tiles.get_physics_layer_collision_layer(i) == CombatServer.SIGHT_LAYER:
			return i
	return -1

func test_shadows_and_sight_match() -> void:
	for path in TILE_SETS:
		var tiles: TileSet = load(path)
		var sight := _sight_layer(tiles)
		check(sight >= 0 and tiles.get_occlusion_layers_count() > 0, "%s has no sight layer" % path.get_file())
		if sight < 0:
			continue
		var blocking := 0
		for s in tiles.get_source_count():
			var source := tiles.get_source(tiles.get_source_id(s)) as TileSetAtlasSource
			var data := source.get_tile_data(Vector2i.ZERO, 0)
			var shadow := data.get_occluder_polygons_count(0) > 0
			var blocks := data.get_collision_polygons_count(sight) > 0
			check_eq(shadow, blocks, "%s source %d: shadow and sight" % [path.get_file(), s])
			if blocks:
				blocking += 1
				check(data.get_collision_polygons_count(0) > 0, "%s source %d blocks sight but not walking" % [path.get_file(), s])
		check(blocking > 0, "%s: nothing blocks sight" % path.get_file())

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
