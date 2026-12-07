extends Node2D
class_name GameEvent
## Base class for in-match events. The director spawns the same event on every
## peer; the host runs it and calls finish() when it's done.
##
## Override begin(), status_text(), time_left() and holds_small_events().

## Music that replaces the map's while the event runs. Empty = keep the map's.
@export var music: AudioStream

var spec: EventSpec
var map: GameMap
var rng := RandomNumberGenerator.new() # host only
var started_msec := 0

func _ready() -> void:
	started_msec = Time.get_ticks_msec()
	if multiplayer.is_server():
		rng.randomize()
		begin()

## Host: set the event up.
func begin() -> void:
	pass

func status_text() -> String:
	return ""

func time_left() -> float:
	return -1.0

## While true, small events wait.
func holds_small_events() -> bool:
	return false

## Host: ends the event everywhere.
func finish() -> void:
	if multiplayer.is_server():
		var director := get_parent() as EventDirector
		if director:
			director.end_event(self)
