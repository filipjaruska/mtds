extends RoomGameEvent
## TEMPLATE for a room game. A gated room opens, its doors shut on the players
## inside, the game plays, then everyone is let out.
## 1. Duplicate this script and room_game.tscn into a new folder under
##    src/entities/events/ and point the scene at the new script.
## 2. play_game() runs on the host. Return "results" (per player: LOSE_ALL,
##    KEEP or cards won), "seconds", and anything the table needs.
## 3. _game_started(game), _game_tick(), _game_over() run on every peer;
##    hud_line(seat) is the text on each player's screen.
## 4. On the map: a gated MapRoom with this Gate name and a room_game_table.tscn
##    in it. Make an EventSpec for it (Size: Big).
## 5. Replace these notes with one line on how the game goes.

func play_game(players: int) -> Dictionary:
	var outcome: Array[int] = []
	for i in range(players):
		outcome.append(KEEP)
	return {"results": outcome, "seconds": 2.0}

func hud_line(_seat: int) -> String:
	return ""
