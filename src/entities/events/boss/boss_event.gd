extends GameEvent
class_name BossEvent
## A boss. Wakes in his lair, stays there for Held Seconds, then hunts the map
## (Held Seconds below 0 = never leaves). Drops a weapon and cards when killed.
## New boss: duplicate events/_templates/boss.tscn and boss_lair.tscn.

const State := BossRules.State
## Held area when his lair isn't in a room.
const FALLBACK_LAIR_SIZE := Vector2(640, 640)

@export var boss_name: String = "Tutankhamun"
## Must match BossLair.boss.
@export var lair: StringName = &"tutankhamun"
## Gate name opened when he wakes. Empty = none.
@export var opens_gate: StringName = &""
@export_group("Numbers")
@export_range(50.0, 5000.0, 10.0, "suffix:HP") var hp_max: float = 500.0
## Players walk at about 200.
@export_range(20.0, 400.0, 5.0, "suffix:px/s") var speed: float = 110.0
## Below 0 = always.
@export_range(-1.0, 600.0, 5.0, "suffix:s") var held_seconds: float = 60.0
@export_range(100.0, 1500.0, 10.0, "suffix:px") var sight: float = 650.0
## Time between his shots.
@export_range(0.2, 5.0, 0.05, "suffix:s") var fire_seconds: float = 1.2
## Walks up to this distance, then stands and shoots.
@export_range(50.0, 1000.0, 10.0, "suffix:px") var keep_distance: float = 320.0
## While held, only attack players inside the lair.
@export var only_intruders: bool = false
## Above 0: ignores players until one comes this close or hurts him. 0 = attacks on sight.
@export_range(0.0, 1000.0, 10.0, "suffix:px") var provoke_distance: float = 0.0
## Melee: dashes in from this far,
@export_range(0.0, 600.0, 10.0, "suffix:px") var dash_distance: float = 240.0
## at this many times his walk speed.
@export_range(1.0, 8.0, 0.1) var dash_speed_mult: float = 3.5
@export_group("Weapon and drops")
## WeaponDef id. Empty = his own blade (below).
@export var weapon: StringName = &"pharaoh_staff"
## If that weapon burns: how much his own shots burn (a player's burn as the weapon says),
@export_range(0.0, 100.0, 0.5, "suffix:HP/s") var burn_damage_per_second: float = 5.0
## for this long.
@export_range(0.0, 10.0, 0.5, "suffix:s") var burn_seconds: float = 3.0
## Blade damage,
@export_range(1.0, 500.0, 1.0) var blade_damage: float = 22.0
## reach,
@export_range(20.0, 300.0, 5.0, "suffix:px") var blade_reach: float = 90.0
## and sound. Swing interval = Fire Seconds.
@export var blade_sound: AudioStream
@export_group("Sounds")
@export var wake_sound: AudioStream
@export var death_sound: AudioStream
@export_group("")
## Empty = none.
@export var drop_weapon: StringName = &"pharaoh_staff"
@export var drop_cards: Array[StringName] = [&"sixth_sense"]
@export_group("Lines")
@export var lines_wake: Array[String] = ["Who disturbs my sleep?"]
@export var lines_free: Array[String] = ["No tomb can hold me!"]
@export var lines_die: Array[String] = ["My curse... lives on..."]

## Every peer.
var state: State = State.BOUND
var hp: float = 0.0
var free_at_msec := 0 # local clock, -1 = never

@onready var body: CharacterBody2D = $Body
@onready var _weapon: Node2D = $Body/Look/Weapon
@onready var _hp_fill: ColorRect = $Body/HealthBar/Fill
@onready var _name: Label = $Body/Name

var home: BossLair
var held_area: Rect2

# Host only.
var _walker: NpcWalker
var _next_shot := 0
var _next_look := 0
var _target := 0
var _dash_until := 0
var _dash_dir := Vector2.ZERO
var _bubble: ChatBubbleView
## peer id -> true.
var _provoked := {}

func _ready() -> void:
	hp = hp_max
	_walker = NpcWalker.new(body, map, rng)
	_name.text = boss_name
	home = _find_lair()
	if home:
		var room := map.room_of(home)
		if home.held_rect.has_area():
			held_area = Rect2(home.global_position + home.held_rect.position, home.held_rect.size)
		elif room:
			var used := room.used_rect()
			held_area = Rect2(room.global_position + Vector2(used.position) * MapRoom.TILE, Vector2(used.size) * MapRoom.TILE)
		else:
			held_area = Rect2(home.global_position - FALLBACK_LAIR_SIZE * 0.5, FALLBACK_LAIR_SIZE)
	_bubble = ChatBubbleView.create(14, 220.0, ChatBubbleView.Align.CENTER, true)
	var anchor := Node2D.new()
	anchor.position = Vector2(0, -42)
	body.add_child(anchor)
	anchor.add_child(_bubble)
	body.visible = false
	super._ready()

