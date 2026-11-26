extends Node
## EventManager (autoload): game-wide signals.
##   EventManager.player_died.connect(_on_player_died)
##   EventManager.player_died.emit(player)

# emitted from other scripts
@warning_ignore_start("unused_signal")

# --- Players ---------------------------------------------------------------------

signal player_damaged(player: Node, amount: float, health_left: float)
signal player_healed(player: Node, amount: float, health: float)
signal player_died(player: Node)
signal player_respawned(player: Node)
signal health_changed(player: Node, health: int, max_health: int)

# --- Weapons -----------------------------------------------------------------------

signal weapon_fired(player: Node, ammo: int, mag_size: int)
signal weapon_reloaded(player: Node, started: bool, reload_seconds: float)
signal weapon_switched(player: Node, slot: int, weapon: WeaponDef)
signal weapon_picked_up(player: Node, weapon: WeaponDef)
signal weapon_dropped(player: Node, weapon: WeaponDef)
## -1 for melee; offhand values are -1 unless dual wielding.
signal ammo_changed(player: Node, ammo: int, mag_size: int, offhand_ammo: int, offhand_mag_size: int)
signal weapon_slots_changed(player: Node, slot_names: Array, active_slot: int)

# --- Cards -------------------------------------------------------------------------

signal powerup_collected(player: Node, card: PowerupDef, slot: int)
signal powerup_used(player: Node, card: PowerupDef, slot: int)
signal powerup_expired(player: Node, card: PowerupDef)

# --- Events ------------------------------------------------------------------------

signal game_event_started(event: Node)
## The node is freed right after.
signal game_event_ended(event: Node)

# --- Session -----------------------------------------------------------------------

signal player_connected(peer_id: int)
signal player_disconnected(peer_id: int, player_data: Dictionary)
signal connected_to_host()
signal connection_failed()
signal game_state_changed(old_state: int, new_state: int)
