extends Node2D
class_name WeaponHolder
## Runs LoadoutRules / WeaponRules. The owner reads input and applies the
## results (views, shots, sync); other peers mirror the loadout.

const RULES: GameRules = preload("res://src/game_rules.tres")
var SWITCH_COOLDOWN_MSEC: int = int(RULES.switch_cooldown_seconds * 1000.0)
var DROP_COOLDOWN_MSEC: int = int(RULES.drop_cooldown_seconds * 1000.0)
var AUTO_RELOAD_MSEC: int = int(RULES.auto_reload_seconds * 1000.0)
const DUAL_WIELD_VERTICAL_SPACING := 18.0

@onready var player: Node2D = $"../.."
@onready var player_controller: Node2D = get_parent()
@onready var powerup_manager: PowerupManager = player.get_node_or_null("PowerupManager")
@onready var health: HealthComponent = player.get_node_or_null("HealthComponent")

## See LoadoutRules.
var loadout: Dictionary = LoadoutRules.empty()

var _views: Array[WeaponView] = []
var _view_defs: Array[StringName] = []
var _offhand_view: WeaponView = null
var _offhand_view_def: StringName = &""
var _rng := RandomNumberGenerator.new()
var _next_switch_at: int = 0
var _next_drop_at: int = 0
## The weapon just taken in hand can't shoot before this (msec).
var _drawn_at: int = 0
## When the empty weapon in hand reloads itself (msec, 0 = not waiting).
var _auto_reload_at: int = 0

func _ready() -> void:
	_rng.randomize()
	if powerup_manager:
		powerup_manager.active_changed.connect(_on_powerups_changed)
	# Wait a frame so every peer has spawned this player before syncing.
	call_deferred("_initialize")

func _initialize() -> void:
	if is_multiplayer_authority():
		_commit(LoadoutRules.with_weapon(WeaponDefs.default_def()), true)
	else:
		_request_sync.rpc_id(get_multiplayer_authority())

# --- Owner loop -------------------------------------------------------------

func _process(_delta: float) -> void:
	if not is_multiplayer_authority() or (health and not health.in_play()):
		return
	var now := Time.get_ticks_msec()
	_handle_inventory_input(now)
	_tick_hands(now)
	_handle_fire_input(now)
	_reload_when_empty(now)
	if LoadoutRules.dual_magazines_empty(loadout) and not LoadoutRules.any_bursting(loadout):
		_end_dual_wield()

func _handle_inventory_input(now: int) -> void:
	if LoadoutRules.is_dual(loadout):
		return
	if InputManager.is_weapon_switch_pressed():
		_switch_to(LoadoutRules.switch_next(loadout), now)
	if InputManager.is_drop_weapon_pressed() and now >= _next_drop_at:
		_next_drop_at = now + DROP_COOLDOWN_MSEC
		var result := LoadoutRules.drop(loadout, loadout.active)
		_drop_on_ground(result.dropped)
		_commit(result.loadout, true)
		_draw_weapon()

## One switch per cooldown, and the new weapon takes as long to draw.
func _switch_to(next: Dictionary, now: int) -> void:
	if next.active == loadout.active or now < _next_switch_at:
		return
	_next_switch_at = now + SWITCH_COOLDOWN_MSEC
	_commit(next, true)
	_draw_weapon()
	var def := WeaponDefs.get_def(LoadoutRules.active(loadout).def)
	if def:
		AudioManager.play_flat(def.equip_sound)
	EventManager.weapon_switched.emit(player, loadout.active, def)

func _draw_weapon() -> void:
	_drawn_at = Time.get_ticks_msec() + SWITCH_COOLDOWN_MSEC
	_auto_reload_at = 0

## An empty gun reloads itself a moment after its last shot.
func _reload_when_empty(now: int) -> void:
	var state := LoadoutRules.active(loadout)
	if state.is_empty() or LoadoutRules.is_dual(loadout) or not WeaponRules.needs_reload(state, _stats_for(state), now):
		_auto_reload_at = 0
	elif _auto_reload_at == 0:
		_auto_reload_at = now + AUTO_RELOAD_MSEC
	elif now >= _auto_reload_at:
		_start_reload(now)

func _start_reload(now: int) -> void:
	var state := LoadoutRules.active(loadout)
	var stats := _stats_for(state)
	var result := WeaponRules.start_reload(state, stats, now)
	if not result.events.is_empty():
		loadout = LoadoutRules.with_active_state(loadout, result.state)
		_apply_result(&"primary", result, stats)

