extends Node2D
class_name PlayerController

@onready var weapon_holder: WeaponHolder = $WeaponHolder
@onready var sprite = get_parent().get_node("PlayerSprite")
@onready var player_root: CharacterBody2D = get_parent()
@onready var camera_component: Node2D = get_parent().get_node("CameraComponent")
@onready var dash_cooldown_indicator = get_parent().get_node("%DashCooldownBar")
@onready var health: HealthComponent = get_parent().get_node("HealthComponent")
@onready var _cigarette: CanvasItem = $Cigarette

const RULES: GameRules = preload("res://src/game_rules.tres")
var normal_speed: float = RULES.walk_speed
var _walking_since := 0 # msec, 0 = not walking
var dash_speed: float = RULES.dash_speed
var crouch_speed: float = RULES.crouch_speed
var base_dash_cooldown: float = RULES.dash_cooldown_seconds * 1000.0 # msec
var dash_cooldown: float = base_dash_cooldown # msec, after card bonuses
var dash_duration: float = RULES.dash_seconds
var _dash_cooldown_reduction: float = 0.0
var _move_bonus: float = 0.0 # from cards, 0.15 = 15% faster

enum PlayerState {
	NORMAL,
	DASHING,
	CROUCHING,
	SLIDING, # dash + Ctrl
}

var current_state: PlayerState = PlayerState.NORMAL
var current_speed: float
var slowness_factor: float = 1.0
var _fire_slow_mult: float = 1.0
var _fire_slow_until: int = 0
var last_dash_time: float = 0
var dash_direction: Vector2 = Vector2.ZERO
## Counted in the movement loop so dash length doesn't depend on frame rate.
var _dash_elapsed := 0.0
var _slide_started := 0
var _slide_dir := Vector2.ZERO
## Post-dash carry direction and start time (msec). ZERO = no carry.
var _carry_dir := Vector2.ZERO
var _carry_started := 0
var _carry_top := 0.0
## In a calm zone, on every peer: weapon away, cigarette out, no Ctrl or dash.
var _calm := false
## Owner: dazed until this msec (slow, no dash, no firing).
var _daze_until := 0
var _daze_mult := 1.0

func _ready():
	last_dash_time = Time.get_ticks_msec() - dash_cooldown
	var powerup_manager: PowerupManager = get_parent().get_node_or_null("PowerupManager")
	if powerup_manager:
		powerup_manager.active_changed.connect(func(_active: Array) -> void:
			_dash_cooldown_reduction = minf(float(powerup_manager.get_modifiers().get("dash_cooldown_reduction", 0.0)), RULES.dash_cooldown_cut_max)
			_recompute_dash_cooldown()
			_move_bonus = minf(float(powerup_manager.get_modifiers().get("move_speed_mult", 0.0)), 1.0)
			_recompute_current_speed()
		)
	_recompute_current_speed()
	# Deferred: the sibling components must be ready first.
	call_deferred("_setup_multiplayer_authority")

func _recompute_current_speed():
	var base_speed: float
	match current_state:
		PlayerState.NORMAL:
			var walked := (Time.get_ticks_msec() - _walking_since) / 1000.0 if _walking_since > 0 else 0.0
			base_speed = MovementRules.walk_speed(normal_speed, RULES.walk_speed_max, walked, RULES.walk_ramp_seconds)
			if _carry_dir != Vector2.ZERO:
				var carried := (Time.get_ticks_msec() - _carry_started) / 1000.0
				base_speed = maxf(base_speed, MovementRules.carry_speed(base_speed, _carry_top,
					carried, RULES.dash_carry_seconds))
		PlayerState.DASHING:
			base_speed = dash_speed
		PlayerState.CROUCHING, PlayerState.SLIDING:
			base_speed = crouch_speed
	
	if current_state != PlayerState.DASHING:
		base_speed *= 1.0 + _move_bonus
	current_speed = base_speed * slowness_factor

