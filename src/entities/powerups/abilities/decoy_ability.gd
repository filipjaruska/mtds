extends CardAbility
class_name DecoyAbility
## Fake copies of you run where you aim and pop at the first hit. One per card
## played. Code: CardEffects, Decoy.

## How long a decoy runs before it pops.
@export var lifetime: float = 5.0
## Its speed; 0 = the walk speed in game_rules.tres.
@export var speed: float = 0.0
## Degrees between neighbouring decoys.
@export var fan_degrees: float = 20.0
## From this many cards played at once the decoys copy your shots.
@export var mimic_from_stacks: int = 3

func get_kind() -> StringName:
	return &"decoy"
