extends CardAbility
class_name RailshotAbility
## Your next shot fires the whole magazine as one beam through walls. Only a
## riot shield stops it. Damage: min(magazine damage, cap) x conversion.
## Code: WeaponHolder, CombatServer, PowerupRules.rail_damage.

## Magazine damage turned into beam damage, per stack (index 0 = one stack).
@export var conversion: PackedFloat32Array = PackedFloat32Array([0.25, 0.35, 0.45, 0.55])
## A magazine counts for at most this much damage before conversion.
@export var mag_damage_cap: float = 250.0
## From this many stacks the beam shatters riot shields and goes on.
@export var breaks_shields_from_stacks: int = 4
## How far the beam reaches, in pixels.
@export var beam_range: float = 1600.0
## Speed of the visible beam; damage lands when it arrives.
@export var beam_speed: float = 9000.0

func get_kind() -> StringName:
	return &"railshot"