func _find_lair() -> BossLair:
	if map == null:
		return null
	for found in map.find_children("*", "BossLair", true, false):
		if found.boss == lair:
			return found
	return null

func _line(lines: Array[String]) -> String:
	return lines[rng.randi_range(0, lines.size() - 1)] if not lines.is_empty() else ""

# --- Host: running him -------------------------------------------------------------

func begin() -> void:
	if home == null:
		push_warning("%s: the map has no BossLair for \"%s\"." % [boss_name, lair])
		finish.call_deferred()
		return
	if opens_gate != &"":
		map.set_gate_open.rpc(opens_gate, true)
	_wake.rpc(home.wake_position(), held_seconds, _line(lines_wake))

func _physics_process(delta: float) -> void:
	if not multiplayer.is_server() or map == null or home == null or state == State.DEAD:
		return
	var now := Time.get_ticks_msec()
	_walker.area = held_area if state == State.BOUND else Rect2()
	if state == State.BOUND and BossRules.next_state(state, hp, now, free_at_msec) == State.ROAMING:
		_walker.stop()
		_set_state.rpc(State.ROAMING, _line(lines_free))
	if now >= _next_look:
		_next_look = now + 200
		_target = _find_target()
	var target := _player(_target)
	if _is_melee():
		_melee_tick(now, delta, target)
		return
	if target:
		_aim_at(target.global_position)
		if now >= _next_shot:
			_next_shot = now + int(fire_seconds * 1000.0)
			_fire(target.global_position)
	if state == State.ROAMING and target:
		_walker.approach(target.global_position, keep_distance, delta, speed)
	else:
		_walker.wander(delta, speed)

func _is_melee() -> bool:
	var def := WeaponDefs.get_def(weapon) if weapon != &"" else null
	return weapon == &"" or (def != null and def.melee)

func _reach() -> float:
	return blade_reach if weapon == &"" else WeaponDefs.get_def(weapon).max_range

## Walk up, dash the last stretch, swing.
func _melee_tick(now: int, delta: float, target: Node2D) -> void:
	if now < _dash_until:
		body.velocity = _dash_dir * speed * dash_speed_mult
		body.move_and_slide()
		_keep_held()
		if target and body.global_position.distance_to(target.global_position) <= _reach() * 0.8:
			_dash_until = 0
		return
	if target == null:
		_walker.wander(delta, speed)
		return
	_aim_at(target.global_position)
	var reach := _reach()
	var distance := body.global_position.distance_to(target.global_position)
	if distance <= reach and now >= _next_shot:
		_next_shot = now + int(fire_seconds * 1000.0)
		var combat: CombatServer = map.get_node_or_null("Combat")
		if combat:
			if weapon == &"":
				combat.npc_swing(body, target, blade_damage, reach)
			else:
				var def := WeaponDefs.get_def(weapon)
				combat.npc_swing(body, target, def.damage, reach, def.armor_penetration)
		_swing.rpc()
		return
	if distance <= dash_distance and distance > reach * 0.8 and now >= _next_shot:
		_dash_dir = (target.global_position - body.global_position).normalized()
		_dash_until = now + int(distance / (speed * dash_speed_mult) * 1000.0)
		return
	_walker.approach(target.global_position, reach * 0.7, delta, speed)

## Stops a dash that would leave the lair.
func _keep_held() -> void:
	var before := body.global_position
	_walker.keep_inside()
	if body.global_position != before:
		_dash_until = 0

## Not in a calm zone.
func _find_target() -> int:
	var space := body.get_world_2d().direct_space_state
	var candidates: Array = []
	for player in get_tree().get_nodes_in_group("Player"):
		var health = player.get_node_or_null("HealthComponent")
		if health == null or not health.in_play():
			_provoked.erase(player.get_multiplayer_authority()) # died
			continue
		if PeaceZone.covers(player):
			continue
		if only_intruders and state == State.BOUND and not held_area.has_point(player.global_position):
			continue
		var query := PhysicsRayQueryParameters2D.create(body.global_position, player.global_position, CombatServer.WALL_LAYER, [body.get_rid()])
		var seen := space.intersect_ray(query).is_empty()
		var id: int = player.get_multiplayer_authority()
		if provoke_distance > 0.0:
			# Chase provoked players even out of sight, so a doorway edge doesn't lose them.
			var distance := body.global_position.distance_to(player.global_position)
			if seen and distance <= provoke_distance:
				_provoked[id] = true
			if not _provoked.has(id):
				continue
			if distance > sight * 2.0:
				_provoked.erase(id) # got away
				continue
			seen = true
		candidates.append({"id": id, "position": player.global_position, "visible": seen})
	return BossRules.pick_target(body.global_position, candidates, sight * 2.0 if provoke_distance > 0.0 else sight)

func _aim_at(point: Vector2) -> void:
	_weapon.rotation = (point - body.global_position).angle()