func _tick_hands(now: int) -> void:
	for hand in _hands():
		var state := LoadoutRules.hand_state(loadout, hand)
		var stats := _stats_for(state)
		var result := WeaponRules.tick(state, stats, now, _rng)
		if result.events.is_empty():
			continue
		loadout = LoadoutRules.with_hand_state(loadout, hand, result.state)
		_apply_result(hand, result, stats)

func _handle_fire_input(now: int) -> void:
	var primary := LoadoutRules.active(loadout)
	if primary.is_empty() or LoadoutRules.any_bursting(loadout):
		return
	# Calm zone: reloading is fine, shooting isn't.
	if InputManager.is_shoot_pressed() and now >= _drawn_at and not PeaceZone.covers(player) and not player_controller.is_dazed():
		if not _can_pay(_stats_for(primary)):
			return
		if _try_fire_rail(now):
			return
		if not _stats_for(primary).melee and _try_start_burst(now):
			return
		if LoadoutRules.is_dual(loadout) and _stats_for(primary).melee:
			_swing_both_blades(now)
			return
		var hand: StringName = &"primary"
		if LoadoutRules.is_dual(loadout):
			hand = LoadoutRules.pick_dual_hand(loadout, now)
			if hand == &"":
				return
		var state := LoadoutRules.hand_state(loadout, hand)
		var stats := _stats_for(state)
		var result := WeaponRules.fire(state, stats, now, _rng)
		if result.shots.is_empty():
			return
		loadout = LoadoutRules.with_hand_state(loadout, hand, result.state)
		if LoadoutRules.is_dual(loadout):
			loadout = LoadoutRules.after_dual_shot(loadout, hand, WeaponRules.interval_msec(stats.fire_rate), now)
		_apply_result(hand, result, stats)
	elif InputManager.is_reload_pressed() and not LoadoutRules.is_dual(loadout):
		_start_reload(now)

## Health-cost weapons need more health than the price.
func _can_pay(stats: Dictionary) -> bool:
	var cost: float = stats.get("health_cost", 0.0)
	if cost <= 0.0:
		return true
	return health != null and health.current_health > cost

## Dual blades swing together, so a double kill is possible.
func _swing_both_blades(now: int) -> void:
	for hand in _hands():
		var state := LoadoutRules.hand_state(loadout, hand)
		var stats := _stats_for(state)
		var result := WeaponRules.fire(state, stats, now, _rng)
		if result.shots.is_empty():
			continue
		loadout = LoadoutRules.with_hand_state(loadout, hand, result.state)
		_apply_result(hand, result, stats)

## Railshot: blades and health-cost weapons keep the charge for later.
func _try_fire_rail(now: int) -> bool:
	if powerup_manager == null or PowerupRules.entry_with_ability(powerup_manager.active, &"railshot").is_empty():
		return false
	var hand: StringName = &"primary"
	if LoadoutRules.is_dual(loadout):
		hand = LoadoutRules.pick_dual_hand(loadout, now)
		if hand == &"":
			return false
	var state := LoadoutRules.hand_state(loadout, hand)
	var stats := _stats_for(state)
	if stats.melee or stats.health_cost > 0.0 or not WeaponRules.can_fire(state, now):
		return false
	if powerup_manager.try_consume_rail() <= 0:
		return false
	var rounds := int(state.ammo)
	var next := state.duplicate()
	next.ammo = 0
	next.next_shot_at = now + WeaponRules.interval_msec(stats.fire_rate)
	loadout = LoadoutRules.with_hand_state(loadout, hand, next)
	if LoadoutRules.is_dual(loadout):
		loadout = LoadoutRules.after_dual_shot(loadout, hand, WeaponRules.interval_msec(stats.fire_rate), now)
	var view := _view_for(hand)
	if view:
		view.play_fire()
	_play_fire_sound(hand)
	_play_fire_fx.rpc(hand)
	var combat: CombatServer = player.get_parent().get_node_or_null("Combat")
	if combat:
		combat.fire_rail(player, view.muzzle_position() if view else global_position, global_rotation, state.def, rounds)
	EventManager.weapon_fired.emit(player, 0, int(stats.mag_size))
	_emit_hud()
	return true

