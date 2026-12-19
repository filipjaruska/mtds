extends RefCounted
class_name ViewRules
## How much of the map a player sees, and the gun ranges that follow from it.
## Every screen shows the same 1536x864 view, so a bigger monitor doesn't see further.
##
## Range classes:
##   close     ends inside the normal view (shotgun)
##   standard  ends between the normal view and the Ctrl view
##   marksman  just past the Ctrl view, even sideways (M1903)
##   melee     arm's reach (katana)

const VIEW_SIZE := Vector2(1536, 864)
const CTRL_ZOOM := 0.7
## How far the camera leans toward the aim.
const LOOKAHEAD := 175.0
const MARKSMAN_MARGIN := 1.15

## How far you see from your player along `axis` (&"vertical" or &"sideways").
static func reach(zoom: float, axis: StringName) -> float:
	var half := VIEW_SIZE.y * 0.5 if axis == &"vertical" else VIEW_SIZE.x * 0.5
	return half / zoom + LOOKAHEAD

## [min, max] max_range allowed for a range class.
static func range_band(range_class: StringName) -> Array[float]:
	var default_edge := reach(1.0, &"vertical")
	var ctrl_edge := reach(CTRL_ZOOM, &"vertical")
	var ctrl_far := reach(CTRL_ZOOM, &"sideways")
	match range_class:
		&"close":
			return [0.0, default_edge]
		&"standard":
			return [default_edge, ctrl_edge]
		&"marksman":
			return [ctrl_far, ctrl_far * MARKSMAN_MARGIN]
		&"melee":
			return [60.0, 160.0]
	return [0.0, 0.0]
