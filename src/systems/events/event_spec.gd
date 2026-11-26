@tool
extends Resource
class_name EventSpec
## One kind of in-game event on a map (set in the map root's Events list):
## what it is, when it may happen and how it shows in the strip under the
## clock. The event itself is a scene whose root extends GameEvent.

## The event's scene (root extends GameEvent).
@export var scene: PackedScene
## Name shown under the clock.
@export var display_name: String = ""
@export var icon: Texture2D
@export_group("When")
## First one starts somewhere between these two times.
@export_range(0.0, 1800.0, 5.0, "suffix:s") var first_after_min: float = 60.0
@export_range(0.0, 1800.0, 5.0, "suffix:s") var first_after_max: float = 120.0
## Then another one this often (the time counts from when the last one started).
@export_range(5.0, 1800.0, 5.0, "suffix:s") var every_min: float = 120.0
@export_range(5.0, 1800.0, 5.0, "suffix:s") var every_max: float = 180.0
## Chance it happens when its time comes.
@export_range(0.0, 1.0, 0.05) var chance: float = 1.0
## How many may run at once.
@export_range(1, 8) var max_active: int = 1
## Per match. 0 = no limit.
@export_range(0, 50) var max_runs: int = 0
@export_group("Strip")
## Length of the bar under the clock. 0 = show the event's status text instead.
@export_range(0.0, 600.0, 1.0, "suffix:s") var lasts_seconds: float = 0.0
