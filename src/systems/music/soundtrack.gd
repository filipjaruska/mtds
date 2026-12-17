extends Resource
class_name Soundtrack
## A map's music in layers: stems that all play together from the start, in a
## loop, and only change volume with what happens to you (MusicRules.mood_for).
## Set on a map's root (Soundtrack); AudioManager plays it.

@export_multiline var template_notes: String = ""

@export var bpm: float = 120.0
## Overall volume at 100% music volume.
@export_range(-40.0, 6.0, 0.5, "suffix:dB") var volume_db: float = -8.0
@export_range(1, 16) var beats_per_bar: int = 4
@export var stems: Dictionary[StringName, AudioStream] = {}

@export_group("Moods")
@export var spawn: MusicMood
@export var normal: MusicMood
@export var fight: MusicMood
@export var streak: MusicMood
@export var final_minute: MusicMood
@export var results: MusicMood

@export_group("When")
@export_range(0.0, 30.0, 0.1, "suffix:s") var spawn_seconds: float = 6.8
@export_range(0.0, 60.0, 0.5, "suffix:s") var fight_seconds: float = 12.0
@export_range(1, 20) var streak_kills: int = 3
@export_range(0.0, 600.0, 5.0, "suffix:s") var final_seconds: float = 60.0
@export_range(0, 64) var build_up_bars: int = 8


func _validate_property(property: Dictionary) -> void:
	if property.name == "template_notes" and template_notes.is_empty():
		property.usage = PROPERTY_USAGE_STORAGE


func beat_seconds() -> float:
	return 60.0 / maxf(bpm, 1.0)

func bar_seconds() -> float:
	return beat_seconds() * beats_per_bar

func mood(name: StringName) -> MusicMood:
	match name:
		MusicRules.SPAWN: return spawn
		MusicRules.NORMAL: return normal
		MusicRules.FIGHT: return fight
		MusicRules.STREAK: return streak
		MusicRules.FINAL_MINUTE: return final_minute
		MusicRules.RESULTS: return results
	return null
