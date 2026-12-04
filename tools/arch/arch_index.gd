extends RefCounted
## Parses scripts and scenes as text to find calls, signals and RPCs between
## the game's own functions. Ambiguous calls list every candidate. Used by
## tools/arch/arch.gd.

const SKIP := ["if", "elif", "while", "for", "match", "return", "func", "and", "or", "not",
	"print", "printerr", "push_error", "push_warning", "assert", "await", "preload", "load",
	"range", "str", "int", "float", "bool", "len", "is_instance_valid", "super"]

## class name -> {path, extends (class name or ""), funcs: {name: Func}, signals: [names]}
var classes := {}
## function name -> [class names defining it]
var by_name := {}
## signal name -> [{class, handler (class.func or "lambda in class.func"), line}]
var listeners := {}
## [{signal, scene, node, handler}] signal connections made in .tscn files
var scene_links := []
var autoloads := {} # autoload name -> class name
## Engine method names, so calls on untyped variables aren't mistaken for game calls.
var builtin := {}
const VARIANT_METHODS := ["is_empty", "has", "find", "size", "append", "append_array", "erase", "get",
	"set", "clear", "keys", "values", "push_back", "push_front", "pop_back", "pop_front", "pop_at",
	"filter", "map", "reduce", "any", "all", "sort", "sort_custom", "duplicate", "merge", "count",
	"insert", "remove_at", "slice", "front", "back", "pick_random", "shuffle", "reverse", "resize",
	"fill", "assign", "begins_with", "ends_with", "split", "join", "strip_edges", "replace", "format",
	"to_int", "to_float", "to_lower", "to_upper", "left", "right", "substr", "contains", "length",
	"distance_to", "distance_squared_to", "normalized", "angle", "rotated", "clamp", "lerp", "abs",
	"floor", "round", "ceil", "dot", "has_point", "grow", "expand", "merge", "get_center", "has_area",
	"is_valid_int", "is_valid_float", "get_slice", "trim_prefix", "trim_suffix", "get_file", "get_basename"]

class Func:
	var cls: String
	var name: String
	var line: int
	var rpc := "" # "", "authority", "any_peer"
	var call_local := false
	## In order: {kind: call|rpc|emit, qual, name, line}
	var steps: Array = []
	var types := {} # local variable/param -> type name
	func key() -> String:
		return cls + "." + name

# --- Reading ---------------------------------------------------------------------------

func build(roots: Array = ["res://src"]) -> void:
	for name in VARIANT_METHODS:
		builtin[name] = true
	for engine_class in ["Node2D", "Control", "CanvasLayer", "Area2D", "CharacterBody2D", "StaticBody2D",
			"TileMapLayer", "Label", "Sprite2D", "Timer", "Tween", "SceneTree", "MultiplayerAPI", "Resource", "RefCounted"]:
		for method in ClassDB.class_get_method_list(engine_class):
			builtin[method.name] = true
	_read_autoloads()
	var files: Array[String] = []
	for root in roots:
		_walk(root, ".gd", files)
	for path in files:
		_read_script(path)
	for name in autoloads.keys():
		var path: String = autoloads[name]
		var cls := _class_of_path(path)
		if cls.ends_with(".gd") and classes.has(cls):
			_rename(cls, name) # an autoload without class_name: call it by its autoload name
			cls = name
		autoloads[name] = cls
		# Connections read before the autoloads had names point at the file.
		for sig in listeners:
			for l in listeners[sig]:
				if l.class == path:
					l.class = cls
	var scenes: Array[String] = []
	for root in roots:
		_walk(root, ".tscn", scenes)
	for path in scenes:
		_read_scene(path)

func _walk(dir: String, ext: String, out: Array[String]) -> void:
	for file in DirAccess.get_files_at(dir):
		if file.ends_with(ext):
			out.append(dir.path_join(file))
	for sub in DirAccess.get_directories_at(dir):
		_walk(dir.path_join(sub), ext, out)

