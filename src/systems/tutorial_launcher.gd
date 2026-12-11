extends Node
class_name TutorialLauncher
## Starts the tutorial: an offline one-player session through the hidden lobby.
## Plays on the first launch, then from Options -> Game.

const TUTORIAL_MAP := "res://src/scenes/tutorial.tscn"
const LOBBY_SCENE := "res://src/ui/menus/lobby.tscn"

static func launch(tree: SceneTree) -> void:
	var launcher := TutorialLauncher.new()
	launcher.name = "TutorialLauncher"
	tree.root.add_child.call_deferred(launcher)

## Returns true if it started the tutorial.
static func launch_if_first_time(tree: SceneTree) -> bool:
	if GameSettings.tutorial_seen:
		return false
	launch(tree)
	return true

func _ready() -> void:
	GameSettings.mark_tutorial_seen() # counts even if skipped
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	GameManager.tutorial_mode = true
	GameManager.set_game_type(GameManager.GAME_TYPE_DEATHMATCH)
	GameManager.set_map(TUTORIAL_MAP)
	if GameManager.local_player_name.is_empty():
		GameManager.local_player_name = "Player"
	get_tree().change_scene_to_file(LOBBY_SCENE)
	# give the lobby a few frames to set up
	for i in range(3):
		await get_tree().process_frame
	var lobby := get_tree().get_first_node_in_group("Lobby")
	if lobby:
		lobby.start_game(TUTORIAL_MAP)
	queue_free()
