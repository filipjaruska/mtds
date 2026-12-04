extends SceneTree
## git tool: how the game's code connects. Reads the scripts and scenes (nothing
## runs). Run through tools/tool.sh (git tool ...):
##   flow FUNC [--depth N] [--mermaid]     what happens when FUNC runs
##   callers FUNC [--depth N] [--mermaid]  everything that leads to FUNC
##   signal NAME                           who declares, emits and listens to it
##   rpcs                                  every RPC: who may send it, where it runs, who sends it
## FUNC is Class.func (RoomGameEvent._lock) or just func when the name is unique.
## --mermaid also writes a sequence diagram to tools/out/ (Markdown).

const Index := preload("res://tools/arch/arch_index.gd")
const OUT_DIR := "res://tools/out"

var idx
var _depth := 3
var _mermaid := false
var _shown := {}
var _lines: PackedStringArray = []
var _edges: Array = [] # flow: [from class, to class, label, arrow]; callers: [from func, to func, label]

func _init() -> void:
	var args := Array(OS.get_cmdline_user_args())
	var words: Array = []
	var i := 0
	while i < args.size():
		var a: String = args[i]
		if a == "--depth" and i + 1 < args.size():
			_depth = int(args[i + 1])
			i += 1
		elif a.begins_with("--depth="):
			_depth = int(a.trim_prefix("--depth="))
		elif a == "--mermaid":
			_mermaid = true
		else:
			words.append(a)
		i += 1
	idx = Index.new()
	idx.build()
	var command: String = words[0] if not words.is_empty() else "help"
	var target: String = words[1] if words.size() > 1 else ""
	match command:
		"flow":
			_with_func(target, _flow_root)
		"callers":
			_with_func(target, _callers_root)
		"signal":
			_signal(target)
		"rpcs":
			_rpcs()
		_:
			_help()
	print("\n".join(_lines))
	quit()

func _help() -> void:
	_lines.append("git tool flow FUNC [--depth N] [--mermaid]     what happens when FUNC runs")
	_lines.append("git tool callers FUNC [--depth N] [--mermaid]  everything that leads to FUNC")
	_lines.append("git tool signal NAME                           who declares, emits and listens to it")
	_lines.append("git tool rpcs                                  every RPC: who may send it, where it runs, who sends it")
	_lines.append("FUNC: Class.func (RoomGameEvent._lock) or func when the name is unique.")

func _with_func(spec: String, run: Callable) -> void:
	var found: Array = idx.find(spec)
	if found.is_empty():
		_lines.append("No function '%s'." % spec)
		return
	if found.size() > 1:
		_lines.append("'%s' is in several classes; pick one:" % spec)
		for f in found:
			_lines.append("  %s  %s" % [f.key(), idx.where(f)])
		return
	run.call(found[0])

# --- flow ---------------------------------------------------------------------------------

func _flow_root(f) -> void:
	_lines.append("%s  %s%s" % [f.key(), idx.where(f), _rpc_note(f)])
	_flow(f, "", 1, {f.key(): true})
	_write_mermaid("flow-" + f.key())