func _setup_multiplayer_authority():
	var authority_id: int = str(player_root.name).to_int()
	player_root.get_node("MultiplayerSynchronizer").set_multiplayer_authority(authority_id)
	
	var is_authority = player_root.get_node("MultiplayerSynchronizer").get_multiplayer_authority() == multiplayer.get_unique_id()
	if camera_component:
		camera_component.set_camera_authority(is_authority)
	dash_cooldown_indicator.visible = is_authority
	if is_authority:
		FogOfWar.attach(player_root)
	else:
		# Smooth remote players.
		VisualSmoother.attach(player_root, [sprite, self, player_root.get_node("ChatBubble"),
			player_root.get_node("PlayerNameLabel"), player_root.get_node("PlayerHealthBar"),
			player_root.get_node("Flame")], self, player_root.motion)

## Movement runs every frame (not physics) so it's smooth on any refresh rate.
func _process(delta):
	_set_calm(PeaceZone.covers(player_root))
	if player_root.get_node("MultiplayerSynchronizer").get_multiplayer_authority() == multiplayer.get_unique_id():
		rotation = InputManager.get_aim_direction(player_root.global_position).angle()
	sprite.rotation = rotation
	if player_root.get_node("MultiplayerSynchronizer").get_multiplayer_authority() == multiplayer.get_unique_id() and health.in_play():
		_update_fire_slow()
		_update_walk_build_up()
		_check_state_transitions()
		_process_current_state(delta)
	if player_root.get_node("MultiplayerSynchronizer").get_multiplayer_authority() == multiplayer.get_unique_id():
		player_root.stamp_motion()

	_update_dash_cooldown_indicator()


func _check_state_transitions():
	if player_root.get_node("MultiplayerSynchronizer").get_multiplayer_authority() != multiplayer.get_unique_id():
		return
		
	match current_state:
		PlayerState.NORMAL:
			if _can_dash():
				_change_state(PlayerState.DASHING)
			elif InputManager.is_crouch_pressed() and not _calm:
				_change_state(PlayerState.CROUCHING)
		
		PlayerState.CROUCHING:
			if _can_dash():
				_change_state(PlayerState.DASHING)
			elif not InputManager.is_crouch_pressed() or _calm:
				_change_state(PlayerState.NORMAL)

		PlayerState.SLIDING:
			if _calm:
				_change_state(PlayerState.NORMAL)
			elif not InputManager.is_crouch_pressed():
				# Releasing Ctrl ends it, with a carry like after a dash.
				if MovementRules.keeps_carry(_slide_dir, InputManager.get_movement_vector(), RULES.dash_carry_degrees):
					_start_carry(_slide_dir, minf(_slide_speed(), RULES.dash_carry_speed))
				_change_state(PlayerState.NORMAL)
			elif _slide_speed() <= crouch_speed:
				_change_state(PlayerState.CROUCHING)

## Walk speed builds up; stopping, crouching, dashing or firing slowdown reset it.
func _update_walk_build_up() -> void:
	if _carry_dir != Vector2.ZERO and (current_state != PlayerState.NORMAL
			or (Time.get_ticks_msec() - _carry_started) / 1000.0 >= RULES.dash_carry_seconds
			or not MovementRules.keeps_carry(_carry_dir, InputManager.get_movement_vector(), RULES.dash_carry_degrees)):
		_carry_dir = Vector2.ZERO
	var walking := current_state == PlayerState.NORMAL and InputManager.get_movement_vector() != Vector2.ZERO \
		and slowness_factor >= 1.0
	if not walking:
		_walking_since = 0
	elif _walking_since == 0:
		_walking_since = Time.get_ticks_msec()
	if current_state == PlayerState.NORMAL:
		_recompute_current_speed()

func _can_dash() -> bool:
	return InputManager.is_dash_pressed() and (Time.get_ticks_msec() - last_dash_time) >= dash_cooldown and not is_dazed() \
		and not _calm

func _set_calm(calm: bool) -> void:
	if calm == _calm:
		return
	_calm = calm
	weapon_holder.visible = not calm
	_cigarette.visible = calm

func _process_current_state(delta):
	match current_state:
		PlayerState.NORMAL:
			_process_normal_state()
			
		PlayerState.DASHING:
			_process_dashing_state(delta)
			
		PlayerState.CROUCHING:
			_process_crouching_state()

		PlayerState.SLIDING:
			# Mid-frame speed keeps slide length frame-rate independent.
			player_root.velocity = _slide_dir * _slide_speed(delta * 0.5)

	player_root.move_and_slide()
	if current_state == PlayerState.DASHING and _dash_elapsed >= dash_duration:
		_end_dash()

	if camera_component:
		camera_component.update_zoom_for_state(current_state == PlayerState.CROUCHING or current_state == PlayerState.SLIDING, delta, _calm)

