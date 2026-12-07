extends Resource
class_name SoundBank
## The game's sounds that belong to no weapon, map or event: edit
## res://src/sounds.tres in the inspector. An empty slot plays nothing.
##
## Weapons have their own (Sounds in each WeaponDef), maps their music and
## ambience (on the map's root), events theirs (on the event's root: music,
## a boss waking, cards dealt...), the fishing spot and leaky roof on their scenes.
##
## For variety, make a slot an AudioStreamRandomizer: several takes, picked at
## random, with random pitch and volume, so the hundredth shot doesn't sound
## like the first. Short effects as .wav, music as .ogg (tick Loop in the Import
## dock; music that doesn't loop is restarted when it ends).

@export_group("Music")
## Main menu and lobby.
@export var menu_music: AudioStream
## Matches on maps without their own music.
@export var match_music: AudioStream

@export_group("Combat")
## A bullet or blade hitting a player.
@export var hit_player: AudioStream
## A bullet hitting a wall or a practice target.
@export var hit_wall: AudioStream
## A bullet hitting a riot shield.
@export var hit_shield: AudioStream
## A blade breaking.
@export var weapon_shatter: AudioStream
## You took damage (only you hear it).
@export var player_hurt: AudioStream
## A player dying.
@export var player_death: AudioStream
## You respawned.
@export var player_respawn: AudioStream
## You dashed.
@export var dash: AudioStream
## A player catching fire.
@export var burning: AudioStream
## A player surviving a lethal hit (Last Stand).
@export var last_stand: AudioStream
## A riot shield breaking.
@export var shield_break: AudioStream

@export_group("Pickups and cards")
## You picked up a weapon.
@export var weapon_pickup: AudioStream
## You got a card.
@export var card_pickup: AudioStream
## You used a card.
@export var card_use: AudioStream

@export_group("Match")
## An event starting.
@export var event_started: AudioStream
## The match is over.
@export var match_over: AudioStream
## Each of the match's last seconds.
@export var countdown_tick: AudioStream

@export_group("World")
## A gate opening.
@export var gate_open: AudioStream
## A gate closing.
@export var gate_close: AudioStream

@export_group("Menus")
## Any button pressed.
@export var ui_click: AudioStream
## The mouse moving onto a button.
@export var ui_hover: AudioStream
## Someone else's chat message.
@export var chat_message: AudioStream
