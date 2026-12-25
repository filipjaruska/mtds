extends Resource
class_name GameRules
## Tuning numbers. Edit src/game_rules.tres in the inspector and restart the game.
## Weapons and cards have their own files. Camera zoom is fixed in ViewRules
## because weapon ranges depend on it.

@export_group("Match")
## Length of a match.
@export_range(30.0, 3600.0, 10.0, "suffix:s") var match_seconds: float = 600.0
## Host included. Every map needs this many spawn points.
@export_range(2, 8) var max_players: int = 8
@export_range(0.0, 10.0, 0.1, "suffix:s") var respawn_seconds: float = 1.0

@export_group("Events")
## When big events start, as a share of the match (0.33 = a third in).
@export var big_event_marks: Array[float] = [0.33, 0.67]
## Random shift for big event start times.
@export_range(0.0, 120.0, 1.0, "suffix:s") var big_event_jitter_seconds: float = 10.0
## How early the next event shows under the clock.
@export_range(0.0, 120.0, 1.0, "suffix:s") var event_announce_seconds: float = 10.0

@export_group("Player")
## Walking speed...
@export_range(50.0, 500.0, 5.0, "suffix:px/s") var walk_speed: float = 200.0
## ...building up to this after Walk Ramp Seconds without stopping.
@export_range(50.0, 500.0, 5.0, "suffix:px/s") var walk_speed_max: float = 220.0
@export_range(0.0, 20.0, 0.1, "suffix:s") var walk_ramp_seconds: float = 3.0
@export_range(25.0, 250.0, 5.0, "suffix:px/s") var crouch_speed: float = 100.0
@export_range(200.0, 1500.0, 25.0, "suffix:px/s") var dash_speed: float = 800.0
@export_range(0.05, 1.0, 0.05, "suffix:s") var dash_seconds: float = 0.3
## Keep walking the dash's way and you keep some speed, easing down to walking.
@export_range(100.0, 800.0, 5.0, "suffix:px/s") var dash_carry_speed: float = 330.0
@export_range(0.0, 3.0, 0.05, "suffix:s") var dash_carry_seconds: float = 0.6
## Turning further than this loses the carried speed.
@export_range(0.0, 90.0, 1.0, "suffix:°") var dash_carry_degrees: float = 45.0
## Dash + Ctrl slides; this is how long the slide takes to stop.
@export_range(0.1, 3.0, 0.05, "suffix:s") var slide_seconds: float = 0.8
## Haze: bullets crossing a player's haze slow down. It grows when you slow
## down and breaks when you dash or shoot. This is how fast momentum fades.
@export_range(0.02, 1.0, 0.01, "suffix:s") var haze_ebb_seconds: float = 0.1
## Haze strength standing still (crouched is full)...
@export_range(0.0, 1.0, 0.05) var haze_standing: float = 0.5
## ...and walking.
@export_range(0.0, 1.0, 0.05) var haze_walking: float = 0.1
## No haze above this speed.
@export_range(200.0, 1000.0, 10.0, "suffix:px/s") var haze_fast_speed: float = 330.0
## How long a left-behind haze takes to fade.
@export_range(0.0, 2.0, 0.05, "suffix:s") var haze_fade_seconds: float = 0.2
@export_range(40.0, 600.0, 5.0, "suffix:px") var haze_radius: float = 220.0
## Slowest bullet speed in a full haze (0.05 = 5%).
@export_range(0.01, 1.0, 0.01) var haze_slowest: float = 0.05
@export_range(0.5, 10.0, 0.1, "suffix:s") var dash_cooldown_seconds: float = 3.5
## Most that cards can cut the dash cooldown (0.6 = down to 40%).
@export_range(0.0, 0.95, 0.05) var dash_cooldown_cut_max: float = 0.6
@export_range(10.0, 1000.0, 5.0, "suffix:HP") var max_health: float = 100.0
## Health regen starts this long after the last hit...
@export_range(0.0, 30.0, 0.5, "suffix:s") var regen_delay_seconds: float = 5.0
## ...healing this share of max health per tick (0 = off)...
@export_range(0.0, 1.0, 0.01) var regen_per_tick: float = 0.1
## ...one tick every this many seconds.
@export_range(0.1, 5.0, 0.1, "suffix:s") var regen_tick_seconds: float = 1.0

@export_group("Camera")
## Higher = snappier.
@export_range(1.0, 20.0, 0.5) var camera_follow_speed: float = 5.0
@export_range(0.5, 10.0, 0.1) var camera_zoom_speed: float = 2.0
## Camera zoom in no-fighting rooms. Higher = closer.
@export_range(1.0, 2.0, 0.05) var calm_zoom: float = 1.25
## Camera stays centered while the cursor is this close.
@export_range(0.0, 500.0, 10.0, "suffix:px") var camera_center_radius: float = 200.0

@export_group("Weapons")
## Between weapon switches, and before a weapon just taken in hand can shoot.
@export_range(0.0, 2.0, 0.05, "suffix:s") var switch_cooldown_seconds: float = 0.3
@export_range(0.0, 5.0, 0.1, "suffix:s") var drop_cooldown_seconds: float = 1.0
## An empty weapon in hand reloads itself this long after its last shot.
@export_range(0.0, 5.0, 0.1, "suffix:s") var auto_reload_seconds: float = 0.5
## A dropped weapon disappears after this long (weapons with Despawns on).
@export_range(1.0, 300.0, 1.0, "suffix:s") var dropped_weapon_seconds: float = 30.0

@export_group("Chat")
@export_range(10, 200) var chat_max_length: int = 80
## Spam limit: this many messages...
@export_range(1, 20) var chat_rate_count: int = 3
## ...per this many seconds, per player.
@export_range(1.0, 30.0, 0.5, "suffix:s") var chat_rate_window_seconds: float = 4.0
@export_range(5.0, 200.0, 1.0, "suffix:chars/s") var chat_chars_per_second: float = 32.0
## A message stays up this long...
@export_range(0.5, 20.0, 0.1, "suffix:s") var chat_hold_seconds: float = 3.0
## ...plus this per character.
@export_range(0.0, 0.5, 0.01, "suffix:s") var chat_hold_per_char: float = 0.04
@export_range(0.0, 3.0, 0.05, "suffix:s") var chat_fade_seconds: float = 0.4
## Messages that can queue up.
@export_range(0, 10) var chat_max_queued: int = 3

@export_group("Fog of war")
## You only see into or out of buildings through doorways.
@export var fog_of_war: bool = true

@export_group("Practice targets")
@export_range(1.0, 1000.0, 1.0) var target_hp: float = 100.0
@export_range(0.0, 10.0, 0.1, "suffix:s") var target_respawn_seconds: float = 1.5
