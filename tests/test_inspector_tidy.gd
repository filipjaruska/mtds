extends "res://tests/test_case.gd"
## The game's editor nodes show only their own settings, Transform and Editor
## Description in the inspector; Godot's other sections are hidden, not lost.

func test_editor_nodes_hide_godots_sections() -> void:
	for node: Node in [MapRoom.new(), RoomDoor.new(), RoomLink.new(), SpawnPoint.new(), MapMusic.new(), MusicStem.new()]:
		var kind: String = node.get_script().get_global_name()
		check(not InspectorTidy.shown(node, "process_mode"), "%s: no Process section" % kind)
		check(InspectorTidy.shown(node, "editor_description"), "%s: Editor Description stays" % kind)
		if node is CanvasItem:
			check(not InspectorTidy.shown(node, "modulate"), "%s: no Visibility section" % kind)
			check(not InspectorTidy.shown(node, "z_index"), "%s: no Ordering section" % kind)
			check(not InspectorTidy.shown(node, "oversampling_with_scale"), "%s: nothing left under CanvasItem" % kind)
			check(InspectorTidy.shown(node, "position"), "%s: Transform stays" % kind)
		node.free()
	var room := MapRoom.new()
	check(InspectorTidy.shown(room, "swap_group") and InspectorTidy.shown(room, "chance"), "a room's own settings show")
	var sections := room.get_property_list().filter(func(p): return p.usage & PROPERTY_USAGE_GROUP).map(func(p): return p.name)
	check(not sections.has("Visibility") and sections.has("Optional"), "its sections: %s" % [sections])
	room.modulate = Color.RED
	var saved: Dictionary = room.get_property_list().filter(func(p): return p.name == "modulate")[0]
	check(saved.usage & PROPERTY_USAGE_STORAGE != 0, "a hidden value is still saved")
	room.free()
