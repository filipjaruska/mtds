@tool
extends Resource
class_name PowerupDef
## A card: stat bonuses (Modifiers) and/or an ability.
## New card: duplicate defs/_template.tres.

## Only templates have these notes.
@export_multiline var template_notes: String = ""
@export var id: StringName
@export var display_name: String = ""
@export_multiline var description: String = ""
## Placeholders are named "<id> (tmp).png".
@export var card_texture: Texture2D
@export var rarity_color: Color = Color.WHITE

@export_group("Timing")
## How long the card stays active once played.
@export_range(0.5, 120.0, 0.5, "suffix:s") var duration: float = 30.0
## Extra seconds for every stack after the first.
@export_range(0.0, 60.0, 0.5, "suffix:s") var duration_per_stack: float = 0.0
## 0 = unlimited uses while active.
@export var max_uses: int = 0
## Extra uses for every stack after the first.
@export var uses_per_stack: int = 0
## Spend a use every time the owner fires.
@export var consume_use_on_fire: bool = false

@export_group("Stacking")
## More copies than this do nothing.
@export var max_stack_count: int = 4
## Effect scale for 2 stacks; every further stack adds stack_bonus_per_card.
@export var stack_multiplier: float = 2.0
## Added to the effect scale for every stack after the second.
@export var stack_bonus_per_card: float = 0.1

@export_group("Effect")
## Stat bonuses while the card is active.
@export var modifiers: CardModifiers
## What the card does besides stats (optional).
@export var ability: CardAbility

func get_display_name() -> String:
	return display_name if not display_name.is_empty() else String(id).capitalize()

func get_type_description() -> String:
	return description

func modifier_values() -> Dictionary:
	return modifiers.to_dict() if modifiers else {}

## &"" when none.
func ability_kind() -> StringName:
	return ability.get_kind() if ability else &""

func _validate_property(property: Dictionary) -> void:
	if property.name == "template_notes" and template_notes.is_empty():
		property.usage = PROPERTY_USAGE_NO_EDITOR
