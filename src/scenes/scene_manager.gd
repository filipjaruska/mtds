@tool
extends Node2D
class_name GameMap
## GameMap: root of a playable map. Builds the room layout each match, spawns
## players and owns map-wide network objects (dropped pickups).
## New map: duplicate map_template.tscn and follow the notes on its root.

const RULES: GameRules = preload("res://src/game_rules.tres")

const WEAPON_PICKUP_SCENE := preload("res://src/entities/weapons/weapon_pickup.tscn")
## Rejects drop requests farther than this from the player.
const MAX_DROP_DISTANCE := 200.0
const MAX_SHOT_WAIT_MSEC := 10000
## Respawn away from enemies: best of this many random spawn points.
const RESPAWN_PICKS := 3
## The empty sync that keeps a node's RPCs to the match (see _scope_rpcs).
const RPC_SCOPE := "RpcScope"
static var _no_properties := SceneReplicationConfig.new()

@export var playerScene: PackedScene
## Spawn points this map must have. 0 = the max players in game_rules.tres.
@export_range(0, 8) var spawn_points_needed: int = 0
## How rooms are joined: corridors, gaps, shuffling.
@export var layout_rules: MapLayoutRules:
	set(value):
		layout_rules = value
		update_configuration_warnings()
## Events that can happen on this map, each with its timing and chance.
@export var events: Array[EventSpec] = []
## Match length. 0 = Match Seconds in game_rules.tres.
@export_range(0.0, 36000.0, 10.0, "suffix:s") var match_seconds: float = 0.0
## Used only without a Music node. Empty = Match Music in sounds.tres.
@export var music: AudioStream
## Respawn at a spawn point far from enemies instead of a random one.
@export var respawn_away_from_enemies: bool = false
@export_tool_button("Reroll layout preview", "RandomNumberGenerator") var reroll_preview := _preview_layout
@export_tool_button("Clear layout preview", "Remove") var clear_preview := _clear_preview
## Prints a summary of 20 layouts to the Output panel.
@export_tool_button("Check 20 layouts", "Search") var check_layouts := _print_layout_report

var rooms: Array[MapRoom] = []
## Spots placed next to rooms (not inside) -> the room they move with.
var _room_of := {}
## Room -> how far it moved, in tiles.
var _built_offsets := {}
## NPC walk grid, built on first use.
var _walk: AStarGrid2D = null
var _dropped_pickup_count: int = 0
var _dropped_card_count: int = 0

func _ready():
	if Engine.is_editor_hint():
		# Re-check the map whenever something in it changes.
		get_tree().node_added.connect(_on_editor_tree_changed)
		get_tree().node_removed.connect(_on_editor_tree_changed)
		get_tree().node_renamed.connect(_on_editor_tree_changed)
		return
	# Every sync and RPC in the map, now and later, sends only to _receives_updates.
	get_tree().node_added.connect(_on_node_added_in_match)
	_scope_rpcs(self)
	for node in find_children("*", "", true, false):
		_on_node_added_in_match(node)
	var combat := CombatServer.new()
	combat.name = "Combat"
	add_child(combat)
	if has_layout():
		build_layout(GameManager.map_seed)
		if not multiplayer.is_server():
			_report_layout.rpc_id(1, layout_signature())
	var director := EventDirector.new()
	director.name = "Events"
	director.specs = events
	add_child(director)

	var team_mode := GameManager.is_team_mode()
	var spawns := spawn_points()
	var spawn_teams := spawn_teams_of(spawns)
	for player_id in GameManager.players:
		var data: Dictionary = GameManager.players[player_id]
		var currentPlayer = playerScene.instantiate()
		currentPlayer.name = str(player_id)
		currentPlayer.set_multiplayer_authority(player_id)
		currentPlayer.set_player_name(str(data.name))
		# Team colors replace player colors in team matches.
		var color: Color = TeamRules.COLORS[GameManager.get_team(player_id)] if team_mode else _player_color_from_data(data)
		currentPlayer.set_player_color(color)
		add_child(currentPlayer)
		var index := TeamRules.first_spawn(GameManager.players, player_id, team_mode, spawn_teams)
		if index >= 0:
			currentPlayer.global_position = spawns[index].global_position

	multiplayer.peer_disconnected.connect(_on_peer_disconnected)

var _soundtrack: Soundtrack = null

## The map's Music node, or null.
func get_soundtrack() -> Soundtrack:
	if _soundtrack == null:
		for node in find_children("*", "MapMusic", true, false):
			if not _in_preview(node):
				_soundtrack = node.soundtrack()
				break
	return _soundtrack

