extends RefCounted
class_name SaveDir
## The folder for settings.cfg and progress.cfg (%APPDATA%/Not a Problem on Windows).
## The name is fixed here so renaming the game doesn't lose anyone's saves.
## Files from the old folder get copied over once.

const NAME := "Not a Problem"
## Folders from the game's old names.
const OLD_NAMES: Array[String] = ["Multiplayer Top-down Shooter"]
const FILES: Array[String] = ["settings.cfg", "progress.cfg"]

static var _dir := ""

static func path() -> String:
	if _dir != "":
		return _dir
	var parent := OS.get_environment("APPDATA") if OS.has_environment("APPDATA") else OS.get_user_data_dir().get_base_dir()
	_dir = parent.path_join(NAME)
	DirAccess.make_dir_recursive_absolute(_dir)
	for old_name in OLD_NAMES:
		move_old_files(parent.path_join(old_name), _dir)
	return _dir

## Copies files that `dir` doesn't have yet. The old ones stay as a backup.
static func move_old_files(old: String, dir: String) -> void:
	if not DirAccess.dir_exists_absolute(old):
		return
	for file in FILES:
		var from := old.path_join(file)
		var to := dir.path_join(file)
		if FileAccess.file_exists(from) and not FileAccess.file_exists(to):
			DirAccess.copy_absolute(from, to)

static func file(file_name: String) -> String:
	return path().path_join(file_name)
