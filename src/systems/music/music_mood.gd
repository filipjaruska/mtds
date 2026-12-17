extends Resource
class_name MusicMood
## One mood of a soundtrack: which stems play and how they fade. MapMusic builds these.

## Stem name -> volume (1 = as recorded). Unlisted stems are silent.
@export var stems: Dictionary[StringName, float] = {}
## Stem name -> how many bars late it comes in.
@export var late_stems: Dictionary[StringName, int] = {}
## Beats a stem takes to come in. 0 = right on the bar.
@export_range(0.0, 16.0, 0.25, "suffix:beats") var fade_in_beats: float = 0.0
## Beats a stem takes to fade out.
@export_range(0.0, 16.0, 0.25, "suffix:beats") var fade_out_beats: float = 0.5
## Beats to wait after the bar before fading out.
@export_range(0.0, 16.0, 0.25, "suffix:beats") var fade_out_after_beats: float = 0.0
