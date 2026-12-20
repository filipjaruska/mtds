extends Resource
class_name ProgressionSpec
## XP rules, level curve and color unlocks. The game uses progression.tres.

@export_group("XP for a match")
## For playing a match to the end, won or lost.
@export_range(0, 1000) var match_xp: int = 100
## For every minute of it.
@export_range(0, 200) var minute_xp: int = 20
## For every kill.
@export_range(0, 200) var kill_xp: int = 10
## For winning it (top of the board, or the winning team).
@export_range(0, 1000) var win_xp: int = 50

@export_group("XP for events")
## Last hit on a boss.
@export_range(0, 1000) var boss_xp: int = 75
## Winning at blackjack or pachinko.
@export_range(0, 1000) var table_xp: int = 40
## Beating the maid in her fight.
@export_range(0, 1000) var maid_xp: int = 40

@export_group("Levels")
## XP from level 1 to level 2.
@export_range(10, 5000) var first_level_xp: int = 150
## Each level after that takes this much more than the one before.
@export_range(0, 2000) var level_step_xp: int = 100

@export_group("Unlocks")
## Player colors in picker order. Level 1 colors are free.
@export var colors: Array[ColorUnlock] = []

@export_group("History")
## How many past matches the profile keeps.
@export_range(1, 200) var history_size: int = 20
