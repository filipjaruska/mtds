extends RefCounted
class_name ImpactFx
## Spawns impact and weapon-break effects. The scenes are in weapons/fx/.

const WALL := preload("res://src/entities/weapons/fx/wall_impact.tscn")
const PLAYER := preload("res://src/entities/weapons/fx/player_impact.tscn")
const SHIELD := preload("res://src/entities/weapons/fx/shield_impact.tscn")
const SHATTER := preload("res://src/entities/weapons/fx/weapon_shatter.tscn")

static func play(parent: Node, at: Vector2, dir: Vector2, impact: int) -> void:
	match impact:
		BulletFx.Impact.WALL:
			_spawn(WALL, parent, at, dir)
			AudioManager.play_at(AudioManager.BANK.hit_wall, at)
		BulletFx.Impact.PLAYER:
			_spawn(PLAYER, parent, at, dir)
			AudioManager.play_at(AudioManager.BANK.hit_player, at)
		BulletFx.Impact.SHIELD:
			_spawn(SHIELD, parent, at, dir)
			AudioManager.play_at(AudioManager.BANK.hit_shield, at)

static func shatter(parent: Node, at: Vector2, dir: Vector2) -> void:
	_spawn(SHATTER, parent, at, dir)
	AudioManager.play_at(AudioManager.BANK.weapon_shatter, at)

## Position before adding to the tree, or particles start at the origin.
static func _spawn(scene: PackedScene, parent: Node, at: Vector2, dir: Vector2) -> void:
	var effect: Node2D = scene.instantiate()
	effect.top_level = true
	effect.position = at
	effect.rotation = dir.angle()
	parent.add_child(effect)