func _read_autoloads() -> void:
	var text := FileAccess.get_file_as_string("res://project.godot")
	var in_section := false
	for line in text.split("\n"):
		if line.begins_with("["):
			in_section = line.strip_edges() == "[autoload]"
			continue
		if in_section and "=" in line:
			var name := line.get_slice("=", 0).strip_edges()
			autoloads[name] = line.get_slice("=", 1).strip_edges().trim_prefix("\"").trim_suffix("\"").trim_prefix("*")

func _rename(old: String, new: String) -> void:
	classes[new] = classes[old]
	classes.erase(old)
	for fname in classes[new].funcs:
		classes[new].funcs[fname].cls = new
		var owners: Array = by_name[fname]
		owners[owners.find(old)] = new
	for sig in listeners:
		for l in listeners[sig]:
			if l.class == old:
				l.class = new
			if l.handler.begins_with(old + "."):
				l.handler = new + l.handler.trim_prefix(old)

func _class_of_path(path: String) -> String:
	for cls in classes:
		if classes[cls].path == path:
			return cls
	return path.get_file()

var _re_func := RegEx.create_from_string("^(?:static\\s+)?func\\s+(\\w+)\\s*\\(([^)]*)")
var _re_class := RegEx.create_from_string("^class_name\\s+(\\w+)")
var _re_extends := RegEx.create_from_string("^extends\\s+\"?([\\w:/\\.]+)\"?")
var _re_signal := RegEx.create_from_string("^signal\\s+(\\w+)")
var _re_var_type := RegEx.create_from_string("var\\s+(\\w+)\\s*:\\s*(\\w+)")
var _re_param_type := RegEx.create_from_string("(\\w+)\\s*:\\s*(\\w+)")
var _re_rpc := RegEx.create_from_string("(?:([\\w\\.]+)\\.)?(\\w+)\\.(rpc_id|rpc)\\(")
var _re_emit := RegEx.create_from_string("(?:([\\w\\.]+)\\.)?(\\w+)\\.emit\\(")
var _re_connect := RegEx.create_from_string("(?:([\\w\\.]+)\\.)?(\\w+)\\.connect\\(\\s*([\\w\\.]+)")
var _re_deferred := RegEx.create_from_string("call_deferred\\(\\s*\"(\\w+)\"|(\\w+)\\.call_deferred\\(")
var _re_call := RegEx.create_from_string("(?:([\\w\\.]+)\\.)?(\\w+)\\(")

func _read_script(path: String) -> void:
	var text := FileAccess.get_file_as_string(path)
	var lines := text.split("\n")
	var cls := path.get_file()
	var parent := ""
	for line in lines:
		var m := _re_class.search(line)
		if m:
			cls = m.get_string(1)
		m = _re_extends.search(line)
		if m:
			parent = m.get_string(1)
	var info := {"path": path, "extends": parent, "funcs": {}, "signals": [], "types": {}}
	classes[cls] = info
	var current: Func = null
	var pending_rpc := ""
	for i in range(lines.size()):
		var raw: String = lines[i]
		var line := _strip_comment(raw)
		if line.strip_edges().is_empty():
			continue
		var top := not raw.begins_with("\t") and not raw.begins_with(" ")
		if top:
			if line.begins_with("@rpc"):
				pending_rpc = line
				continue
			var m := _re_func.search(line)
			if m:
				current = Func.new()
				current.cls = cls
				current.name = m.get_string(1)
				current.line = i + 1
				if pending_rpc != "":
					current.rpc = "any_peer" if "any_peer" in pending_rpc else "authority"
					current.call_local = "call_local" in pending_rpc
				for p in _re_param_type.search_all(m.get_string(2)):
					current.types[p.get_string(1)] = p.get_string(2)
				info.funcs[current.name] = current
				by_name.get_or_add(current.name, []).append(cls)
				pending_rpc = ""
				_scan(current, line.substr(m.get_end()), i + 1)
				continue
			pending_rpc = "" if not line.begins_with("@") else pending_rpc
			var s := _re_signal.search(line)
			if s:
				info.signals.append(s.get_string(1))
			var v := _re_var_type.search(line)
			if v:
				info.types[v.get_string(1)] = v.get_string(2)
			current = null
			continue
		if current:
			var v := _re_var_type.search(line)
			if v:
				current.types[v.get_string(1)] = v.get_string(2)
			_scan(current, line, i + 1)

