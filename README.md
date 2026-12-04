# Multiplayer Top-Down Shooter

A top-down multiplayer shooter built in Godot 4.7. Design ideas not built yet: [docs/ideas.md](docs/ideas.md).

## Development

Clone:

```sh
git clone https://github.com/filipjaruska/mtds.git
```

then, once per clone (needs Godot 4.7.2 .NET installed; on Windows run it in Git Bash):

```sh
sh tools/setup.sh                   # finds Godot by itself
sh tools/setup.sh /path/to/godot    # or point it at Godot
```

It turns on the git hooks, adds `git test`, remembers where Godot is and
imports the project.

To test:

```sh
git test quick   # import + unit + lobby navigation, ~5 s
git test full    # + smoke match, Esc menu, tutorial and network test, ~2 min
git test all     # + the dedicated server test (CI runs this)
```

To see how the code connects (reads the scripts and scenes; nothing runs):

```sh
git tool flow RoomGameEvent._lock          # what happens when it runs, across files,
                                           # through signals (⚡ → listeners) and RPCs (⇒)
git tool callers PowerupManager.grant_card # everything that leads to it, back to the engine
git tool signal health_changed             # who declares, emits and listens to it
git tool rpcs                              # every RPC: who may send it, who does
```

Add `--depth N` to go deeper (3 by default) and `--mermaid` to `flow` or
`callers` for a diagram in `tools/out/` (VS Code shows it with a Mermaid
preview extension; GitHub shows it as is). Only the game's own functions are
listed; a call through a variable several classes could answer lists them all.

Hooks:

- `pre-commit` runs `quick` when Godot files are staged.
- `pre-push` runs `full`, plus the dedicated server test when server or lobby
  code is in the push.
- `commit-msg` requires `type: subject` or `type(scope): subject`,
  e.g. `fix: ...` or `feat(weapons): ...`.

## Dedicated server

A server that hosts without playing, run from its terminal:

```sh
godot --headless --path . -- --server --port=8080 --map=catacombs --mode=teams
```

Options: `--port=N` (8080), `--map=NAME` (a map in `src/scenes/maps`),
`--mode=deathmatch|teams`, `--min-players=N` (2) and `--no-autostart`.
Players join it from the game browser like any host. A match starts on its own
once at least min-players are in the lobby and all of them are ready (the
lobby tells them so); after the match the results show and everyone goes back
to the lobby.

On start it prints the addresses players can join at. Over Tailscale, players
type the server machine's Tailscale address (100.x.y.z, marked in that list) in
Direct Connect; its machine name works too when MagicDNS is on. The server's
firewall must let in UDP on its port (on Windows, for example:
`New-NetFirewallRule -DisplayName "MTDS server" -Direction Inbound -Protocol UDP -LocalPort 8080 -Action Allow`).
An exported build runs as a server the same way:
`"Multiplayer Top-Down Shooter" --headless -- --server`.

Type commands into its terminal (`help` lists them): `status`, `players`,
`map NAME`, `mode deathmatch|teams`, `port N` (drops everyone), `start`, `end`,
`kick ID`, `autostart on|off`, `minplayers N`, `quit`.

## Editing the game in Godot

Most of the game can be changed without code:

| To change | Open |
| --- | --- |
| Match length, max players, respawn, speeds, dash, health, regeneration, camera feel and chat timings | `src/game_rules.tres` |
| A weapon (damage, fire rate, spread, range, ammo...) | `src/entities/weapons/defs/<weapon>.tres` |
| A card (timing, stacking, stat bonuses, ability) | `src/entities/powerups/defs/<card>.tres` |
| The look of the UI (colours, fonts, buttons, panels) | `src/ui/theme/main_theme.tres` (Theme editor) |
| A screen's layout | its scene in `src/ui/menus/` or `src/ui/library/` |

New weapon or card: duplicate an existing `.tres` in its `defs/` folder and
give it a new `id`; it shows up in the game by itself.

### Making a map

A map is one scene with its rooms painted in place (`src/scenes/maps/catacombs.tscn`
is the example indoors, tunnels between rooms; `tokyo_ruins.tscn` outdoors,
streets between buildings and rubble everywhere else). Each match the corridors between the rooms are carved anew,
and rooms in a swap group may trade places, so no two matches look the same.

1. Duplicate `src/scenes/map_template.tscn` into `src/scenes/maps/` (every
   scene there is listed in the lobby) and rename the root node.
2. **Rooms:** under `Rooms`, one `MapRoom` node per room (duplicate one), on
   the tile grid. Paint each room's `Floor` and `Walls` (TileMap panel), any
   size and shape. Walls must come from a tile set whose physics layer is on
   layer 3 "walls", like `src/assets/maps/catacombs/tiles.tres`.
3. **What the rooms hold**, next to `Rooms`: spawn points (`SpawnPoint` under
   `SpawnLocations`), weapon spots (`WeaponSpawner` under `WeaponDrops`) and
   card areas (`PowerupSpawner` under `CardDrops`). Each belongs to the room it
   stands in and moves with it; one outside every room gets a warning.
4. **Doorways:** a `RoomDoor` under the room's `Doors` at each gap in its
   border wall, arrow pointing out. The gap is 3 tiles wide (the map's corridor
   width): green while clear, red while a wall is in it. Doorways no corridor
   uses that match are walled up.
