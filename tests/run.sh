#!/bin/sh
# Runs the headless test suites. Shared by the git hooks and CI.
#
#   sh tests/run.sh quick      import + compile + unit + lobby navigation   (~8 s)
#   sh tests/run.sh full       quick + smoke match + Esc menu + tutorial + network test (~2 min)
#   sh tests/run.sh all        full + the dedicated server test (CI)
#   sh tests/run.sh unit smoke ...   individual steps: import compile unit nav smoke pause tutorial net server
#
# Godot binary, first match wins:
#   $GODOT, `git config hooks.godot` (set by tools/setup.sh), then a search
#   of the usual install places (tools/find_godot.sh).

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
if [ -z "$GODOT_BIN" ] || { [ ! -f "$GODOT_BIN" ] && ! command -v "$GODOT_BIN" >/dev/null 2>&1; }; then
	echo "tests/run.sh: Godot not found ('$GODOT_BIN')." >&2
	echo "Run the one-time setup:  sh tools/setup.sh /path/to/godot" >&2
	exit 1
fi

LOG_DIR=$(mktemp -d)
trap 'rm -rf "$LOG_DIR"' EXIT

# GNU `timeout` is missing on stock macOS and in GitHub Desktop's bundled Git,
# where `timeout` may even resolve to the unrelated Windows timeout.exe.
# Only use it when it is the GNU tool; otherwise run without a limit.
if timeout --version >/dev/null 2>&1; then
	HAS_TIMEOUT=1
else
	HAS_TIMEOUT=0
fi

limit() {
	seconds=$1
	shift
	if [ "$HAS_TIMEOUT" -eq 1 ]; then
		timeout "$seconds" "$@"
	else
		"$@"
	fi
}

# Runs a test script headless with a time limit: script SECONDS RES_PATH [ARGS...]
script() {
	seconds=$1
	shift
	limit "$seconds" "$GODOT_BIN" --headless --path . -s "$@"
}

# Runs a step quietly; prints its log only when it fails.
step() {
	name=$1
	shift
	log="$LOG_DIR/$name.log"
	# A script error the test itself did not notice still fails the step.
	if "$@" >"$log" 2>&1 && ! grep -q "SCRIPT ERROR" "$log"; then
		echo "  ok    $name"
		return 0
	fi
	echo "  FAIL  $name" >&2
	cat "$log" >&2
	return 1
}

run_import() {
	# Registers class_name scripts, which the tests rely on. Its exit code is
	# unreliable (it reports unrelated editor warnings), so it never fails a run.
	limit 300 "$GODOT_BIN" --headless --path . --import >/dev/null 2>&1 || true
	echo "  ok    import"
}

# The network test in two parts that run side by side, each a host and a
# client: core (lobby, shooting, cards, chat, Shady Fella) and events (the
# blackjack room, Tutankhamun). See tests/net_match.gd.
run_net() {
	pids=""
	for part in core events; do
		script 90 res://tests/net_match.gd -- --role=host --part=$part >"$LOG_DIR/net-$part-host.log" 2>&1 &
		pids="$pids $!"
	done
	# Head start for the hosts; the clients also retry until their host is up.
	if command -v sleep >/dev/null 2>&1; then
		sleep 2
	fi
	for part in core events; do
		script 90 res://tests/net_match.gd -- --role=client --part=$part >"$LOG_DIR/net-$part-client.log" 2>&1 &
		pids="$pids $!"
	done
	failed=0
	for pid in $pids; do
		wait "$pid" || failed=1
	done
	if grep -q "SCRIPT ERROR" "$LOG_DIR"/net-*.log; then
		failed=1
	fi
	if [ "$failed" -eq 0 ]; then
		echo "  ok    net"
		return 0
	fi
	echo "  FAIL  net" >&2
	for log in "$LOG_DIR"/net-*.log; do
		echo "--- $(basename "$log" .log) ---" >&2
		cat "$log" >&2
	done
	return 1
}

# A dedicated server started as players would (--server), commands piped into
# its console, and a client that joins and follows the match (tests/dedicated_client.gd).
run_server() {
	port=18765
	# "event" fires while the late player waits in the lobby (they must not get its traffic).
	{ sleep 19; echo event; sleep 3; echo end; sleep 16; echo status; echo players; echo quit; } | \
		limit 75 "$GODOT_BIN" --headless --path . -- --server --port=$port \
		--map=res://tests/maps/test_arena.tscn --min-players=1 >"$LOG_DIR/server.log" 2>&1 &
	server_pid=$!
	# A second player joins once the match is running (it starts about 10 s in).
	( sleep 14; script 70 res://tests/dedicated_client.gd -- --port=$port --late >"$LOG_DIR/server-late.log" 2>&1 ) &
	late_pid=$!
	client_exit=0
	script 75 res://tests/dedicated_client.gd -- --port=$port >"$LOG_DIR/server-client.log" 2>&1 || client_exit=$?
	late_exit=0
	wait "$late_pid" || late_exit=$?
	server_exit=0
	wait "$server_pid" || server_exit=$?
	if [ "$client_exit" -eq 0 ] && [ "$server_exit" -eq 0 ] && [ "$late_exit" -eq 0 ] \
			&& grep -q "shutting down" "$LOG_DIR/server.log" \
			&& grep -q "\[server\] event: " "$LOG_DIR/server.log" \
			&& ! grep -q "SCRIPT ERROR" "$LOG_DIR/server.log" "$LOG_DIR/server-client.log" "$LOG_DIR/server-late.log"; then
		echo "  ok    server"
		return 0
	fi
	echo "  FAIL  server (server exit $server_exit, client exit $client_exit, late client exit $late_exit)" >&2
	echo "--- server ---" >&2
	cat "$LOG_DIR/server.log" >&2
	echo "--- client ---" >&2
	cat "$LOG_DIR/server-client.log" >&2
	echo "--- late client ---" >&2
	cat "$LOG_DIR/server-late.log" >&2
	return 1
}

run() {
	case "$1" in
		import) run_import ;;
		compile) step compile script 60 res://tests/compile_check.gd ;;
		unit) step unit script 60 res://tests/run_tests.gd ;;
		nav) step nav script 60 res://tests/lobby_nav.gd ;;
		smoke) step smoke script 120 res://tests/smoke_match.gd ;;
		pause) step pause script 60 res://tests/pause_menu.gd ;;
		tutorial) step tutorial script 60 res://tests/tutorial_launch.gd ;;
		net) run_net ;;
		server) run_server ;;
		quick) run import && run compile && run unit && run nav ;;
		full) run quick && run smoke && run pause && run tutorial && run net ;;
		all) run full && run server ;;
		*) echo "tests/run.sh: unknown step '$1'" >&2; return 2 ;;
	esac
}

[ $# -gt 0 ] || set -- quick
for target in "$@"; do
	run "$target" || exit 1
done
