extends Control
## Your recent matches (PlayerProgress keeps them, on this machine).

@onready var _match_list: ItemList = %MatchList


func _ready() -> void:
	_populate_match_history()


func _populate_match_history() -> void:
	_match_list.clear()
	PlayerProgress.load_progress()
	for match_data in PlayerProgress.history:
		if not match_data is Dictionary:
			continue
		_match_list.add_item("%s  |  %s  |  %d / %d  |  +%d XP  |  %s" % [
			match_data.get("result", "?"),
			match_data.get("mode", ""),
			int(match_data.get("kills", 0)),
			int(match_data.get("deaths", 0)),
			int(match_data.get("xp", 0)),
			match_data.get("date", ""),
		])
	if _match_list.item_count == 0:
		_match_list.add_item("No matches yet.", null, false)