func _change_state(new_state: PlayerState):
	match current_state:
		PlayerState.DASHING:
			last_dash_time = Time.get_ticks_msec()
	
	current_state = new_state
	
	match new_state:
		PlayerState.DASHING:
			dash_direction = MovementRules.dash_direction(InputManager.get_movement_vector(),
				InputManager.get_aim_direction(player_root.global_position))
			_dash_elapsed = 0.0
			AudioManager.play_flat(AudioManager.BANK.dash)
		PlayerState.SLIDING:
			_slide_started = Time.get_ticks_msec()
			_slide_dir = dash_direction
	
	_recompute_current_speed()

func _process_normal_state():
	player_root.velocity = InputManager.get_movement_vector() * current_speed

func _process_dashing_state(delta: float):
	var left := clampf(dash_duration - _dash_elapsed, 0.0, delta)
	_dash_elapsed += delta
	player_root.velocity = dash_direction * dash_speed * (left / delta if delta > 0.0 else 1.0)

func _process_crouching_state():
	player_root.velocity = InputManager.get_movement_vector() * current_speed

## Host -> owner.
@rpc("any_peer", "call_local", "reliable")
func daze(seconds: float, speed_mult: float) -> void:
	if multiplayer.get_remote_sender_id() != 1:
		return
	_daze_until = Time.get_ticks_msec() + int(seconds * 1000.0)
	_daze_mult = speed_mult
	_update_fire_slow()

func is_dazed() -> bool:
	return Time.get_ticks_msec() < _daze_until

## Host -> owner: teleport (events). The owner's sync passes it on.
@rpc("any_peer", "call_local", "reliable")
func teleport(to: Vector2) -> void:
	if multiplayer.get_remote_sender_id() != 1 or not player_root.is_multiplayer_authority():
		return
	player_root.global_position = to
	player_root.velocity = Vector2.ZERO
	_carry_dir = Vector2.ZERO
	if current_state == PlayerState.DASHING or current_state == PlayerState.SLIDING:
		_change_state(PlayerState.NORMAL)

## Ctrl held turns it into a slide.
func _end_dash():
	if current_state != PlayerState.DASHING:
		return
	if InputManager.is_crouch_pressed() and player_root.velocity.length() > 0.0 and not _calm:
		_change_state(PlayerState.SLIDING)
		return
	if MovementRules.keeps_carry(dash_direction, InputManager.get_movement_vector(), RULES.dash_carry_degrees):
		_start_carry(dash_direction, RULES.dash_carry_speed)
	_change_state(PlayerState.NORMAL)

func _start_carry(dir: Vector2, top: float) -> void:
	var now := Time.get_ticks_msec()
	_carry_dir = dir
	_carry_top = top
	_carry_started = now
	_walking_since = maxi(now - int(RULES.walk_ramp_seconds * 1000.0), 1)

func _slide_speed(ago: float = 0.0) -> float:
	return MovementRules.slide_speed(dash_speed, (Time.get_ticks_msec() - _slide_started) / 1000.0 - ago, RULES.slide_seconds)

func _update_dash_cooldown_indicator():
	var cooldown_progress: float = clamp((Time.get_ticks_msec() - last_dash_time) / dash_cooldown, 0, 1)
	dash_cooldown_indicator.value = cooldown_progress

func get_current_state() -> PlayerState:
	return current_state

## A new shot refreshes the duration.
func apply_fire_slow(speed_mult: float, duration_seconds: float) -> void:
	if duration_seconds <= 0.0 or speed_mult >= 1.0:
		return
	_fire_slow_mult = speed_mult
	_fire_slow_until = Time.get_ticks_msec() + int(duration_seconds * 1000.0)
	_update_fire_slow()

func _update_fire_slow() -> void:
	var factor := _fire_slow_mult if Time.get_ticks_msec() < _fire_slow_until else 1.0
	if is_dazed():
		factor = minf(factor, _daze_mult)
	if not is_equal_approx(factor, slowness_factor):
		slowness_factor = factor
		_recompute_current_speed()

func _recompute_dash_cooldown() -> void:
	dash_cooldown = base_dash_cooldown * (1.0 - _dash_cooldown_reduction)
