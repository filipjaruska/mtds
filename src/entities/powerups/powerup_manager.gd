extends Node
class_name PowerupManager
## A player's cards. The hand lives only on the owner; active cards are synced
## to every peer. Listen to active_changed and read get_modifiers() instead of
## undoing effects when cards end.

const MAX_INVENTORY_SLOTS = 4

## Owner only.
signal inventory_updated(inventory: Array)
## Every peer.
signal active_changed(active: Array)
## Every peer. `stacks` doesn't include stacks already active.
signal card_played(def_id: StringName, stacks: int)

## Owner only: Array of {def: StringName, count: int}.
var inventory: Array = PowerupRules.empty_inventory(MAX_INVENTORY_SLOTS)
## Every peer: Array of PowerupRules entries.
var active: Array = []
## Host: the hand as the owner last reported it.
var hand_ids: Array[StringName] = []
## Host: filled slots.
var hand_slots_used := 0

@onready var player_node: Node = get_parent()

var _shuffle_selected_slot: int = -1

func _ready() -> void:
	EventManager.weapon_fired.connect(_on_weapon_fired)
	inventory_updated.connect(func(_data): _report_hand())

func _exit_tree() -> void:
	if EventManager.weapon_fired.is_connected(_on_weapon_fired): EventManager.weapon_fired.disconnect(_on_weapon_fired)

func _process(_delta: float) -> void:
	if not is_multiplayer_authority():
		return
	_check_powerup_inputs()
	for def_id in PowerupRules.expired_ids(active, Time.get_ticks_msec()):
		_sync_expired.rpc(def_id)

# --- Queries -------------------------------------------------------------------

func get_modifiers() -> Dictionary:
	return PowerupRules.modifiers(active)

## -1.0 when Dual Wield isn't active.
func get_dual_wield_spread() -> float:
	var entry := PowerupRules.entry_with_ability(active, &"dual_wield")
	if entry.is_empty():
		return -1.0
	return PowerupRules.dual_spread(PowerupDefs.get_def(entry.def), entry.stacks)

func has_free_slot() -> bool:
	return PowerupRules.empty_slot(inventory) >= 0

func get_inventory_slot_count() -> int:
	return MAX_INVENTORY_SLOTS

func get_inventory_stack_count(slot_index: int) -> int:
	if slot_index < 0 or slot_index >= inventory.size():
		return 0
	return inventory[slot_index].count

func get_used_inventory_slots() -> int:
	return inventory.filter(func(slot): return slot.def != &"").size()

## For the hand UI: {card, count, selected} per slot.
func get_inventory_display_data() -> Array[Dictionary]:
	var display_data: Array[Dictionary] = []
	for i in range(inventory.size()):
		var slot: Dictionary = inventory[i]
		display_data.append({
			"card": PowerupDefs.get_def(slot.def) if slot.def != &"" else null,
			"count": slot.count,
			"selected": i == _shuffle_selected_slot,
		})
	return display_data

# --- Owner actions -------------------------------------------------------------

func add_to_inventory(def_id: StringName) -> bool:
	var slot := PowerupRules.empty_slot(inventory)
	var def := PowerupDefs.get_def(def_id)
	if slot < 0 or def == null:
		return false
	inventory = PowerupRules.with_slot(inventory, slot, def_id, 1)
	inventory_updated.emit(get_inventory_display_data())
	EventManager.powerup_collected.emit(player_node, def, slot)
	return true

func use_powerup_at_slot(slot_index: int) -> void:
	if slot_index < 0 or slot_index >= inventory.size():
		return
	var slot: Dictionary = inventory[slot_index]
	var def := PowerupDefs.get_def(slot.def)
	if def == null:
		return
	var health := player_node.get_node_or_null("HealthComponent") as HealthComponent
	if health and not health.in_play():
		return
	var stacks := PowerupRules.activation_stacks(def, slot.count)
	if not _has_target(def, stacks):
		FloatText.pop(player_node, "No target", player_node.global_position + Vector2(0, -60), UiPalette.WARN, 18)
		return
	inventory = PowerupRules.with_slot(inventory, slot_index, &"", 0)
	_shuffle_selected_slot = -1
	inventory_updated.emit(get_inventory_display_data())
	_sync_activate.rpc(def.id, stacks)
	EventManager.powerup_used.emit(player_node, def, slot_index)

## Switcheroo needs a target to be played.
func _has_target(def: PowerupDef, stacks: int) -> bool:
	if def.ability_kind() != &"switcheroo":
		return true
	var effects = player_node.get_node_or_null("CardEffects")
	return effects == null or effects.find_swap_target(def, stacks) != null

func expire(def_id: StringName) -> void:
	if is_multiplayer_authority() and not PowerupRules.find(active, def_id).is_empty():
		_sync_expired.rpc(def_id)

func expire_ability(ability: StringName) -> void:
	var entry := PowerupRules.entry_with_ability(active, ability)
	if not entry.is_empty():
		expire(entry.def)

## Returns {spread_degrees, shots_per_second} or {}.
func try_consume_burst() -> Dictionary:
	var entry := PowerupRules.entry_with_ability(active, &"burst")
	if entry.is_empty() or entry.uses_left == 0:
		return {}
	active = PowerupRules.consume_use(active, entry.def)
	active_changed.emit(active)
	return PowerupRules.burst_params(PowerupDefs.get_def(entry.def), entry.stacks)

