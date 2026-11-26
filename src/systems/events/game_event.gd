extends Node2D
class_name GameEvent
## Base class for in-match events. The director spawns the same event on every
## peer; the host runs it and calls finish() when it's done.
##
## Override:
##   begin()          host: set up (choose a place, roll cards) and sync it
##   status_text()    a few words for the strip under the clock ("2 cards left")
##   time_left()      seconds until it ends, or -1 when it has no set end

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

## Host: ends the event everywhere.
func finish() -> void:
	if multiplayer.is_server():
		var director := get_parent() as EventDirector
		if director:
			director.end_event(self)