5. **Links:** a `RoomLink` under `Links` for each pair of rooms that should
   get a corridor (pick From and To; Chance below 1 for one that only
   sometimes appears). Rooms left unreachable get the closest corridor that
   fits anyway.
6. **Swap groups:** rooms with the same Swap Group trade places each match.
   `RoomSpot` nodes add more places for a group. Places where a room would
   overlap another are skipped.
7. **Semi-permanent rooms** (closed until an event opens them): tick Gated
   and give the gate a name. Their doorways get gates; nobody spawns inside.
8. Weapons marked One Location (the katana) may lie in one place per map at most.

**Corridors:** Layout Rules set their width (a link can set its own; a
doorway can be wider than its corridor, the rest is walled up), how much they
avoid turning, and Max Detour: a link whose corridor would be a long way round
is dropped for that match, and rooms get short corridors to their nearest
neighbours instead.

**Outdoors** (for future maps): tick Outdoors under Layout Rules, with a tile
set that has ground, road and wall tiles (set their ids there), and the
corridors become roads without walls, ground fills everything between the
rooms and a wall runs round the whole map: one rectangle (or a square, with
Square) with the rooms standing in it like buildings.

Press "Reroll layout preview" on the root node to see a layout drawn over the
map (the output panel prints its seed; set Preview Seed under Layout Rules to
keep one). Maps need 8 spawn points outside semi-permanent rooms.

A yellow warning on the root node, a room, a doorway or a link says what is
still missing. `git test` checks every map and tries 30 layouts of each.

### In-game events

Events happen during a match: the strip under the clock shows the next one
(in its last 10 seconds: "Shady Fella  in 0:08") and the ones running now. A map lists its events in
**Events** on its root node; each is an `EventSpec`: its scene, name and size.

- **Big** events (a boss, a room game) are the match's landmarks: one at about
  a third of the way through and one at about two thirds, in random order
  (`big_event_marks` in `src/game_rules.tres`), each once per match. A map
  with more big events than that gets a random two each match.
- **Small** events (a roaming NPC) keep their own timing (when the first one
  comes, how often after that, chance, how many at once and per match) and can
  come any time.

All events live in `src/entities/events/`. There are three kinds; a new event
of a kind is mostly a new theme: a scene with its own look, name, lines and
numbers (set on the scene's root node, in the inspector).

| Kind | Script | What it does | Themes |
|---|---|---|---|
| Roaming NPC | `roaming_npc/` | wanders with a few cards: walk up and pick one, or shoot him and one drops while he runs off | Shady Fella |
| Boss | `boss/` | wakes in his lair (a `BossLair` prop in a room), is held there for a while (or always: a guard), then hunts players; shoots or fights in melee; drops a weapon and cards | Tutankhamun, the Weeb |
| Room game | `room_game/` | a semi-permanent room opens, no fighting inside; whoever is in when the doors shut plays a quick game at the table (a `RoomGameTable`) and loses, keeps or wins cards; then everyone is sent out and the room stays open. Or, like pachinko, players come and go and play machines first come first served | Blackjack, Pachinko |

- **Shady Fella** (`shady_fella/`) wanders the map with 3 cards. Each player
  gets one; the next player picks from what is left.
- **Tutankhamun** (`tutankhamun/`): his tomb is a normal room with a
  sarcophagus in it until he wakes. He is held in it for a minute, shooting
  anyone he sees, then roams. His fireballs ignore armor and set players
  burning for 3 seconds, so their health does not come back. Killed, he drops
  the Pharaoh's Staff (fireballs that cost the shooter 4 health each instead
  of ammo; `src/entities/weapons/defs/pharaoh_staff.tres`) and a Swift Feet card.
- **The Weeb** (`weeb/`, Tokyo Ruins): guards the katana shrine once he
  wakes, and only goes for players inside it. He closes in, dashes the last
  stretch and swings his bokken. Killed, he drops Dual Wield. The katana can be
  taken any time: kill him with it (it breaks, you get the card) or without it.
- **Pachinko** (`pachinko/`, Tokyo Ruins): the parlor opens for a minute with
  four machines. Walk up to a free one and press interact, first come first
  served, one go each: three balls, and each one in the middle pocket wins a
  random card. Nobody loses cards. The maid café girl runs it.
- **Blackjack** (`blackjack/`): the room's doors open for 30 seconds. At the
  table anyone without cards is given two; players and the dealer draw to 17.
  Beat the dealer and win as many random cards as your hand holds; 21 wins
  four, whatever the dealer has. Lose (a tie loses) and you lose every card.
  A hand that is full stacks the new cards onto cards it holds. A card area (PowerupSpawner) in the room with Enabled off starts once
  the game is over: something to come back for. In the catacombs the room has
  a swap group of its own and three places down the middle of the map.

To put one on a map: its prop in a room (a `BossLair` for a boss, a
`RoomGameTable` in a semi-permanent room for a room game, nothing for a
roaming NPC) and its spec in the map's Events.

Debug builds: F9 on the host starts the next event right away.

A new kind of event is a scene whose root extends `GameEvent` (`src/systems/events/`):
the host sets it up in `begin()`, syncs it through its own RPCs and calls
`finish()` when it is over. Building blocks: `PeaceZone` (no fighting inside),
`PowerupManager.grant_card` / `take_all_cards`, `GameMap.spawn_card_pickup`,
`GameMap.find_path` / `random_walkable_point` (walking NPCs), the "shootable"
group, and `Interactables` (one interact prompt at a time).