func _exit_tree() -> void:
	if get_tree().node_added.is_connected(_on_node_added_in_match):
		get_tree().node_added.disconnect(_on_node_added_in_match)

func _on_node_added_in_match(node: Node) -> void:
	if not is_ancestor_of(node):
		return
	if node is MultiplayerSynchronizer:
		node.add_visibility_filter(_receives_updates)
		# It was made visible to everyone on entering the tree: undo that before it sends.
		node.update_visibility()
	else:
		_scope_rpcs(node)

## Godot sends a node's RPCs only to peers one of its syncs is visible to, so a
## node with RPCs gets an empty sync that follows _receives_updates.
func _scope_rpcs(node: Node) -> void:
	var script := node.get_script() as Script
	if script == null or script.get_rpc_config().is_empty() or node.has_node(RPC_SCOPE):
		return
	var scope := MultiplayerSynchronizer.new()
	scope.name = RPC_SCOPE # the same path on every peer
	scope.replication_config = _no_properties
	scope.add_visibility_filter(_receives_updates)
	node.add_child(scope, false, Node.INTERNAL_MODE_BACK)

## Host: the other players in this match, for RPCs sent one by one.
func peers_in_match() -> Array[int]:
	var out: Array[int] = []
	for peer in multiplayer.get_peers():
		if _receives_updates(peer):
			out.append(peer)
	return out

## The host and players in this match. Not late joiners (they have no map yet).
func _receives_updates(peer: int) -> bool:
	return peer == 1 or has_node(str(peer))

func _on_peer_disconnected(id: int) -> void:
	var player_node := get_node_or_null(str(id))
	if player_node:
		player_node.queue_free()

func _player_color_from_data(player_data: Dictionary) -> Color:
	var color_value: Variant = player_data.get("color", Color.WHITE)
	if color_value is Color:
		var tint: Color = color_value
		tint.a = 1.0
		return tint
	if typeof(color_value) == TYPE_STRING:
		var tint := Color.html(str(color_value))
		tint.a = 1.0
		return tint
	return Color.WHITE

## Owner -> host. Send before the new loadout syncs, so the host still sees the weapon.
@rpc("any_peer", "call_local", "reliable")
func request_weapon_drop(def_id: StringName, pos: Vector2, ammo: int = -1, wait: int = 0) -> void:
	if not multiplayer.is_server():
		return
	var player := get_node_or_null(str(multiplayer.get_remote_sender_id()))
	if player == null or not WeaponDefs.has(def_id):
		return
	var holder: WeaponHolder = player.get_weapon_holder()
	if holder == null or not holder.has_weapon(def_id):
		return
	if pos.distance_to(player.global_position) > MAX_DROP_DISTANCE:
		pos = player.global_position
	_dropped_pickup_count += 1
	var pickup_name := "DroppedWeapon_%d" % _dropped_pickup_count
	_spawn_weapon_pickup.rpc(def_id, pos, pickup_name)
	get_node(pickup_name).keep_state(ammo, clampi(wait, 0, MAX_SHOT_WAIT_MSEC))

## Host only.
func spawn_weapon_pickup(def_id: StringName, pos: Vector2) -> void:
	if not multiplayer.is_server() or not WeaponDefs.has(def_id):
		return
	_dropped_pickup_count += 1
	_spawn_weapon_pickup.rpc(def_id, pos, "DroppedWeapon_%d" % _dropped_pickup_count)

## Host only.
func spawn_card_pickup(def_id: StringName, pos: Vector2) -> void:
	if not multiplayer.is_server() or PowerupDefs.get_def(def_id) == null:
		return
	_dropped_card_count += 1
	_spawn_card_pickup.rpc(def_id, pos, "DroppedCard_%d" % _dropped_card_count)

@rpc("authority", "call_local", "reliable")
func _spawn_card_pickup(def_id: StringName, pos: Vector2, node_name: String) -> void:
	var def := PowerupDefs.get_def(def_id)
	if def == null or has_node(node_name):
		return
	var pickup := PowerupPickup.create_pickup(def, pos)
	pickup.name = node_name
	add_child(pickup)

## Same name on every peer so RPCs resolve; parented to the map so they go with it.
@rpc("authority", "call_local", "reliable")
func _spawn_weapon_pickup(def_id: StringName, pos: Vector2, node_name: String) -> void:
	var def := WeaponDefs.get_def(def_id)
	if def == null or has_node(node_name):
		return
	var pickup = WEAPON_PICKUP_SCENE.instantiate()
	pickup.name = node_name
	pickup.position = pos
	pickup.setup(def)
	add_child(pickup)
	if def.despawns and multiplayer.is_server():
		pickup.despawn_after(RULES.dropped_weapon_seconds)

