@tool
extends Resource
class_name WeaponDef
## Weapon stats. New weapon: duplicate defs/_template.tres.

## Only templates have these notes.
@export_multiline var template_notes: String = ""
@export var id: StringName
@export var display_name: String = ""

@export_group("Firing")
## Trigger pulls per second when holding fire.
@export_range(0.1, 30.0, 0.05, "suffix:shots/s") var fire_rate: float = 1.0
## Maximum deviation of a shot from the aim direction, to either side.
@export_range(0.0, 45.0, 0.1, "suffix:°") var spread_degrees: float = 0.0
## Bullets per trigger pull (a shotgun fires several).
@export_range(1, 20) var pellets: int = 1
## Random or evenly fanned. New patterns go in WeaponRules.shot_offsets.
@export_enum("random", "even") var fire_pattern: String = "random"

@export_group("Damage")
## Damage per bullet (per pellet for shotguns) before resistances.
@export var damage: float = 10.0
## Cuts through damage resistance: at 0.1 a target that resists 15% only resists 5%.
@export_range(0.0, 1.0, 0.05) var armor_penetration: float = 0.0
## For melee: swing reach.
@export_range(50.0, 2000.0, 10.0, "suffix:px") var max_range: float = 500.0
## Range must fit this band (normal view, crouched view, just past it, melee).
## Tests fail if it doesn't.
@export_enum("close", "standard", "marksman", "melee") var range_class: String = "standard"
## Damage lands when the visible bullet arrives.
@export_range(500.0, 10000.0, 100.0, "suffix:px/s") var bullet_speed: float = 2600.0

## Burn damage per second for burn_seconds. Ignores armor, stops regen.
@export_range(0.0, 100.0, 0.5, "suffix:HP/s") var burn_damage_per_second: float = 0.0
@export_range(0.0, 10.0, 0.5, "suffix:s") var burn_seconds: float = 0.0

@export_group("Ammo")
## Shots per magazine.
@export_range(1, 200) var mag_size: int = 10
## How long a reload takes.
@export_range(0.1, 10.0, 0.1, "suffix:s") var reload_time: float = 2.0
## Above 0: no ammo, each shot costs this much of your health instead.
@export_range(0.0, 50.0, 0.5, "suffix:HP") var health_cost: float = 0.0

@export_group("Carrying")
## A player may carry two of these. Off: the second one can't be picked up.
@export var allow_two: bool = true

@export_group("Movement")
## Movement speed multiplier applied briefly after each shot (1.0 = no slow).
@export_range(0.1, 1.0, 0.05) var move_speed_mult: float = 1.0
## How long that slow lasts after each shot.
@export_range(0.0, 2.0, 0.05, "suffix:s") var slow_duration: float = 0.0

@export_group("Melee")
## Swings instead of shooting: hits the closest enemy in the arc. No ammo.
@export var melee: bool = false
## Width of the swing in front of the player.
@export_range(10.0, 360.0, 5.0, "suffix:°") var arc_degrees: float = 100.0
## Hits before the blade breaks (0 = never). Misses don't count.
@export_range(0, 50) var durability: int = 0
## One hit kills anything, bosses included. Shields take normal damage.
@export var kills_in_one_hit: bool = false

@export_group("Sounds")
## Every shot or swing. Use an AudioStreamRandomizer for pitch variety.
@export var fire_sound: AudioStream
## Only you hear it.
@export var reload_sound: AudioStream
## Only you hear it.
@export var equip_sound: AudioStream

@export_group("Map")
## At most one spot per map may hold this weapon.
@export var one_location: bool = false
## Dropped on the ground, it disappears after a while (dropped_weapon_seconds
## in the game rules). Off for boss weapons: they stay until someone takes them.
@export var despawns: bool = true

@export_group("Visuals")
## Scene with a WeaponView root (sprite, animations, muzzle marker).
@export var view_scene: PackedScene
## A BulletFx scene. Empty = normal bullet.
@export var bullet_scene: PackedScene

func get_display_name() -> String:
	return display_name if not display_name.is_empty() else String(id).capitalize()

func _validate_property(property: Dictionary) -> void:
	if property.name == "template_notes" and template_notes.is_empty():
		property.usage = PROPERTY_USAGE_NO_EDITOR
