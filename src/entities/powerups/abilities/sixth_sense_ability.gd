extends CardAbility
class_name SixthSenseAbility
## A ring that bulges toward nearby enemies, through walls. Only its owner sees it.
## Code: CardEffects, SenseRing, PowerupRules.sense_radii.

## The ring's radius with nobody near, in pixels.
@export var base_radius: float = 48.0
## How far a bump reaches out for an enemy standing right next to you.
@export var bulge: float = 70.0
## Enemies farther than this make no bump.
@export var sense_range: float = 1840.0
## How wide a bump is (degrees, the spread of its curve).
@export var bulge_width_degrees: float = 16.0
## Max bulge from enemies in the same direction, times bulge.
@export var max_bulge_factor: float = 1.6

func get_kind() -> StringName:
	return &"sixth_sense"
