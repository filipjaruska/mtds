@tool
extends Resource
class_name MapLayoutRules
## How a map's rooms are joined each match. Set on the map's root node; use
## "Check 20 layouts" there to see the result.
## Indoors: corridors are tunnels in solid rock. Outdoors: roads on open ground
## with a wall around the whole map.

## Corridor width in tiles, and doorway width, unless a link or doorway sets its own.
@export_range(1, 8) var corridor_tiles: int = 3
## Drop a link whose corridor is this many times longer than the straight line.
@export_range(1.0, 5.0, 0.1) var max_detour: float = 1.3
## How much corridors avoid turning (higher = longer straight runs).
@export_range(0.0, 20.0, 0.5) var turn_cost: float = 3.0
## How far outside the rooms corridors may wander, in tiles.
@export_range(2, 60) var padding_tiles: int = 12
## Longest corridor allowed in tiles, unless it's the only way in (0 = no limit).
@export_range(0, 300) var max_corridor_tiles: int = 0
## Extra corridors between nearby rooms each match (loops, flanks).
@export_range(0, 20) var extra_corridors_min: int = 0
@export_range(0, 20) var extra_corridors_max: int = 0
@export_group("Room placement")
## Spreads rooms out (above 1) or pulls them in (below 1) each match. 1 = as painted.
@export_range(0.5, 3.0, 0.05) var spread_min: float = 1.0
@export_range(0.5, 3.0, 0.05) var spread_max: float = 1.0
## Pulling rooms together stops this many tiles from the rooms nearer the
## middle, so corridors still fit between them.
@export_range(0, 20) var room_gap_min: int = 4
## Rooms in a swap group trade places each match. Turn off while building.
@export var shuffle_rooms: bool = true
@export_group("Corridor tiles")
## Its physics must be on layer 3 "walls".
@export var tile_set: TileSet
## Corridor floor (outdoors: the roads): tile set source id and atlas coords.
@export var floor_source_id: int = 1
@export var floor_atlas_coords: Vector2i = Vector2i.ZERO
## Corridor walls (outdoors: the wall round the map): tile set source id and atlas coords.
@export var wall_source_id: int = 2
@export var wall_atlas_coords: Vector2i = Vector2i.ZERO
@export_group("Outdoors")
## Roads instead of tunnels, ground between rooms and a wall around the map.
@export var outdoors: bool = false
## The ground between rooms and roads: tile set source id and atlas coords.
@export var ground_source_id: int = 0
@export var ground_atlas_coords: Vector2i = Vector2i.ZERO
## Ground beyond the outermost room or road, in tiles.
@export_range(1, 40) var border_tiles: int = 6
## Square instead of rectangle.
@export var square: bool = false
@export_group("Editor")
## Keeps the preview on one layout while you edit (0 = random).
@export var preview_seed: int = 0

const TILE := 64
