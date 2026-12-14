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

## Making things

Weapons, cards, sounds, maps and events each have a template next to them
(`_template.tres`, `_template_ability.gd`, `map_template.tscn`,
`events/_templates/`): duplicate it and follow the notes in it.