## Uses a Burst charge and starts bursts on every hand that can fire.
func _try_start_burst(now: int) -> bool:
	if powerup_manager == null:
		return false
	var ready_hands: Array[StringName] = []
	for hand in _hands():
		var state := LoadoutRules.hand_state(loadout, hand)
		if state.ammo > 0 and WeaponRules.is_idle(state, now) and _stats_for(state).health_cost <= 0.0:
			ready_hands.append(hand)
	if ready_hands.is_empty():
		return false
	var burst: Dictionary = powerup_manager.try_consume_burst()
	if burst.is_empty():
		return false
	for hand in ready_hands:
		var result := WeaponRules.start_burst(LoadoutRules.hand_state(loadout, hand), now, burst.spread_degrees, burst.shots_per_second)
		loadout = LoadoutRules.with_hand_state(loadout, hand, result.state)
	_tick_hands(now) # first burst shot this frame
	return true

func _apply_result(hand: StringName, result: Dictionary, stats: Dictionary) -> void:
	if not result.shots.is_empty():
		_fire_shots(hand, result.shots, stats)
	if result.events.has(&"reload_started"):
		var def := _def_in(hand)
		if def:
			AudioManager.play_flat(def.reload_sound)
		EventManager.weapon_reloaded.emit(player, true, float(stats.reload_time))
	if result.events.has(&"reloaded"):
		EventManager.weapon_reloaded.emit(player, false, 0.0)
	_emit_hud()

func _fire_shots(hand: StringName, offsets: Array[float], stats: Dictionary) -> void:
	var view := _view_for(hand)
	var origin := view.muzzle_position() if view else global_position
	if view:
		view.play_fire()
	_play_fire_sound(hand)
	_play_fire_fx.rpc(hand)
	var rotations := PackedFloat32Array()
	for offset in offsets:
		rotations.append(global_rotation + offset)
	var state := LoadoutRules.hand_state(loadout, hand)
	var combat: CombatServer = player.get_parent().get_node_or_null("Combat")
	if combat:
		combat.fire(player, origin, rotations, state.def, stats.max_range)
	player_controller.apply_fire_slow(stats.move_speed_mult, stats.slow_duration)
	EventManager.weapon_fired.emit(player, int(state.ammo), int(stats.mag_size))

func _end_dual_wield() -> void:
	_commit(LoadoutRules.disable_dual(loadout), true)
	if powerup_manager:
		powerup_manager.expire_ability(&"dual_wield")

## Derived from the active Dual Wield card.
func _on_powerups_changed(_active: Array) -> void:
	if not is_multiplayer_authority():
		return
	var spread := powerup_manager.get_dual_wield_spread()
	var is_dual := LoadoutRules.is_dual(loadout)
	if spread < 0.0:
		if is_dual:
			_commit(LoadoutRules.disable_dual(loadout), true)
		return
	if is_dual and is_equal_approx(spread, loadout.dual_spread):
		return
	var next := LoadoutRules.enable_dual(loadout, spread)
	if LoadoutRules.is_dual(next):
		_commit(next, true)
	else:
		# Nothing to mirror (empty magazine): the card ends right away.
		powerup_manager.expire_ability(&"dual_wield")

# --- Helpers ----------------------------------------------------------------

func _hands() -> Array[StringName]:
	if LoadoutRules.active(loadout).is_empty():
		return []
	if LoadoutRules.is_dual(loadout):
		return [&"primary", &"offhand"]
	return [&"primary"]

func _stats_for(state: Dictionary) -> Dictionary:
	return stats_for(state.def)

## Modifiers included. The host uses this on its copy of other players.
func stats_for(def_id: StringName) -> Dictionary:
	return WeaponRules.effective_stats(WeaponDefs.get_def(def_id), _modifiers())

func _modifiers() -> Dictionary:
	var mods: Dictionary = powerup_manager.get_modifiers() if powerup_manager else {}
	mods["spread_mult"] = loadout.dual_spread if LoadoutRules.is_dual(loadout) else 0.0
	return mods

func _commit(next: Dictionary, sync: bool) -> void:
	loadout = next
	_reconcile_views()
	_emit_hud()
	if sync and is_multiplayer_authority():
		_receive_loadout.rpc(loadout)

