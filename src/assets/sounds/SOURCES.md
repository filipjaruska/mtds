# Where the sounds come from

Every file here is a copy from one of two sound packs, "400 Sounds Pack" and
"96 Extra SFX" (folder names as in the packs: Weapons/, Combat and Gore/...).
The packs themselves are not kept. The copies were levelled with ffmpeg so
they mix together: shots loudest, UI and ambience quiet.
The file names are the pack's own, except:

| File | Made from |
|---|---|
| `weapons/pistol_fire (tmp).wav` | Weapons/shot_muffled |
| `weapons/mp5_fire (tmp).wav` | shot_muffled, pitched up ×1.2 |
| `weapons/m4_fire (tmp).wav` | shot_muffled, pitched down ×0.9 |
| `weapons/m1903_fire (tmp).wav` | shot_muffled, pitched down ×0.7 |
| `weapons/shotgun_fire (tmp).wav` | shot_muffled ×0.8 mixed with 96 Extra SFX/impact_heavy_dull |
| `world/ambient_wind.wav`, `world/water_dripping.wav` | the pack's, made mono (they loop) |

The gunshots are "(tmp)": the packs have no real ones. To replace one, save a
real gunshot over the file under the same name, then remove "(tmp)" in
Godot's FileSystem dock.

The `.tres` files are AudioStreamRandomizers: several takes and/or a random
pitch per play, so repeated sounds don't sound identical.

Licence: check the packs' store page and put the author here for the credits.