func _fire(point: Vector2) -> void:
	var combat: CombatServer = map.get_node_or_null("Combat")
	if combat == null:
		return
	var aim := (point - body.global_position).angle() + deg_to_rad(rng.randf_range(-3.0, 3.0))
	var origin := body.global_position + Vector2.RIGHT.rotated(aim) * 44.0
	var def := WeaponDefs.get_def(weapon)
	var burn := {"burn_damage_per_second": burn_damage_per_second, "burn_seconds": burn_seconds} if def and def.burn_seconds > 0.0 else {}
	combat.npc_fire(origin, PackedFloat32Array([aim]), weapon, [body.get_rid()], body.global_position, burn)

func _player(peer: int) -> Node2D:
	return map.get_node_or_null(str(peer)) as Node2D if peer > 0 else null

## Host only.
func is_hittable() -> bool:
	return state != State.DEAD

## Host only.
func on_hit(amount: float, shooter_id: int) -> void:
	if not multiplayer.is_server() or state == State.DEAD:
		return
	if shooter_id > 0:
		_provoked[shooter_id] = true
	hp = maxf(hp - amount, 0.0)
	if hp > 0.0:
		_sync_hp.rpc(hp)
		return
	var at := body.position
	var drops: Array = ([drop_weapon] if drop_weapon != &"" else []) + Array(drop_cards)
	for i in range(drops.size()):
		var spot := at + Vector2((i - (drops.size() - 1) * 0.5) * 112.0, 0)
		if i == 0 and drop_weapon != &"":
			map.spawn_weapon_pickup(drop_weapon, spot)
		else:
			map.spawn_card_pickup(drops[i], spot)
	_set_state.rpc(State.DEAD, _line(lines_die))
	if shooter_id > 0:
		_slain.rpc_id(shooter_id)
	get_tree().create_timer(2.5).timeout.connect(finish)

# --- Host -> everyone ----------------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _wake(at: Vector2, held: float, line: String) -> void:
	free_at_msec = Time.get_ticks_msec() + int(held * 1000.0) if held >= 0.0 else -1
	state = State.BOUND
	body.global_position = at
	body.visible = true
	body.collision_layer = CombatServer.NPC_LAYER
	body.modulate.a = 0.0
	create_tween().tween_property(body, "modulate:a", 1.0, 0.8)
	if home:
		home.open()
	AudioManager.play_at(wake_sound, home.global_position if home else at, AudioManager.FAR)
	_say(line)
	_show_hp()

## Host -> the killer.
@rpc("authority", "call_local", "reliable")
func _slain() -> void:
	PlayerProgress.note_feat(ProgressRules.BOSS)

@rpc("authority", "call_local", "reliable")
func _set_state(new_state: State, line: String) -> void:
	state = new_state
	_say(line)
	if state == State.DEAD:
		hp = 0.0
		_show_hp()
		AudioManager.play_at(death_sound, body.global_position, AudioManager.FAR)
		body.collision_layer = 0
		create_tween().tween_property(body, "modulate:a", 0.0, 2.0).set_delay(0.4)

## Every peer.
@rpc("authority", "call_local", "unreliable")
func _swing() -> void:
	var def := WeaponDefs.get_def(weapon) if weapon != &"" else null
	var sound: AudioStream = def.fire_sound if def else blade_sound
	if sound:
		AudioManager.play_at(sound, body.global_position, AudioManager.FAR)
	var start := _weapon.rotation
	var tween := create_tween()
	tween.tween_property(_weapon, "rotation", start - 0.9, 0.06)
	tween.tween_property(_weapon, "rotation", start + 0.9, 0.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(_weapon, "rotation", start, 0.2)

@rpc("authority", "call_local", "unreliable_ordered")
func _sync_hp(value: float) -> void:
	hp = value
	_show_hp()
	body.self_modulate = Color(1.8, 1.2, 1.2)
	create_tween().tween_property(body, "self_modulate", Color.WHITE, 0.15)

func _show_hp() -> void:
	var back := _hp_fill.get_parent() as Control
	_hp_fill.size.x = back.size.x * clampf(hp / hp_max, 0.0, 1.0)

func _say(line: String) -> void:
	if line != "":
		_bubble.push(line)

## Small events wait while he's in his lair (not while roaming).
func holds_small_events() -> bool:
	return state == State.BOUND and free_at_msec >= 0 # guards don't block

# --- Strip under the clock -------------------------------------------------------------

func status_text() -> String:
	match state:
		State.BOUND:
			return "" if free_at_msec >= 0 else "%d HP" % ceili(hp)
		State.ROAMING:
			return "%d HP" % ceili(hp)
	return "defeated"

func time_left() -> float:
	if state != State.BOUND or free_at_msec < 0:
		return -1.0
	return maxf((free_at_msec - Time.get_ticks_msec()) / 1000.0, 0.0)
