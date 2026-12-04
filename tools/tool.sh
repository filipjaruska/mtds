#!/bin/sh
# git tool: how the game's code connects (tools/arch/arch.gd). Examples:
#   git tool flow RoomGameEvent._lock
#   git tool callers PowerupManager.grant_card --mermaid
#   git tool signal health_changed
#   git tool rpcs
set -u
cd "$(dirname "$0")/.." || exit 1
GODOT_BIN="${GODOT:-}"
if [ -z "$GODOT_BIN" ]; then
	GODOT_BIN=$(git config --get hooks.godot 2>/dev/null || true)
fi
if [ -z "$GODOT_BIN" ]; then
	. tools/find_godot.sh
	find_godot
	GODOT_BIN=$GODOT_FOUND
fi
if [ -z "$GODOT_BIN" ]; then
	echo "git tool: Godot not found. Run the one-time setup: sh tools/setup.sh /path/to/godot" >&2
	exit 1
fi
exec "$GODOT_BIN" --headless --no-header --path . -s res://tools/arch/arch.gd -- "$@"