func _flow(f, prefix: String, depth: int, path: Dictionary) -> void:
	var items: Array = []
	var seen := {}
	for step in f.steps:
		if step.kind == "emit":
			var owner: String = idx.signal_owner(f, step.qual, step.name)
			if owner == "" or not idx.classes.has(owner) or not step.name in idx.classes[owner].signals:
				continue # an engine signal or a Callable's emit
			var label: String = "signal %s.%s" % [owner, step.name]
			if seen.has(label):
				continue
			seen[label] = true
			items.append({"text": "⚡ " + label + "  (line %d)" % step.line, "handlers": idx.handlers_of(step.name, owner), "edge": [f.cls, owner, step.name, "-)"]})
			continue
		var found: Array = idx.targets(f, step)
		if found.is_empty():
			continue
		if found.size() > 1:
			var names: Array = found.map(func(t): return t.key())
			var key: String = "?" + step.name
			if seen.has(key):
				continue
			seen[key] = true
			items.append({"text": "%s(): one of %s  (line %d)" % [step.name, ", ".join(names), step.line]})
			continue
		var t = found[0]
		if seen.has(t.key()) or t == f:
			continue
		seen[t.key()] = true
		var note: String = ("  ⇒ " + idx.rpc_text(t, step.get("one", false))) if step.kind == "rpc" else ""
		items.append({"text": "%s  (line %d)%s" % [t.key(), step.line, note], "func": t,
			"edge": [f.cls, t.cls, t.name + "()" + (" rpc" if step.kind == "rpc" else ""), "--)" if step.kind == "rpc" else "->>"]})
	for i in range(items.size()):
		var item: Dictionary = items[i]
		var last := i == items.size() - 1
		_lines.append(prefix + ("└─ " if last else "├─ ") + item.text)
		if item.has("edge"):
			_edges.append(item.edge)
		var child_prefix := prefix + ("   " if last else "│  ")
		if item.has("handlers"):
			for h in range(item.handlers.size()):
				var handler: String = item.handlers[h]
				var hlast: bool = h == item.handlers.size() - 1
				var hf = idx.func_by_key(handler) if not handler.begins_with("lambda") else null
				_lines.append(child_prefix + ("└─ " if hlast else "├─ ") + "→ " + handler + ("  " + idx.where(hf) if hf else ""))
				if hf:
					_edges.append([item.edge[1], hf.cls, "→ " + hf.name + "()", "->>"])
					_descend(hf, child_prefix + ("   " if hlast else "│  "), depth, path)
		elif item.has("func"):
			_descend(item.func, child_prefix, depth, path)

func _descend(f, prefix: String, depth: int, path: Dictionary) -> void:
	if depth >= _depth or path.has(f.key()):
		return
	if _shown.has(f.key()):
		_lines.append(prefix + "└─ … (shown above)")
		return
	_shown[f.key()] = true
	path[f.key()] = true
	_flow(f, prefix, depth + 1, path)
	path.erase(f.key())

func _rpc_note(f) -> String:
	return ("  [rpc: %s may send%s]" % ["anyone" if f.rpc == "any_peer" else "its authority", ", runs here too" if f.call_local else ""]) if f.rpc != "" else ""

# --- callers -------------------------------------------------------------------------------

var _reverse := {}

func _callers_root(f) -> void:
	_build_reverse()
	_lines.append("%s  %s%s" % [f.key(), idx.where(f), _rpc_note(f)])
	_callers(f.key(), "", 1, {f.key(): true})
	_write_flowchart("callers-" + f.key())

func _build_reverse() -> void:
	var emitted := {}
	for cls in idx.classes:
		for fname in idx.classes[cls].funcs:
			var f = idx.classes[cls].funcs[fname]
			for step in f.steps:
				if step.kind == "emit":
					var owner: String = idx.signal_owner(f, step.qual, step.name)
					emitted[step.name] = true
					for h in idx.handlers_of(step.name, owner):
						_reverse.get_or_add(h, []).append({"from": f.key(), "text": "%s  ⚡ %s  (%s)" % [f.key(), step.name, _short(f, step.line)]})
					continue
				for t in idx.targets(f, step):
					var how := "rpc  " if step.kind == "rpc" else ""
					_reverse.get_or_add(t.key(), []).append({"from": f.key(), "text": "%s%s  (%s)" % [how, f.key(), _short(f, step.line)]})
	for link in idx.scene_links:
		_reverse.get_or_add(link.handler, []).append({"from": "", "text": "scene %s: %s %s" % [link.scene, link.node if link.node != "." else "root", link.signal]})
	for sig in idx.listeners:
		if emitted.has(sig):
			continue
		for l in idx.listeners[sig]:
			_reverse.get_or_add(l.handler, []).append({"from": "", "text": "engine signal %s (connected in %s:%d)" % [sig, l.file.trim_prefix("res://"), l.line]})

func _short(f, line: int) -> String:
	return "%s:%d" % [idx.classes[f.cls].path.get_file(), line]

const ENGINE_CALLS := {"_ready": "when it enters the game", "_process": "every frame",
	"_physics_process": "every physics frame", "_input": "on input", "_unhandled_input": "on input",
	"_enter_tree": "when it enters the tree", "_exit_tree": "when it leaves", "_init": "when it is made",
	"_draw": "when it redraws", "_notification": "on engine notifications"}