# --- Cards given and taken by the host (events) -------------------------------------

## Returns its stacks, or 0.
func try_consume_rail() -> int:
	var entry := PowerupRules.entry_with_ability(active, &"railshot")
	if entry.is_empty() or entry.uses_left == 0:
		return 0
	active = PowerupRules.consume_use(active, entry.def)
	active_changed.emit(active)
	return entry.stacks

## Host only.
func host_has_free_slot() -> bool:
	return hand_slots_used < MAX_INVENTORY_SLOTS

## Host -> owner. Full hand: see PowerupRules.slot_for_given_card.
@rpc("any_peer", "call_local", "reliable")
func grant_card(def_id: StringName) -> void:
	if multiplayer.get_remote_sender_id() != 1 or not is_multiplayer_authority():
		return
	if add_to_inventory(def_id):
		return
	var max_stacks := {}
	for slot in inventory:
		var held := PowerupDefs.get_def(slot.def)
		if held:
			max_stacks[slot.def] = held.max_stack_count
	var index := PowerupRules.slot_for_given_card(inventory, def_id, max_stacks)
	if index < 0:
		return
	var target: Dictionary = inventory[index]
	inventory = PowerupRules.with_slot(inventory, index, target.def, target.count + 1)
	inventory_updated.emit(get_inventory_display_data())
	EventManager.powerup_collected.emit(player_node, PowerupDefs.get_def(target.def), index)

## Host -> owner.
@rpc("any_peer", "call_local", "reliable")
func take_all_cards() -> void:
	if multiplayer.get_remote_sender_id() != 1 or not is_multiplayer_authority():
		return
	inventory = PowerupRules.empty_inventory(MAX_INVENTORY_SLOTS)
	_shuffle_selected_slot = -1
	inventory_updated.emit(get_inventory_display_data())

## Owner -> host.
func _report_hand() -> void:
	if not is_multiplayer_authority():
		return
	var ids: Array[StringName] = []
	for slot in inventory:
		for i in range(slot.count):
			ids.append(slot.def)
	var used := get_used_inventory_slots()
	if multiplayer.is_server():
		hand_ids = ids
		hand_slots_used = used
	else:
		_receive_hand.rpc_id(1, ids, used)

@rpc("any_peer", "reliable")
func _receive_hand(ids: Array[StringName], slots_used: int) -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() == get_multiplayer_authority():
		hand_ids = ids
		hand_slots_used = slots_used

func clear_on_death() -> void:
	if not is_multiplayer_authority():
		return
	inventory = PowerupRules.empty_inventory(MAX_INVENTORY_SLOTS)
	_shuffle_selected_slot = -1
	inventory_updated.emit(get_inventory_display_data())
	_sync_clear_active.rpc()

func _on_weapon_fired(shooter: Node, _current_ammo: int, _max_ammo: int) -> void:
	if shooter != player_node or not is_multiplayer_authority():
		return
	var changed := false
	for entry in active:
		var def := PowerupDefs.get_def(entry.def)
		if def and def.consume_use_on_fire and entry.uses_left > 0:
			active = PowerupRules.consume_use(active, entry.def)
			changed = true
	if changed:
		active_changed.emit(active)

# --- Input ---------------------------------------------------------------------

func _check_powerup_inputs() -> void:
	var slot_index: int = InputManager.get_powerup_slot_use_index()
	if slot_index < 0:
		if not InputManager.is_powerup_shuffle_held():
			_shuffle_selected_slot = -1
		return
	if InputManager.is_powerup_shuffle_held():
		_handle_shuffle_slot_pressed(slot_index)
	elif not PeaceZone.covers(player_node): # merging is allowed in calm zones
		_shuffle_selected_slot = -1
		use_powerup_at_slot(slot_index)

## Shift + slot, then a matching slot, merges them.
func _handle_shuffle_slot_pressed(slot_index: int) -> void:
	if inventory[slot_index].def == &"":
		return
	if _shuffle_selected_slot == -1 or _shuffle_selected_slot == slot_index:
		_shuffle_selected_slot = slot_index if _shuffle_selected_slot == -1 else -1
		inventory_updated.emit(get_inventory_display_data())
		return
	var def := PowerupDefs.get_def(inventory[slot_index].def)
	var merged := PowerupRules.merge(inventory, _shuffle_selected_slot, slot_index, def.max_stack_count)
	_shuffle_selected_slot = -1
	if merged != inventory:
		inventory = merged
		EventManager.powerup_collected.emit(player_node, def, slot_index)
	inventory_updated.emit(get_inventory_display_data())

# --- Owner -> everyone ---------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _sync_activate(def_id: StringName, stacks: int) -> void:
	var def := PowerupDefs.get_def(def_id)
	if def == null:
		return
	active = PowerupRules.activate(active, def, stacks, Time.get_ticks_msec())
	active_changed.emit(active)
	card_played.emit(def_id, stacks)

@rpc("authority", "call_local", "reliable")
func _sync_expired(def_id: StringName) -> void:
	if PowerupRules.find(active, def_id).is_empty():
		return
	active = PowerupRules.without(active, def_id)
	active_changed.emit(active)
	EventManager.powerup_expired.emit(player_node, PowerupDefs.get_def(def_id))

@rpc("authority", "call_local", "reliable")
func _sync_clear_active() -> void:
	active = []
	active_changed.emit(active)