# --- Rooms --------------------------------------------------------------------------

func has_layout() -> bool:
	return not map_rooms().is_empty()

## Sorted by path so every peer agrees.
func map_rooms() -> Array[MapRoom]:
	var out: Array[MapRoom] = []
	for node in find_children("*", "MapRoom", true, false):
		if not _in_preview(node):
			out.append(node)
	out.sort_custom(func(a, b): return String(get_path_to(a)) < String(get_path_to(b)))
	return out

func _corridor_width() -> int:
	return layout_rules.corridor_tiles if layout_rules else 3

func _room_origin(room: MapRoom) -> Vector2i:
	return Vector2i((_map_point(room) / MapRoom.TILE).round())

func layout_input() -> Dictionary:
	var width := _corridor_width()
	var rooms_in: Array = []
	for room in map_rooms():
		var origin := _room_origin(room)
		var cells := {}
		for cell in room.cells():
			cells[cell + origin] = true
		var rect := room.used_rect()
		var doors: Array = []
		for door in room.doors():
			var door_cells: Array[Vector2i] = []
			for cell in door.cells(door.gap_width()):
				door_cells.append(cell + origin)
			doors.append({"cells": door_cells, "facing": int(door.facing)})
		rooms_in.append({"id": String(get_path_to(room)), "cells": cells, "anchor": origin + rect.get_center(),
			"group": room.swap_group, "gated": room.gated, "chance": room.chance, "doors": doors})
	var spots := {}
	for spot in find_children("*", "RoomSpot", true, false):
		if spot.group != &"":
			spots.get_or_add(spot.group, []).append(Vector2i((_map_point(spot) / MapRoom.TILE).floor()))
	var links: Array = []
	for link in find_children("*", "RoomLink", true, false):
		var a: MapRoom = link.from_room()
		var b: MapRoom = link.to_room()
		if a and b:
			links.append({"a": String(get_path_to(a)), "b": String(get_path_to(b)), "chance": link.chance, "width": link.width})
	var settings := {"width": width}
	if layout_rules:
		settings["turn_cost"] = layout_rules.turn_cost
		settings["max_detour"] = layout_rules.max_detour
		settings["padding"] = layout_rules.padding_tiles
		settings["max_length"] = layout_rules.max_corridor_tiles
		settings["extra_min"] = layout_rules.extra_corridors_min
		settings["extra_max"] = layout_rules.extra_corridors_max
		settings["spread_min"] = layout_rules.spread_min
		settings["spread_max"] = layout_rules.spread_max
		settings["min_gap"] = layout_rules.room_gap_min
		settings["shuffle"] = layout_rules.shuffle_rooms
	return {"rooms": rooms_in, "spots": spots, "links": links, "settings": settings}

func plan_layout(seed_value: int) -> Dictionary:
	return LayoutPlanner.plan(layout_input(), seed_value)

## Every peer builds from the same seed, so node paths match for RPCs.
func build_layout(seed_value: int) -> Dictionary:
	for variants: RoomVariants in find_children("*", "RoomVariants", true, false):
		if not _in_preview(variants):
			variants.keep(variants.pick(seed_value))
	var plan := plan_layout(seed_value)
	if not plan.ok:
		push_warning("Map %s, layout %d: %s" % [name, seed_value, "; ".join(plan.problems)])
	var left_out := {}
	for id in plan.get("skipped", []):
		var room := get_node_or_null(NodePath(id)) as MapRoom
		if room:
			left_out[room] = true
	_room_of = _rooms_under_loose_things()
	for node in _room_of.keys():
		if left_out.has(_room_of[node]):
			_room_of.erase(node)
			_take_out(node)
	for room in left_out:
		_take_out(room)
	rooms = map_rooms()
	for node in _room_of:
		var moved: Vector2i = plan.offsets.get(String(get_path_to(_room_of[node])), Vector2i.ZERO)
		node.position += Vector2(moved) * MapRoom.TILE
	for room in rooms:
		var id := String(get_path_to(room))
		var doors := room.doors()
		for i in range(doors.size()):
			var used: Dictionary = plan.doors.get(LayoutPlanner.door_key(id, i), {})
			if used.is_empty():
				room.seal_door(doors[i])
				continue
			room.seal_door(doors[i], used.open)
			if used.state == LayoutPlanner.GATE:
				room.add_gate(doors[i], used.open)
		room.position += Vector2(plan.offsets.get(id, Vector2i.ZERO)) * MapRoom.TILE
		_built_offsets[room] = plan.offsets.get(id, Vector2i.ZERO)
	if layout_rules and layout_rules.tile_set:
		var corridors := Node2D.new()
		corridors.name = "Corridors"
		add_child(corridors)
		move_child(corridors, 0)
		var floor_layer := _tile_layer(corridors, "Floor", -10)
		var walls := _tile_layer(corridors, "Walls", 0)
		for cell in plan.floor:
			floor_layer.set_cell(cell, layout_rules.floor_source_id, layout_rules.floor_atlas_coords)
		if layout_rules.outdoors:
			var ground := _tile_layer(corridors, "Ground", -11)
			var area := outdoor_area(plan)
			for x in range(area.position.x, area.end.x):
				for y in range(area.position.y, area.end.y):
					var cell := Vector2i(x, y)
					if x == area.position.x or y == area.position.y or x == area.end.x - 1 or y == area.end.y - 1:
						walls.set_cell(cell, layout_rules.wall_source_id, layout_rules.wall_atlas_coords)
					else:
						ground.set_cell(cell, layout_rules.ground_source_id, layout_rules.ground_atlas_coords)
		else:
			for cell in plan.walls:
				walls.set_cell(cell, layout_rules.wall_source_id, layout_rules.wall_atlas_coords)
	return plan