func _emit_hud() -> void:
	if not is_multiplayer_authority():
		return
	var primary := LoadoutRules.active(loadout)
	if primary.is_empty():
		EventManager.ammo_changed.emit(player, 0, 0, -1, -1)
	else:
		var primary_def := WeaponDefs.get_def(primary.def)
		if primary_def.melee or primary_def.health_cost > 0.0:
			var most: int = primary_def.durability if primary_def.durability > 0 else -1
			var left: int = int(primary.ammo) if most > 0 else -1
			var off_left: int = int(loadout.offhand.ammo) if most > 0 and LoadoutRules.is_dual(loadout) else -1
			EventManager.ammo_changed.emit(player, left, most, off_left, most if off_left >= 0 else -1)
			_emit_slots()
			return
		var mag: int = WeaponDefs.get_def(primary.def).mag_size
		var off_ammo: int = loadout.offhand.ammo if LoadoutRules.is_dual(loadout) else -1
		var off_mag: int = mag if LoadoutRules.is_dual(loadout) else -1
		EventManager.ammo_changed.emit(player, int(primary.ammo), mag, off_ammo, off_mag)
	_emit_slots()

func _emit_slots() -> void:
	var names: Array = []
	for i in range(LoadoutRules.MAX_SLOTS):
		var def := WeaponDefs.get_def(loadout.slots[i].def) if i < loadout.slots.size() else null
		names.append(def.get_display_name() if def else "")
	EventManager.weapon_slots_changed.emit(player, names, int(loadout.active))

# --- Views ------------------------------------------------------------------

func _view_for(hand: StringName) -> WeaponView:
	if hand == &"offhand":
		return _offhand_view
	if loadout.active < _views.size():
		return _views[loadout.active]
	return null

func _reconcile_views() -> void:
	while _views.size() > loadout.slots.size():
		var extra: WeaponView = _views.pop_back()
		_view_defs.pop_back()
		if extra:
			extra.queue_free()
	for i in range(loadout.slots.size()):
		var def_id: StringName = loadout.slots[i].def
		if i >= _views.size():
			_views.append(null)
			_view_defs.append(&"")
		if _view_defs[i] != def_id or not is_instance_valid(_views[i]):
			if is_instance_valid(_views[i]):
				_views[i].queue_free()
			_views[i] = _make_view(def_id)
			_view_defs[i] = def_id
	for i in range(_views.size()):
		if _views[i]:
			_reset_view_transform(_views[i])
			_views[i].visible = i == loadout.active

	var offhand_def: StringName = loadout.offhand.def if LoadoutRules.is_dual(loadout) else &""
	if offhand_def != _offhand_view_def or (offhand_def != &"" and not is_instance_valid(_offhand_view)):
		if is_instance_valid(_offhand_view):
			_offhand_view.queue_free()
		_offhand_view = _make_view(offhand_def) if offhand_def != &"" else null
		_offhand_view_def = offhand_def
	if LoadoutRules.is_dual(loadout):
		_apply_dual_offsets()

func _make_view(def_id: StringName) -> WeaponView:
	var def := WeaponDefs.get_def(def_id)
	if def == null or def.view_scene == null:
		return null
	var view := def.view_scene.instantiate() as WeaponView
	add_child(view)
	return view

func _reset_view_transform(view: WeaponView) -> void:
	view.position = Vector2.ZERO
	view.rotation = 0.0
	view.scale = Vector2.ONE
	view.z_index = 0

## Stacks both guns, compensating for art offset inside their scenes.
func _apply_dual_offsets() -> void:
	var half_spacing := DUAL_WIELD_VERTICAL_SPACING * 0.5
	var primary_view := _view_for(&"primary")
	if primary_view:
		primary_view.position = Vector2(0.0, half_spacing - primary_view.sprite_offset().y)
	if _offhand_view:
		_reset_view_transform(_offhand_view)
		_offhand_view.position = Vector2(0.0, -half_spacing - _offhand_view.sprite_offset().y)
		_offhand_view.z_index = 1
		_offhand_view.visible = true

# --- API for other systems --------------------------------------------------

func can_pick_up(def: WeaponDef = null) -> bool:
	return LoadoutRules.can_pick_up(loadout, def)

func has_weapon(def_id: StringName) -> bool:
	return LoadoutRules.has_weapon(loadout, def_id) or (LoadoutRules.is_dual(loadout) and loadout.offhand.def == def_id)

func is_dual_wield_active() -> bool:
	return LoadoutRules.is_dual(loadout)

func reset_on_death() -> void:
	if not is_multiplayer_authority():
		return
	var candidates: Array[Dictionary] = []
	for state in loadout.slots:
		if state.def != WeaponDefs.DEFAULT_ID:
			candidates.append(state)
	if not candidates.is_empty():
		var left_behind: Array[Dictionary] = [candidates.pick_random()]
		_drop_on_ground(left_behind)
	_commit(LoadoutRules.with_weapon(WeaponDefs.default_def()), true)

