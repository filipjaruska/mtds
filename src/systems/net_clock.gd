extends Node
## The match clock and how far in the past other players are drawn.
## The host's clock is the match clock; clients estimate it from pings.
## Players stamp their updates with now() (NetMotion); everyone else draws
## them at render_time(), far enough back that the next update has usually
## arrived. The delay follows the updates that actually arrive: small on a
## steady connection, bigger on a jittery one.

## Pings in the first seconds of a connection, then the slower pace (s).
const PING_FAST := 0.1
const PING_SLOW := 1.0
const FAST_PINGS := 10
## Pings remembered; the quickest one says the most about the clock.
const KEEP_PINGS := 16
## Seconds of updates the delay is chosen from, and how often it's chosen.
const WINDOW := 3.0
const CHOOSE_EVERY := 0.25
## The delay covers this share of updates; the rest is guessed (NetMotion.MAX_GUESS).
const COVER := 0.95
const MIN_DELAY := -0.05
const MAX_DELAY := 0.25
## How fast the drawn time may run fast or slow to reach a new delay (0.1 = 10%).
const RETIME := 0.1
## Before any updates arrived.
const START_DELAY := 0.03
## The host's own requests wait at most this long (s).
const MAX_HOST_LAG := 0.15

## Seconds other players are drawn in the past.
var delay := START_DELAY
var _target_delay := START_DELAY
var _settled := false
var _offset := 0.0 # match clock - local clock
var _pings: Array = [] # [round trip, offset]
var _pings_sent := 0
var _next_ping := 0.0
var _needs: Array = [] # [local time, delay that update needed]
var _next_choice := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.connected_to_server.connect(_restart)
	multiplayer.server_disconnected.connect(_restart)

## Match clock, seconds.
func now() -> float:
	return _local() + _offset

## When other players are drawn (and where the host rewinds them to for this peer's shots).
func render_time() -> float:
	return now() - delay

## Host: about how long the other players' requests take to reach it (half
## their average round trip). Its own shots and pickups wait this long, so
## hosting wins no races. Zero on a client, alone, or off ENet.
func host_lag() -> float:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer == null or not multiplayer.is_server():
		return 0.0
	var total := 0.0
	var count := 0
	for id in multiplayer.get_peers():
		var other := peer.get_peer(id)
		if other:
			total += other.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME) / 2000.0
			count += 1
	return minf(total / count, MAX_HOST_LAG) if count > 0 else 0.0

## Asks the host to run `method` on `node` (an "any_peer", "call_local" RPC).
## On the host it waits host_lag() first, like everyone else's request.
func ask_host(node: Node, method: StringName) -> void:
	if multiplayer.is_server():
		var wait := host_lag()
		if wait > 0.0:
			await get_tree().create_timer(wait, true, true).timeout
			if not is_instance_valid(node) or not node.is_inside_tree():
				return
	node.rpc_id(1, method)

## A player's update stamped `stamp` arrived; `step` is the time since its previous one.
func note_update(stamp: float, step: float) -> void:
	_needs.append([_local(), now() - stamp + minf(step, NetMotion.LONGEST_STEP)])

func _restart() -> void:
	_offset = 0.0
	_pings.clear()
	_pings_sent = 0
	_next_ping = 0.0
	_needs.clear()
	delay = START_DELAY
	_target_delay = START_DELAY
	_settled = false

func _process(delta: float) -> void:
	var local := _local()
	if _is_client() and local >= _next_ping:
		_next_ping = local + (PING_FAST if _pings_sent < FAST_PINGS else PING_SLOW)
		_pings_sent += 1
		_ping.rpc_id(1, local)
	if local >= _next_choice:
		_next_choice = local + CHOOSE_EVERY
		while not _needs.is_empty() and _needs[0][0] < local - WINDOW:
			_needs.pop_front()
		if _needs.size() >= 10:
			var needs: Array = _needs.map(func(n): return n[1])
			_target_delay = clampf(quantile(needs, COVER), MIN_DELAY, MAX_DELAY)
			if not _settled:
				delay = _target_delay
				_settled = true
	delay = move_toward(delay, _target_delay, RETIME * delta)

func _is_client() -> bool:
	var peer := multiplayer.multiplayer_peer
	return peer != null and not peer is OfflineMultiplayerPeer and not multiplayer.is_server() \
		and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED

@rpc("any_peer", "call_remote", "unreliable")
func _ping(sent: float) -> void:
	if multiplayer.is_server():
		_pong.rpc_id(multiplayer.get_remote_sender_id(), sent, now())

@rpc("authority", "call_remote", "unreliable")
func _pong(sent: float, host_time: float) -> void:
	var got := _local()
	_pings.append([got - sent, host_time - (sent + got) / 2.0])
	if _pings.size() > KEEP_PINGS:
		_pings.pop_front()
	var best := best_offset(_pings)
	# Small corrections ease in so drawn players don't twitch; a big one (first ping) is taken at once.
	_offset = best if absf(best - _offset) > 0.05 or _pings.size() == 1 else lerpf(_offset, best, 0.2)

static func _local() -> float:
	return Time.get_ticks_usec() / 1000000.0

## The offset from the quickest round trip ([round trip, offset] pairs).
static func best_offset(pings: Array) -> float:
	var best: Array = pings[0]
	for ping in pings:
		if ping[0] < best[0]:
			best = ping
	return best[1]

## The value that `share` of `values` are at or below.
static func quantile(values: Array, share: float) -> float:
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[clampi(ceili(share * sorted.size()) - 1, 0, sorted.size() - 1)]