## Removed from the tree now so find_children skips it, freed later.
func _take_out(node: Node) -> void:
	node.get_parent().remove_child(node)
	node.queue_free()

func _tile_layer(parent: Node, layer_name: String, z: int) -> TileMapLayer:
	var layer := TileMapLayer.new()
	layer.name = layer_name
	layer.tile_set = layout_rules.tile_set
	layer.z_index = z
	parent.add_child(layer)
	return layer

## Outdoor maps: the ground rectangle around everything, wall included.
func outdoor_area(plan: Dictionary) -> Rect2i:
	var rect := Rect2i()
	var first := true
	var skipped: Array = plan.get("skipped", [])
	for room in map_rooms():
		if skipped.has(String(get_path_to(room))):
			continue
		var used := room.used_rect()
		var offset: Vector2i = plan.offsets.get(String(get_path_to(room)), Vector2i.ZERO)
		var placed := Rect2i(used.position + _painted_origin(room) + offset, used.size)
		rect = placed if first else rect.merge(placed)
		first = false
	for cell in plan.floor:
		rect = rect.expand(cell).expand(cell + Vector2i.ONE)
	rect = rect.grow(layout_rules.border_tiles + 1)
	if layout_rules.square:
		var side := maxi(rect.size.x, rect.size.y)
		@warning_ignore("integer_division")
		rect = Rect2i(rect.get_center() - Vector2i(side, side) / 2, Vector2i(side, side))
	return rect

func _painted_origin(room: MapRoom) -> Vector2i:
	var origin := _room_origin(room)
	if rooms.has(room) and _built_offsets.has(room):
		origin -= _built_offsets[room]
	return origin

## Compared with the host's to catch peers that built a different map.
func layout_signature() -> int:
	var parts: Array = []
	for room in rooms:
		parts.append("%s@%s" % [room.name, room.position])
	var corridors := get_node_or_null("Corridors/Floor") as TileMapLayer
	parts.append(corridors.get_used_cells().size() if corridors else 0)
	return hash(parts)

var layout_agreed: Array[int] = []
var layout_differs: Array[int] = []

