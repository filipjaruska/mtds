extends Control

const MAIN_MENU_SCENE := "res://src/ui/menus/main.tscn"
const DISPLAY_DURATION := 2.0
const FADE_DURATION := 0.5


func _ready() -> void:
	# Dedicated server: no menus.
	if DedicatedServer.requested():
		DedicatedServer.launch(get_tree())
		return
	# From the editor: straight into the debug map.
	if DevQuickStart.enabled():
		DevQuickStart.launch(get_tree())
		return
	if GameSettings.skip_splash:
		_leave.call_deferred()
		return

	await get_tree().create_timer(DISPLAY_DURATION).timeout

	var tween := create_tween()
	tween.tween_property(self, "modulate:a", 0.0, FADE_DURATION)
	await tween.finished

	_leave()

## The first launch plays the tutorial instead of the menu.
func _leave() -> void:
	if not TutorialLauncher.launch_if_first_time(get_tree()):
		get_tree().change_scene_to_file(MAIN_MENU_SCENE)
