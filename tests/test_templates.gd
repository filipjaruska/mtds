extends "res://tests/test_case.gd"
## The duplicate-me templates: the game never picks them up as content, each
## keeps its notes, and real content has none left over.

const RESOURCE_TEMPLATES := [
	"res://src/entities/weapons/defs/_template.tres",
	"res://src/entities/powerups/defs/_template.tres",
	"res://src/assets/sounds/_template.tres",
	"res://src/entities/events/_templates/event_spec.tres",
]
const SCENE_TEMPLATES := [
	"res://src/scenes/map_template.tscn",
	"res://src/assets/music/_template.tscn",
	"res://src/entities/events/_templates/roaming_npc.tscn",
	"res://src/entities/events/_templates/boss.tscn",
	"res://src/entities/events/_templates/boss_lair.tscn",
	"res://src/entities/events/_templates/portal_npc.tscn",
	"res://src/entities/events/_templates/room_game.tscn",
	"res://src/entities/events/_templates/room_game_table.tscn",
]

func test_templates_are_not_content() -> void:
	check(not WeaponDefs.has(&"template"), "the weapon template is no weapon")
	check(not PowerupDefs.ids().has(&"template"), "the card template is no card")

func test_resource_templates_have_notes() -> void:
	for path in RESOURCE_TEMPLATES:
		var res: Resource = load(path)
		check(res != null and not String(res.get("template_notes")).is_empty(), path.get_file() + " has its notes")

func test_scene_templates_have_notes() -> void:
	for path in SCENE_TEMPLATES:
		var scene: PackedScene = load(path)
		check(scene != null and scene.can_instantiate(), path.get_file() + " loads")
		if scene == null:
			continue
		var state := scene.get_state()
		var notes := ""
		for i in range(state.get_node_property_count(0)):
			if state.get_node_property_name(0, i) == "editor_description":
				notes = state.get_node_property_value(0, i)
		check(not notes.is_empty(), path.get_file() + " has its notes on the root")

func test_real_content_has_no_leftover_notes() -> void:
	for def in WeaponDefs.all():
		check(def.template_notes.is_empty(), "%s: template notes cleared" % def.id)
	for id in PowerupDefs.ids():
		check(PowerupDefs.get_def(id).template_notes.is_empty(), "%s: template notes cleared" % id)
