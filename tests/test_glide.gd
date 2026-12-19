extends "res://tests/test_case.gd"
## Glide: how other players and NPCs show between the steps they arrive in.

const STEP := 1.0 / 60.0
const FRAME := 1.0 / 144.0
const SPEED := 200.0

## Runs a body walking right at SPEED, stepping every STEP, drawn every
## `frame`; returns what was shown each frame and where the body was.
func _walk(frame: float, seconds: float) -> Array:
	var glide := Glide.new(Vector2.ZERO)
	var out: Array = []
	var t := 0.0
	while t < seconds:
		t += frame
		var at := Vector2(floorf(t / STEP + 0.0001) * STEP * SPEED, 0.0)
		out.append({"shown": glide.step(at, frame).x, "at": at.x})
	return out

func test_steps_glide_on_a_fast_screen() -> void:
	var frames := _walk(FRAME, 1.0)
	var still := 0
	var worst_lag := 0.0
	for i in range(30, frames.size()): # once it has learned the pace
		var moved: float = frames[i].shown - frames[i - 1].shown
		check(moved >= 0.0, "never backwards (frame %d: %s)" % [i, moved])
		if moved < 0.01:
			still += 1
		worst_lag = maxf(worst_lag, frames[i].at - frames[i].shown)
	check(still < 8, "keeps moving between steps (stood %d of %d frames)" % [still, frames.size() - 30])
	check(worst_lag <= STEP * SPEED + 0.01, "at most one step behind (%.2f px)" % worst_lag)

func test_a_step_every_frame_shows_as_it_is() -> void:
	var frames := _walk(STEP, 1.0)
	for i in range(10, frames.size()):
		check(is_equal_approx(frames[i].shown, frames[i].at), "no lag at the step rate (frame %d)" % i)

func test_a_teleport_shows_at_once() -> void:
	var glide := Glide.new(Vector2.ZERO)
	glide.step(Vector2(3, 0), STEP)
	check_eq(glide.step(Vector2(900, 0), FRAME), Vector2(900, 0), "a respawn far away: no slide across the map")
	check_eq(glide.target(), Vector2(900, 0), "the last step")

func test_standing_still_stays_put() -> void:
	var glide := Glide.new(Vector2(5, 5))
	for i in 20:
		check_eq(glide.step(Vector2(5, 5), FRAME), Vector2(5, 5), "no drift")