## Weapon states: they lie there with the ammo they had, and dropping one
## doesn't skip the wait for its next shot.
func _drop_on_ground(states: Array[Dictionary]) -> void:
	var map := player.get_parent()
	for state in states:
		if map and map.has_method("request_weapon_drop"):
			var wait := maxi(int(state.next_shot_at) - Time.get_ticks_msec(), 0)
			map.request_weapon_drop.rpc_id(1, state.def, player.global_position, int(state.ammo), wait)
		EventManager.weapon_dropped.emit(player, WeaponDefs.get_def(state.def))

# --- Network ----------------------------------------------------------------

## Host -> owner. `ammo` below zero = full; `wait`: msec until it can shoot.
@rpc("any_peer", "call_local", "reliable")
func grant_weapon(def_id: StringName, ammo: int = -1, wait: int = 0) -> void:
	if multiplayer.get_remote_sender_id() != 1 or not is_multiplayer_authority():
		return
	var def := WeaponDefs.get_def(def_id)
	if def == null or not can_pick_up(def):
		return
	var state := WeaponRules.new_state(def, ammo)
	state.next_shot_at = Time.get_ticks_msec() + wait
	var result := LoadoutRules.add(loadout, state)
	if not result.accepted:
		return
	_drop_on_ground(result.dropped)
	_commit(result.loadout, true)
	_draw_weapon()
	EventManager.weapon_picked_up.emit(player, def)

## Host -> owner: a swing landed. Breakable blades lose a use; with two blades
## the off-hand breaks first, which ends Dual Wield.
@rpc("any_peer", "call_local", "reliable")
func melee_hit_landed(def_id: StringName) -> void:
	if multiplayer.get_remote_sender_id() != 1 or not is_multiplayer_authority():
		return
	var def := WeaponDefs.get_def(def_id)
	var primary := LoadoutRules.active(loadout)
	if def == null or def.durability <= 0 or primary.is_empty() or primary.def != def_id:
		return
	var hand: StringName = &"offhand" if LoadoutRules.is_dual(loadout) else &"primary"
	var result := WeaponRules.use_durability(LoadoutRules.hand_state(loadout, hand))
	if not result.broken:
		_commit(LoadoutRules.with_hand_state(loadout, hand, result.state), true)
		return
	_play_break_fx.rpc(player.global_position + Vector2.RIGHT.rotated(global_rotation) * 40.0, global_rotation)
	if hand == &"offhand":
		_commit(LoadoutRules.disable_dual(loadout), true)
		if powerup_manager:
			powerup_manager.expire_ability(&"dual_wield")
		return
	var remaining: Dictionary = LoadoutRules.drop(loadout, loadout.active).loadout
	if LoadoutRules.active(remaining).is_empty():
		remaining = LoadoutRules.with_weapon(WeaponDefs.default_def())
	_commit(remaining, true)
	_draw_weapon()
	var now_held := LoadoutRules.active(loadout)
	EventManager.weapon_switched.emit(player, loadout.active, WeaponDefs.get_def(now_held.def) if not now_held.is_empty() else null)

@rpc("authority", "call_local", "reliable")
func _play_break_fx(at: Vector2, rotation_value: float) -> void:
	ImpactFx.shatter(player.get_parent(), at, Vector2.RIGHT.rotated(rotation_value))

@rpc("authority", "call_remote", "reliable")
func _receive_loadout(data: Dictionary) -> void:
	loadout = data
	_reconcile_views()

@rpc("any_peer", "call_remote", "reliable")
func _request_sync() -> void:
	if is_multiplayer_authority():
		_receive_loadout.rpc_id(multiplayer.get_remote_sender_id(), loadout)

@rpc("authority", "call_remote", "unreliable_ordered")
func _play_fire_fx(hand: StringName) -> void:
	var view := _view_for(hand)
	if view:
		view.play_fire()
	_play_fire_sound(hand)

func _play_fire_sound(hand: StringName) -> void:
	var def := _def_in(hand)
	if def == null:
		return
	var view := _view_for(hand)
	AudioManager.play_at(def.fire_sound, view.muzzle_position() if view else global_position, AudioManager.FAR)

func _def_in(hand: StringName) -> WeaponDef:
	var state := LoadoutRules.hand_state(loadout, hand)
	return WeaponDefs.get_def(state.def) if state.has("def") else null
