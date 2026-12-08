extends CardAbility
class_name SwitcherooAbility
## Swap places with the enemy closest to your aim, through walls. Your own decoy
## works as a teleport. Code: CardEffects, PowerupRules.swap_target.

## Reach in pixels, per stack (index 0 = one card).
@export var reach: PackedFloat32Array = PackedFloat32Array([700.0, 1000.0, 1300.0, 1600.0])
## Aim tolerance in degrees, per stack.
@export var cone_degrees: PackedFloat32Array = PackedFloat32Array([15.0, 20.0, 25.0, 30.0])
## From this many cards played at once the swapped enemy is dazed.
@export var daze_from_stacks: int = 3
## How long the daze lasts.
@export var daze_seconds: float = 1.0
## Walk speed while dazed (0.3 = 30%). Dazed players can't shoot.
@export_range(0.0, 1.0, 0.05) var daze_speed: float = 0.3

func get_kind() -> StringName:
	return &"switcheroo"