## Peer -> host. A mismatch means the layout code differs between builds.
@rpc("any_peer", "reliable")
func _report_layout(signature: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if signature == layout_signature():
		layout_agreed.append(peer)
	else:
		layout_differs.append(peer)
		push_error("Map %s: player %d built a different layout from the host's (seed %d)." % [name, peer, GameManager.map_seed])

## Host -> everyone: opens or closes every gated room and EventGate with this name.
@rpc("authority", "call_local", "reliable")
func set_gate_open(gate: StringName, open: bool) -> void:
	_play_gate_sounds(gate, open)
	for room in rooms:
		if room.gate == gate:
			room.set_gates_open(open)
	for door: EventGate in find_children("*", "EventGate", true, false):
		if door.gate == gate:
			door.set_open(open)
	_walk = null

func _play_gate_sounds(gate: StringName, open: bool) -> void:
	var doors: Array = []
	for room in rooms:
		if room.gate == gate:
			doors.append_array(room.gates)
	for door: EventGate in find_children("*", "EventGate", true, false):
		if door.gate == gate:
			doors.append(door)
	for door in doors:
		if is_instance_valid(door) and door.is_inside_tree() and door.is_open() != open:
			AudioManager.play_at(AudioManager.BANK.gate_open if open else AudioManager.BANK.gate_close, door.global_position)

func _preview_layout() -> void:
	_clear_preview()
	var seed_value := layout_rules.preview_seed if layout_rules and layout_rules.preview_seed != 0 else randi()
	var plan := plan_layout(seed_value)
	var preview: Node2D = load("res://src/scenes/layout/layout_preview.gd").new()
	preview.name = "LayoutPreview"
	preview.plan = plan
	if layout_rules and layout_rules.outdoors:
		preview.outdoor_area = outdoor_area(plan)
	for room in map_rooms():
		var id := String(get_path_to(room))
		var origin := _room_origin(room)
		var offset: Vector2i = plan.offsets.get(id, Vector2i.ZERO)
		var cells: Array = room.cells().keys().map(func(c): return c + origin)
		var rect := room.used_rect()
		var left_out: bool = plan.get("skipped", []).has(id)
		preview.placed.append({"room": room, "offset": offset, "cells": cells, "rect": Rect2i(rect.position + origin, rect.size), "left_out": left_out})
		if left_out:
			continue
		var doors := room.doors()
		for i in range(doors.size()):
			var used: Dictionary = plan.doors.get(LayoutPlanner.door_key(id, i), {})
			var gap := doors[i].cells(doors[i].gap_width())
			for k in range(gap.size()):
				var state: String = used.state if not used.is_empty() and used.open.has(k) else ""
				preview.doors.append({"cell": gap[k] + origin + offset, "state": state})
	add_child(preview) # no owner, so it's never saved
	var size := layout_size(plan)
	print("Layout preview of %s, seed %d: %d corridors (%d tiles, longest %d), %d x %d tiles, rooms spread x%.2f%s%s" % [
		name, seed_value, plan.links.size(), plan.floor.size(), plan.get("longest", 0), size.x, size.y, plan.get("spread", 1.0),
		"" if plan.get("skipped", []).is_empty() else ", left out: " + ", ".join(plan.skipped.map(func(id): return String(id).get_file())),
		"" if plan.ok else ". Problems: " + "; ".join(plan.problems)])

## Layout bounds in tiles.
func layout_size(plan: Dictionary) -> Vector2i:
	if layout_rules and layout_rules.outdoors:
		return outdoor_area(plan).size
	var rect := Rect2i()
	var first := true
	var skipped: Array = plan.get("skipped", [])
	for room in map_rooms():
		var id := String(get_path_to(room))
		if skipped.has(id):
			continue
		var used := room.used_rect()
		var placed := Rect2i(used.position + _painted_origin(room) + plan.offsets.get(id, Vector2i.ZERO), used.size)
		rect = placed if first else rect.merge(placed)
		first = false
	for cell in plan.floor:
		rect = rect.expand(cell).expand(cell + Vector2i.ONE)
	return rect.size

func layout_report(seeds: Array) -> PackedStringArray:
	var lines := PackedStringArray()
	if not has_layout():
		lines.append("%s has no rooms: it is used as painted." % name)
		return lines
	var sizes: Array[int] = []
	var widths: Array[int] = []
	var heights: Array[int] = []
	var tiles: Array[int] = []
	var longest := 0
	var longest_between := ""
	var too_long := 0
	var extra := 0
	var with_problems := 0
	var left_out := {}
	var problems := {}
	for seed_value in seeds:
		var plan := plan_layout(seed_value)
		var size := layout_size(plan)
		widths.append(size.x)
		heights.append(size.y)
		sizes.append(size.x * size.y)
		tiles.append(plan.floor.size())
		for link in plan.links:
			if link.size() > 3 and int(link[3]) > longest:
				longest = int(link[3])
				longest_between = "%s - %s" % [String(link[0]).get_file(), String(link[1]).get_file()]
		too_long += int(plan.get("too_long", 0))
		extra += plan.links.filter(func(l): return l[2]).size()
		for id in plan.get("skipped", []):
			left_out[id] = left_out.get(id, 0) + 1
		if not plan.ok:
			with_problems += 1
			for problem in plan.problems:
				problems[problem] = true
	var n := seeds.size()
	lines.append("%s, %d layouts:" % [name, n])
	lines.append("  size %d-%d x %d-%d tiles" % [widths.min(), widths.max(), heights.min(), heights.max()])
	lines.append("  corridors %d-%d tiles in all, the longest %d (%s)%s" % [tiles.min(), tiles.max(), longest, longest_between,
		"" if layout_rules == null or layout_rules.max_corridor_tiles <= 0 else " (max %d; longer only where nothing else fit: %d)" % [layout_rules.max_corridor_tiles, too_long]])
	lines.append("  added corridors (extra, or to reach a room): %.1f a layout" % (float(extra) / n))
	for room in map_rooms():
		if room.chance < 1.0:
			var id := String(get_path_to(room))
			lines.append("  %s: there in %d%% (chance %d%%)" % [room.name, roundi(100.0 * (n - left_out.get(id, 0)) / n), roundi(room.chance * 100.0)])
	if with_problems == 0:
		lines.append("  no problems")
	else:
		lines.append("  %d with problems: %s" % [with_problems, "; ".join(problems.keys())])
	return lines

func _print_layout_report() -> void:
	print("\n".join(layout_report(range(1, 21))))

func _clear_preview() -> void:
	var holder := get_node_or_null("LayoutPreview")
	if holder:
		remove_child(holder)
		holder.queue_free()

# --- Walking (NPCs) ----------------------------------------------------------------

## Floor tiles with no collision, outside closed rooms. Rebuilt when gates change.
func walk_grid() -> AStarGrid2D:
	if _walk == null:
		_walk = _build_walk_grid()
	return _walk

func _build_walk_grid() -> AStarGrid2D:
	var floor_cells := {}
	var solid := {}
	for layer: TileMapLayer in find_children("*", "TileMapLayer", true, false):
		if _in_preview(layer) or layer.tile_set == null:
			continue
		var origin := Vector2i((_map_point(layer) / MapRoom.TILE).round())
		var physics := layer.tile_set.get_physics_layers_count()
		for cell in layer.get_used_cells():
			var data := layer.get_cell_tile_data(cell)
			var blocks := false
			for i in range(physics):
				if data and data.get_collision_polygons_count(i) > 0:
					blocks = true
			if blocks:
				solid[cell + origin] = true
			else:
				floor_cells[cell + origin] = true
	for room in rooms:
		if room.is_closed():
			var origin := _room_origin(room)
			for cell in room.cells():
				solid[cell + origin] = true
	for cell in _prop_cells():
		solid[cell] = true
	var grid := AStarGrid2D.new()
	grid.cell_size = Vector2(MapRoom.TILE, MapRoom.TILE)
	grid.offset = grid.cell_size * 0.5
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	if floor_cells.is_empty():
		grid.region = Rect2i(0, 0, 1, 1)
		grid.update()
		grid.set_point_solid(Vector2i.ZERO)
		return grid
	var first: Vector2i = floor_cells.keys()[0]
	var region := Rect2i(first, Vector2i.ONE)
	for cell in floor_cells:
		region = region.expand(cell).expand(cell + Vector2i.ONE)
	grid.region = region
	grid.update()
	grid.fill_solid_region(region, true)
	for cell in floor_cells:
		if not solid.has(cell):
			grid.set_point_solid(cell, false)
	return grid

## Tiles under StaticBody2D props on the walls layer, so NPCs walk around them.
func _prop_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for prop: StaticBody2D in find_children("*", "StaticBody2D", true, false):
		if prop is RoomGate or prop.is_queued_for_deletion() or _in_preview(prop) \
				or not (prop.collision_layer & CombatServer.WALL_LAYER):
			continue
		for shape in prop.get_children():
			var box := Rect2()
			if shape is CollisionShape2D and shape.shape:
				box = shape.shape.get_rect()
			elif shape is CollisionPolygon2D and not shape.polygon.is_empty():
				box = Rect2(shape.polygon[0], Vector2.ZERO)
				for point in shape.polygon:
					box = box.expand(point)
			else:
				continue
			var area: Rect2 = _map_transform(shape) * box
			var from := Vector2i((area.position / MapRoom.TILE).floor())
			var to := Vector2i((area.end / MapRoom.TILE).floor())
			for x in range(from.x, to.x + 1):
				for y in range(from.y, to.y + 1):
					out.append(Vector2i(x, y))
	return out

func forget_walk_grid() -> void:
	_walk = null

## Empty when there's no path.
func find_path(from: Vector2, to: Vector2) -> PackedVector2Array:
	var grid := walk_grid()
	var a := Vector2i((from / MapRoom.TILE).floor())
	var b := Vector2i((to / MapRoom.TILE).floor())
	a = _open_cell_near(grid, a) # e.g. a boss standing on his pedestal
	if not grid.is_in_boundsv(a) or not grid.is_in_boundsv(b) or grid.is_point_solid(b):
		return PackedVector2Array()
	return grid.get_point_path(a, b, true)

func _open_cell_near(grid: AStarGrid2D, cell: Vector2i) -> Vector2i:
	if not grid.is_in_boundsv(cell) or not grid.is_point_solid(cell):
		return cell
	for reach in range(1, 4):
		for dy in range(-reach, reach + 1):
			for dx in range(-reach, reach + 1):
				var near := cell + Vector2i(dx, dy)
				if maxi(absi(dx), absi(dy)) == reach and grid.is_in_boundsv(near) and not grid.is_point_solid(near):
					return near
	return cell

func random_walkable_point(rng: RandomNumberGenerator, fallback: Vector2 = Vector2.ZERO) -> Vector2:
	var grid := walk_grid()
	var region := grid.region
	for attempt in range(200):
		var cell := Vector2i(rng.randi_range(region.position.x, region.end.x - 1), rng.randi_range(region.position.y, region.end.y - 1))
		if not grid.is_point_solid(cell):
			return grid.get_point_position(cell)
	return fallback

# --- Spawn points -----------------------------------------------------------------

## Excludes closed rooms. Fixed maps keep their 0, 1, 2... order.
func spawn_points() -> Array[Node2D]:
	var out: Array[Node2D] = []
	for node in find_children("*", "", true, false):
		if not (node is SpawnPoint or node.is_in_group("PlayerSpawnLocation")):
			continue
		if _in_closed_room(node) or _in_preview(node):
			continue
		out.append(node)
	if out.all(func(n): return String(n.name).is_valid_int()):
		out.sort_custom(func(a, b): return String(a.name).to_int() < String(b.name).to_int())
	return out

func spawn_teams_of(spawns: Array[Node2D]) -> Array[int]:
	var teams: Array[int] = []
	# Shuffled maps always split west/east, numbers would mix the sides.
	var numbered := not has_layout() and spawns.all(func(n): return String(n.name).is_valid_int())
	var xs: Array = spawns.map(func(n): return _map_point(n).x)
	xs.sort()
	var middle := 0.0
	if not xs.is_empty():
		@warning_ignore("integer_division")
		middle = (float(xs[(xs.size() - 1) / 2]) + float(xs[xs.size() / 2])) * 0.5
	for spawn in spawns:
		if spawn is SpawnPoint and spawn.team != SpawnPoint.Team.AUTO:
			teams.append(spawn.team)
		elif numbered:
			teams.append(String(spawn.name).to_int() % TeamRules.TEAM_COUNT)
		else:
			teams.append(0 if _map_point(spawn).x <= middle else 1)
	return teams

## Host only.
func random_spawn_position(player_id: int) -> Vector2:
	var spawns := spawn_points()
	if spawns.is_empty():
		return Vector2.ZERO
	var choices := TeamRules.respawn_choices(GameManager.get_team(player_id), spawn_teams_of(spawns), GameManager.is_team_mode())
	var pick: int = choices.pick_random()
	if respawn_away_from_enemies:
		var best := _enemy_distance(spawns[pick].global_position, player_id)
		for attempt in range(RESPAWN_PICKS - 1):
			var other: int = choices.pick_random()
			var distance := _enemy_distance(spawns[other].global_position, player_id)
			if distance > best:
				best = distance
				pick = other
	return spawns[pick].global_position

## INF when there are no enemies.
func _enemy_distance(at: Vector2, player_id: int) -> float:
	var nearest := INF
	for player in get_tree().get_nodes_in_group("Player"):
		var id := str(player.name).to_int()
		var health = player.get_node_or_null("HealthComponent")
		if id == player_id or GameManager.are_teammates(id, player_id) or health == null or not health.in_play():
			continue
		nearest = minf(nearest, at.distance_to(player.global_position))
	return nearest

func _in_closed_room(node: Node) -> bool:
	var room := room_of(node)
	return room != null and room.is_closed()

func room_of(node: Node) -> MapRoom:
	var parent := node.get_parent()
	while parent and parent != self:
		if parent is MapRoom:
			return parent
		parent = parent.get_parent()
	if _room_of.has(node):
		return _room_of[node]
	if rooms.is_empty() and node is Node2D:
		return _painted_rooms().get(Vector2i((_map_point(node) / MapRoom.TILE).floor()))
	return null

func _painted_rooms() -> Dictionary:
	var out := {}
	for room in map_rooms():
		var origin := _room_origin(room)
		for cell in room.cells():
			out[cell + origin] = room
	return out

func _loose_things() -> Array[Node2D]:
	var out: Array[Node2D] = []
	for node in find_children("*", "", true, false):
		if not (node is SpawnPoint or node is WeaponSpawner or node is PowerupSpawner or node.is_in_group("PlayerSpawnLocation")):
			continue
		if _in_preview(node):
			continue
		var parent := node.get_parent()
		var inside_room := false
		while parent and parent != self:
			if parent is MapRoom:
				inside_room = true
			parent = parent.get_parent()
		if not inside_room:
			out.append(node)
	return out

func _rooms_under_loose_things() -> Dictionary:
	var painted := _painted_rooms()
	var out := {}
	for node in _loose_things():
		var room = painted.get(Vector2i((_map_point(node) / MapRoom.TILE).floor()))
		if room:
			out[node] = room
	return out

func _in_preview(node: Node) -> bool:
	var preview := get_node_or_null("LayoutPreview")
	return preview != null and preview.is_ancestor_of(node)

## Works outside the scene tree too.
func _map_point(node: Node2D) -> Vector2:
	var pos := Vector2.ZERO
	var current: Node = node
	while current and current != self and current is Node2D:
		pos = (current as Node2D).transform * pos
		current = current.get_parent()
	return pos

## Works outside the scene tree too.
func _map_transform(node: Node2D) -> Transform2D:
	var xform := Transform2D.IDENTITY
	var current: Node = node
	while current and current != self and current is Node2D:
		xform = (current as Node2D).transform * xform
		current = current.get_parent()
	return xform

func _spawns_needed() -> int:
	# GameRules' script doesn't run in the editor; read it as plain data.
	var max_players = RULES.get("max_players")
	return spawn_points_needed if spawn_points_needed > 0 else (int(max_players) if max_players != null else 8)

func _spawn_count() -> int:
	var count := 0
	for node in find_children("*", "", true, false):
		if (node is SpawnPoint or node.is_in_group("PlayerSpawnLocation")) and not _in_preview(node) and not _in_gated_room(node):
			count += 1
	return count

func _in_gated_room(node: Node) -> bool:
	var room := room_of(node)
	return room != null and (room.gated or room.chance < 1.0)

func layout_problems(seeds: Array) -> PackedStringArray:
	var out := PackedStringArray()
	var counts := {}
	for node in find_children("*", "WeaponSpawner", true, false):
		if node.weapon_def and not _in_preview(node):
			counts[node.weapon_def.id] = counts.get(node.weapon_def.id, 0) + 1
	for def in WeaponDefs.all():
		if not def.one_location:
			continue
		var n: int = counts.get(def.id, 0)
		if n > 1:
			out.append("%s may be in one place only, found %d." % [def.display_name, n])
	if has_layout():
		var painted := _painted_rooms()
		for node in _loose_things():
			if not painted.has(Vector2i((_map_point(node) / MapRoom.TILE).floor())):
				out.append("%s stands outside every room: a corridor could be carved over it. Move it into a room." % node.name)
		if layout_rules == null:
			out.append("Map with rooms but no Layout Rules: set Layout Rules on this node.")
		elif layout_rules.tile_set == null:
			out.append("Layout Rules have no tile set for the corridors.")
		for seed_value in seeds:
			var plan := plan_layout(seed_value)
			if not plan.ok:
				out.append("Layout %d: %s." % [seed_value, "; ".join(plan.problems)])
	return out

# --- Editor checks ----------------------------------------------------------------

func _on_editor_tree_changed(node: Node) -> void:
	if is_ancestor_of(node):
		update_configuration_warnings.call_deferred()

func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if playerScene == null:
		warnings.append("Player Scene is empty: set it to res://src/entities/player/player.tscn.")
	var needed := _spawns_needed()
	var count := _spawn_count()
	if count < needed:
		warnings.append("Needs at least %d spawn points (SpawnPoint nodes) outside semi-permanent and optional rooms, has %d." % [needed, count])
	if not _has_walls():
		warnings.append("No walls: paint walls with a tile set whose physics layer is on layer 3 \"walls\" (like src/assets/maps/catacombs/tiles.tres), or shots and players pass through.")
	# Only two layouts: runs after every edit, must stay quick.
	warnings.append_array(layout_problems([1, 2]))
	return warnings

func _has_walls() -> bool:
	for layer: TileMapLayer in find_children("*", "TileMapLayer", true, false):
		var tiles := layer.tile_set
		if tiles == null:
			continue
		for i in range(tiles.get_physics_layers_count()):
			if not tiles.get_physics_layer_collision_layer(i) & CombatServer.WALL_LAYER:
				continue
			for cell in layer.get_used_cells():
				var data := layer.get_cell_tile_data(cell)
				if data and data.get_collision_polygons_count(i) > 0:
					return true
	return false

func _validate_property(property: Dictionary) -> void:
	InspectorTidy.hide_builtin(property)
