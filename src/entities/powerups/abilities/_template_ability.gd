extends CardAbility
## TEMPLATE for a new card ability:
## 1. Duplicate this file as <name>_ability.gd.
## 2. Add `class_name <Name>Ability` and return a new kind from get_kind().
## 3. Add @export settings (they show on the card). Per-stack values: a
##    PackedFloat32Array read with PowerupRules.per_stack(values, stacks).
## 4. Make it do something in card_effects.gd: lasting effects in
##    _on_powerups_changed, one-off effects in _on_card_played.
## 5. On a card: Effect > Ability > New <Name>Ability.
## 6. Replace these notes with one line on what it does.

## An example setting.
@export var strength: float = 1.0

func get_kind() -> StringName:
	return &"template"
