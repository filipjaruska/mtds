extends Resource
class_name CardAbility
## What a card does besides stat bonuses. Pick one on a card under Effect > Ability.
## New ability: duplicate _template_ability.gd.

## How the code finds this ability on active cards.
func get_kind() -> StringName:
	return &""