func _strip_comment(line: String) -> String:
	var quote := ""
	for i in range(line.length()):
		var c := line[i]
		if quote != "":
			if c == quote:
				quote = ""
		elif c == "\"" or c == "'":
			quote = c
		elif c == "#":
			return line.substr(0, i)
	return line

## What comes before ".name", or "?" after a call chain.
func _qual(line: String, m: RegExMatch) -> String:
	var qual := m.get_string(1)
	if qual == "" and m.get_start(2) > 0 and line[m.get_start(2) - 1] == ".":
		return "?"
	return qual

## Calls, RPCs, emits and connections in one line, in the order they appear.
func _scan(f: Func, line: String, line_no: int) -> void:
	var found: Array = []
	var taken := {}
	for m in _re_rpc.search_all(line):
		found.append({"at": m.get_start(), "kind": "rpc", "qual": _qual(line, m), "name": m.get_string(2), "line": line_no, "one": m.get_string(3) == "rpc_id"})
		taken[m.get_start(2)] = true
	for m in _re_emit.search_all(line):
		found.append({"at": m.get_start(), "kind": "emit", "qual": _qual(line, m), "name": m.get_string(2), "line": line_no})
		taken[m.get_start(2)] = true
	for m in _re_connect.search_all(line):
		var handler := m.get_string(3)
		var target := ("lambda in " + f.key()) if handler == "func" else _resolve_handler(f, handler)
		listeners.get_or_add(m.get_string(2), []).append({"class": _qual_class(f, m.get_string(1)), "handler": target, "line": line_no, "file": classes[f.cls].path})
		taken[m.get_start(2)] = true
	for m in _re_deferred.search_all(line):
		var name := m.get_string(1) if m.get_string(1) != "" else m.get_string(2)
		found.append({"at": m.get_start(), "kind": "call", "qual": "", "name": name, "line": line_no})
		taken[m.get_start(2)] = true
	for m in _re_call.search_all(line):
		var name := m.get_string(2)
		if taken.has(m.get_start(2)) or name in SKIP or name in ["emit", "connect", "rpc", "rpc_id", "call_deferred"]:
			continue
		if line.substr(0, m.get_start(2)).strip_edges().ends_with("func"):
			continue
		found.append({"at": m.get_start(), "kind": "call", "qual": _qual(line, m), "name": name, "line": line_no})
	found.sort_custom(func(a, b): return a.at < b.at)
	for step in found:
		step.erase("at")
		f.steps.append(step)

func _resolve_handler(f: Func, handler: String) -> String:
	if "." in handler:
		var parts := handler.split(".")
		return _qual_class(f, parts[0]) + "." + parts[1]
	return f.cls + "." + handler

func _read_scene(path: String) -> void:
	var text := FileAccess.get_file_as_string(path)
	var ext := {} # id -> path
	var node_script := {} # node path -> script path
	var current := ""
	var re_ext := RegEx.create_from_string("\\[ext_resource[^\\]]*path=\"([^\"]+)\"[^\\]]*id=\"([^\"]+)\"")
	var re_node := RegEx.create_from_string("\\[node name=\"([^\"]+)\"(?:[^\\]]*parent=\"([^\"]*)\")?")
	var re_script := RegEx.create_from_string("^script = ExtResource\\(\"([^\"]+)\"\\)")
	var re_conn := RegEx.create_from_string("\\[connection signal=\"(\\w+)\" from=\"([^\"]*)\" to=\"([^\"]*)\" method=\"(\\w+)\"")
	for line in text.split("\n"):
		var m := re_ext.search(line)
		if m:
			ext[m.get_string(2)] = m.get_string(1)
			continue
		m = re_node.search(line)
		if m:
			var parent := m.get_string(2)
			current = "." if parent == "" and not "parent=" in line else (m.get_string(1) if parent == "." else parent + "/" + m.get_string(1))
			continue
		m = re_script.search(line)
		if m and ext.has(m.get_string(1)):
			node_script[current] = ext[m.get_string(1)]
			continue
		m = re_conn.search(line)
		if m:
			var to: String = m.get_string(3)
			var script: String = node_script.get(to, "")
			var cls := _class_of_path(script) if script != "" else "?"
			scene_links.append({"signal": m.get_string(1), "scene": path.get_file(), "node": m.get_string(2), "handler": cls + "." + m.get_string(4)})