func _callers(key: String, prefix: String, depth: int, path: Dictionary) -> void:
	var fname := key.substr(key.rfind(".") + 1)
	if ENGINE_CALLS.has(fname) and not _reverse.has(key):
		_lines.append(prefix + "└─ ← the engine, " + ENGINE_CALLS[fname])
		return
	var items: Array = []
	var seen := {}
	for r in _reverse.get(key, []):
		if seen.has(r.text):
			continue
		seen[r.text] = true
		items.append(r)
	for i in range(items.size()):
		var r: Dictionary = items[i]
		var last := i == items.size() - 1
		_lines.append(prefix + ("└─ " if last else "├─ ") + "← " + r.text)
		if r.from != "":
			_edges.append([r.from, key, "rpc" if r.text.begins_with("rpc") else ("signal" if "⚡" in r.text else "")])
		if r.from == "" or depth >= _depth or path.has(r.from):
			continue
		if _shown.has(r.from):
			_lines.append(prefix + ("   " if last else "│  ") + "└─ … (shown above)")
			continue
		_shown[r.from] = true
		path[r.from] = true
		_callers(r.from, prefix + ("   " if last else "│  "), depth + 1, path)
		path.erase(r.from)

# --- signal, rpcs --------------------------------------------------------------------------

func _signal(name: String) -> void:
	var owners: Array = []
	for cls in idx.classes:
		if name in idx.classes[cls].signals:
			owners.append(cls)
	_lines.append("signal %s  declared in: %s" % [name, ", ".join(owners) if not owners.is_empty() else "(an engine signal)"])
	_lines.append("emitted by:")
	for cls in idx.classes:
		for fname in idx.classes[cls].funcs:
			var f = idx.classes[cls].funcs[fname]
			for step in f.steps:
				if step.kind == "emit" and step.name == name:
					_lines.append("  %s  (%s)" % [f.key(), _short(f, step.line)])
	_lines.append("listened to by:")
	for l in idx.listeners.get(name, []):
		_lines.append("  %s  (connected in %s:%d)" % [l.handler, l.file.trim_prefix("res://"), l.line])
	for link in idx.scene_links:
		if link.signal == name:
			_lines.append("  %s  (scene %s, node %s)" % [link.handler, link.scene, link.node])

func _rpcs() -> void:
	_build_reverse()
	var all: Array = []
	for cls in idx.classes:
		for fname in idx.classes[cls].funcs:
			var f = idx.classes[cls].funcs[fname]
			if f.rpc != "":
				all.append(f)
	all.sort_custom(func(a, b): return a.key() < b.key())
	for f in all:
		_lines.append("%s%s  %s" % [f.key(), _rpc_note(f), idx.where(f)])
		var senders: Array = _reverse.get(f.key(), []).filter(func(r): return r.text.begins_with("rpc"))
		for r in senders:
			_lines.append("    sent by " + r.text.trim_prefix("rpc  "))

# --- mermaid --------------------------------------------------------------------------------

func _write_mermaid(name: String) -> void:
	if not _mermaid or _edges.is_empty():
		return
	var out := PackedStringArray(["```mermaid", "sequenceDiagram"])
	var seen := {}
	for e in _edges:
		for p in [e[0], e[1]]:
			if not seen.has(p):
				seen[p] = true
				out.append("    participant %s" % p.replace(".gd", "_gd"))
	for e in _edges:
		out.append("    %s%s%s: %s" % [e[0].replace(".gd", "_gd"), e[3], e[1].replace(".gd", "_gd"), e[2]])
	out.append("```")
	_save(name, out)

## callers: who leads to whom, as a flowchart of functions.
func _write_flowchart(name: String) -> void:
	if not _mermaid or _edges.is_empty():
		return
	var out := PackedStringArray(["```mermaid", "flowchart LR"])
	var ids := {}
	for e in _edges:
		for key in [e[0], e[1]]:
			if not ids.has(key):
				ids[key] = "n%d" % ids.size()
				out.append("    %s[\"%s\"]" % [ids[key], key])
	var done := {}
	for e in _edges:
		var line: String = "    %s -->%s %s" % [ids[e[0]], ("|%s|" % e[2]) if e[2] != "" else "", ids[e[1]]]
		if not done.has(line):
			done[line] = true
			out.append(line)
	out.append("```")
	_save(name, out)

func _save(name: String, out: PackedStringArray) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var path := OUT_DIR.path_join(name.replace(".", "-") + ".md")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("# %s\n\n%s\n" % [name, "\n".join(out)])
	_lines.append("\nDiagram: " + ProjectSettings.globalize_path(path))
