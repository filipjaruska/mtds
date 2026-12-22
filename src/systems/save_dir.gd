extends RefCounted
class_name SaveDir
## The folder for settings.cfg and progress.cfg (%APPDATA%/Not a Problem on Windows).
## The name is fixed here so renaming the game doesn't lose anyone's saves.

const NAME := "Not a Problem"

static var _dir := ""

static func path() -> String:
	if _dir != "":
		return _dir
	var parent := OS.get_environment("APPDATA") if OS.has_environment("APPDATA") else OS.get_user_data_dir().get_base_dir()
	_dir = parent.path_join(NAME)
	DirAccess.make_dir_recursive_absolute(_dir)
	return _dir

static func file(file_name: String) -> String:
	return path().path_join(file_name)
