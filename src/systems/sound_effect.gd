extends AudioStreamRandomizer
class_name SoundEffect
## A sound for a slot: one or more takes (Streams below, picked at random) and
## how loud it plays. Tune Volume by ear: press play on the resource in the
## inspector, or in game. Random Pitch above 1 varies each play a little.

## Volume change in dB (0 = as recorded).
@export_range(-40.0, 12.0, 0.5, "suffix:dB") var volume_db: float = 0.0