# --- Resolving ---------------------------------------------------------------------------

func _qual_class(f: Func, qual: String) -> String:
	if qual == "" or qual == "self":
		return f.cls
	var head := qual.get_slice(".", 0)
	if autoloads.has(head):
		return autoloads[head]
	if classes.has(head):
		return head
	var t: String = f.types.get(head, classes[f.cls].types.get(head, ""))
	return t if classes.has(t) else ""

func _ancestors(cls: String) -> Array:
	var out := []
	var c := cls
	while c != "" and classes.has(c) and not out.has(c):
		out.append(c)
		var parent: String = classes[c].extends
		c = _class_of_path(parent) if parent.begins_with("res://") else parent
	return out

## The functions a step may reach: one when it is clear, several (or none) when not.
func targets(f: Func, step: Dictionary) -> Array:
	var name: String = step.name
	var qual: String = step.qual
	if step.kind == "rpc" and qual == "":
		qual = "self"
	var owner := _qual_class(f, qual)
	if qual == "super":
		var up := _ancestors(f.cls)
		owner = up[1] if up.size() > 1 else ""
	if owner != "":
		for c in _ancestors(owner):
			if classes[c].funcs.has(name):
				return [classes[c].funcs[name]]
		# A subclass may define it (a virtual): every subclass of owner that does.
		var subs := []
		for c in classes:
			if owner in _ancestors(c) and classes[c].funcs.has(name):
				subs.append(classes[c].funcs[name])
		return subs
	if builtin.has(name):
		return [] # most likely the engine's (an array's, a node's...)
	var candidates: Array = by_name.get(name, [])
	return candidates.map(func(c): return classes[c].funcs[name])

func find(spec: String) -> Array:
	var out := []
	if "." in spec:
		var cls := spec.substr(0, spec.rfind("."))
		var name := spec.substr(spec.rfind(".") + 1)
		for c in classes:
			if (c == cls or c.get_basename() == cls) and classes[c].funcs.has(name):
				out.append(classes[c].funcs[name])
	else:
		for c in by_name.get(spec, []):
			out.append(classes[c].funcs[spec])
	return out

## Who listens to signal `name` (declared in `cls` when known): code and scenes.
func handlers_of(name: String, cls: String) -> Array:
	var out := []
	for l in listeners.get(name, []):
		if cls == "" or l.class == "" or l.class == cls or cls in _ancestors(l.class) or l.class in _ancestors(cls):
			out.append(l.handler)
	for link in scene_links:
		if link.signal == name:
			out.append(link.handler)
	return out

func signal_owner(f: Func, qual: String, name: String) -> String:
	var owner := _qual_class(f, qual)
	if owner == "":
		for c in classes:
			if name in classes[c].signals:
				return c
		return ""
	for c in _ancestors(owner):
		if name in classes[c].signals:
			return c
	return owner

func func_by_key(key: String) -> Func:
	var cls := key.substr(0, key.rfind("."))
	var name := key.substr(key.rfind(".") + 1)
	return classes[cls].funcs.get(name) if classes.has(cls) else null

func where(f: Func) -> String:
	return "%s:%d" % [classes[f.cls].path.trim_prefix("res://"), f.line]

func rpc_text(f: Func, to_one: bool) -> String:
	if f.rpc == "":
		return ""
	var to := "one peer" if to_one else "every peer"
	return "rpc → %s%s, %s may send" % [to, " and here" if f.call_local else "", "anyone" if f.rpc == "any_peer" else "its authority"]
