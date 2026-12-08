extends Resource
class_name CardAbility
## What a card does besides stat bonuses. Each ability is its own small script
## in this folder (RiotShieldAbility, BurstAbility, ...) with its settings as
## inspector fields. On a card, pick one under Effect > Ability > New ....
##
## To add an ability: copy one of these scripts, give it a new class_name and
## kind, and add its behaviour where it acts (see CardEffects for examples).
## A lasting ability reads the active cards (PowerupManager.active_changed); an
## instant one acts when the card is played (PowerupManager.card_played) with
## the stacks played. Values that change per stack can be a PackedFloat32Array
## read with PowerupRules.per_stack (see SwitcherooAbility).

## How the code finds this ability on active cards.
func get_kind() -> StringName:
	return &""
