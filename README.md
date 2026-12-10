# Multiplayer Top-Down Shooter

A top-down multiplayer shooter in Godot 4.7.

## Setup

Once per clone (needs Godot 4.7.2 .NET; on Windows use Git Bash):

```sh
git clone https://github.com/filipjaruska/mtds.git
sh tools/setup.sh                   # finds Godot itself, or: sh tools/setup.sh /path/to/godot
```

It turns on the git hooks, adds `git test` and `git tool`, and imports the project.

## Tests

```sh
git test quick   # import, unit, lobby navigation (~5 s)
git test full    # + smoke match, Esc menu, tutorial, network test (~2 min)
git test all     # + dedicated server test (CI)
```

Hooks: `pre-commit` runs `quick`; `pre-push` runs `full` (and the server test
when server or lobby code changed); `commit-msg` wants `type: subject` or
`type(scope): subject`.

## git tool

How the code connects, read from the scripts and scenes (nothing runs):

```sh
git tool flow RoomGameEvent._lock          # what happens when it runs (⚡ signals, ⇒ RPCs)
git tool callers PowerupManager.grant_card # what leads to it
git tool signal health_changed             # who emits and who listens
git tool rpcs                              # every RPC, who may send it, who does
```

`--depth N` goes deeper (3 by default); `--mermaid` writes a diagram to `tools/out/`.

## Dedicated server

```sh
godot --headless --path . -- --server --port=8080 --map=catacombs --mode=teams
```

Options: `--port`, `--map`, `--mode=deathmatch|teams`, `--min-players` (2),
`--no-autostart`. A match starts once everyone in the lobby is ready; console
commands (`help` lists them): `status`, `players`, `map`, `mode`, `port`,
`start`, `end`, `kick`, `autostart`, `minplayers`, `quit`. An exported build
works the same: `"Multiplayer Top-Down Shooter" --headless -- --server`.

It prints the addresses to join at; over Tailscale use the one marked
Tailscale. Let UDP in on the port, e.g. on Windows:
`New-NetFirewallRule -DisplayName "MTDS server" -Direction Inbound -Protocol UDP -LocalPort 8080 -Action Allow`.

## Editing the game

| To change                                                       | Open                                                |
| --------------------------------------------------------------- | --------------------------------------------------- |
| Match length, speeds, health, camera, events timing, fog of war | `src/game_rules.tres`                               |
| A weapon                                                        | `src/entities/weapons/defs/<weapon>.tres`           |
| A card                                                          | `src/entities/powerups/defs/<card>.tres`            |
| An event's numbers and lines                                    | its scene's root node in `src/entities/events/`     |
| UI look                                                         | `src/ui/theme/main_theme.tres`                      |
| Sounds (hits, deaths, cards, menus) and menu music              | `src/sounds.tres`                                   |
| A weapon's sounds                                               | Sounds in `src/entities/weapons/defs/<weapon>.tres` |
| A map's music                                                   | Music on the map's root node                        |
| An event's sounds (boss waking, cards dealt...)                 | Sounds on its scene's root node                     |

### Sound

- Short effects as `.wav`, music as `.ogg` with Loop ticked in the Import dock.
- A new sound: duplicate a `SoundEffect` `.tres` next to it, put the new file
  in its Streams (several takes are picked at random) and set its Volume.
- Buses: Music, SFX, UI (all into Master, which has a limiter); each has a
  slider in Options > Audio and the volumes are saved.
- From code: `AudioManager.play_at(stream, position)` in the world,
  `play_flat(stream)` for what happens to you, `play_ui(stream)` in menus.

New weapon or card: duplicate a `.tres` in its `defs/` folder and give it a new `id`.

### Maps

A map is one scene (`src/scenes/maps/`, all listed in the lobby) with its rooms
painted in place; each match the corridors are carved anew and swap groups
trade places. Start from `src/scenes/map_template.tscn`.

- **Rooms:** `MapRoom` nodes under `Rooms`, each with its own `Floor` and
  `Walls` tile layers (walls on physics layer 3).
- **Doorways:** `RoomDoor` nodes at the gaps in a room's wall, arrow pointing out.
- **Links:** `RoomLink` nodes under `Links` for rooms that get a corridor (Chance below 1: sometimes).
- **Swap groups:** rooms with the same Swap Group trade places; `RoomSpot` adds more places.
- **Gated rooms:** closed until an event opens their gate; `EventGate` is a door inside a room that does the same.
- **Room variants:** `RoomVariants` keeps one of its children each match.
- **Spawns, weapons, cards:** `SpawnPoint`, `WeaponSpawner`, `PowerupSpawner` next to `Rooms`; each moves with the room it stands in.
- **Fishing:** a `FishingSpot` by water, its Cast marker over the water (one per map).
- **Outdoors:** tick Outdoors under Layout Rules: roads instead of tunnels, ground between buildings.

"Reroll layout preview" on the root shows a layout; yellow warnings say what is
missing; `git test` tries 30 layouts of every map.

### Events

A map's events are listed in **Events** on its root (`EventSpec`: scene, name,
size). Big ones (boss, room game) come at about ⅓ and ⅔ of the match, two
picked at random; small ones keep their own timing. A spec's **Alternative**
sometimes comes in its turn instead (the maid instead of Shady Fella, half the
time). F9 in debug builds starts the next one.

| Kind                                                         | Folder         | Themes                |
| ------------------------------------------------------------ | -------------- | --------------------- |
| Roaming NPC: wanders, trades cards                           | `roaming_npc/` | Shady Fella           |
| The maid: a portal to her pocket dimension, a clicking fight | `maid/`        | The maid              |
| Boss: wakes in his lair (`BossLair`), fights, drops loot     | `boss/`        | Tutankhamun, the Weeb |
| Room game: a gated room opens for a game (`RoomGameTable`)   | `room_game/`   | Blackjack, Pachinko   |

A new event of a kind is a new scene with that kind's script, set up in the
inspector, plus its spec in the map's Events.
