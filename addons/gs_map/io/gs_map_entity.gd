class_name GSMapEntity
extends RefCounted
# Map IO runtimes ("io" parameters here and in every entity) are GSMapIO, typed RefCounted so the entity
# scripts and gs_map_io.gd (which names each of them) do not keep each other's parsers alive.

## One entity of the map's input/output runtime: a name, its keys, its output links and the inputs
## every class has. A class with more behaviour extends this and overrides [method _input].

## Counts every change of any entity's parent, keys, links, enabled or alive state (and a soundscape's), so what is
## read from them once ([GSMapVolumes]) is read again only then. Whoever writes [member keys] or [member links] adds one.
static var state_rev := 0
## Counts every change of any mover's motion, box or model, so gs-sim asks each mover for its own count only then.
static var moves_rev := 0
## Counts every change of any entity's parent, so gs-sim looks at what each volume hangs from only then.
static var parents_rev := 0

var index := -1
var classname := ""
var targetname := ""
var parentname := "":
	set(v):
		if v != parentname:
			parentname = v
			state_rev += 1
			parents_rev += 1
## Lower-cased key to its last written value; output keys are not here, they are [member links].
var keys: Dictionary = {}
## Outputs in the order they fire: [code]{output (lower case), target, input, param, delay, times}[/code]. That is the last
## written first, as in Source: the map compiler writes a mapper's outputs in reverse and the engine turns them round again.
var links: Array = []
var enabled := true:
	set(v):
		if v != enabled:
			enabled = v
			state_rev += 1
var alive := true:
	set(v):
		if v != alive:
			alive = v
			state_rev += 1
var color := ""
## The record this was built from, so a template can make a copy.
var record: Dictionary = {}
## The drawn model this entity drives, bound by [method GSMapIO.bind_world]; the logic runs without one.
var node: Node3D = null
## Asked every tick for a view to update ([method tick_view]); set by classes that move.
var animated := false
## [method origin]'s last answer and what it was read from.
var _origin_text := "\u0001"
var _origin_scale := 0.0
var _origin_offset := Vector3.ZERO
var _origin_at := Vector3.ZERO
## Each class's own variables, listed once ([method reset_round]).
static var _own_vars: Dictionary[GDScript, PackedStringArray] = {}


## Fills from one entity record of the source document ([code]pairs[/code] and [code]outputs[/code]).
func load_record(rec: Dictionary) -> void:
	record = rec
	index = int(rec.get("index", -1))
	classname = str(rec.get("classname", ""))
	targetname = str(rec.get("targetname", ""))
	parentname = str(rec.get("parentname", ""))
	var out_names := {}
	links = []
	for o: Variant in rec.get("outputs", []):
		var od: Dictionary = o
		out_names[str(od["output"]).to_lower()] = true
		links.push_front({"output": str(od["output"]).to_lower(), "target": str(od["target"]),
				"input": str(od["input"]), "param": str(od.get("param", "")),
				"delay": float(od.get("delay", 0.0)), "times": int(od.get("times", -1))})
	keys = {}
	for p: Variant in rec.get("pairs", []):
		var k := str((p as Array)[0]).to_lower()
		if not out_names.has(k):
			keys[k] = str((p as Array)[1])
	state_rev += 1
	enabled = not (flag("startdisabled") or flag("disabled"))
	_configure()


## A key's value, or [param default] when the entity does not have it.
func key(name: String, default: String = "") -> String:
	return str(keys.get(name.to_lower(), default))


## True for a key written as a non-zero number.
func flag(name: String) -> bool:
	return key(name, "0").to_float() != 0.0


func key_float(name: String, default: float = 0.0) -> float:
	var v := key(name)
	return default if v.is_empty() else v.to_float()


func has_spawnflag(bit: int) -> bool:
	return (int(key("spawnflags", "0").to_float()) & bit) != 0


## Runs one input. Returns false when this class has no such input, so the runtime can count it.
func accept(io: RefCounted, input: String, param: String, activator: Variant, caller: Variant) -> bool:
	if not alive:
		return false
	var name := input.to_lower()
	if _input(io, name, param, activator, caller):
		return true
	match name:
		"kill":
			io.kill(self)
		"killhierarchy":
			io.kill_hierarchy(self)
		"addoutput":
			add_output(io, param)
		"fireuser1", "fireuser2", "fireuser3", "fireuser4":
			fire(io, "OnUser" + name.right(1), activator)
		"enable", "turnon":
			set_enabled(io, true)
		"disable", "turnoff":
			set_enabled(io, false)
		"toggle":
			set_enabled(io, not enabled)
		"setparent":
			set_parent(io, param)
		"clearparent":
			set_parent(io, "")
		"color":
			color = param.strip_edges()
			io.report_state(self, "color", color)
		_:
			return false
	return true


## [code]SetParent[/code] / [code]ClearParent[/code]: the parent's name is what [code]KillHierarchy[/code] and
## [method GSMapIO.kill_hierarchy] follow, and a drawn node moves under the parent's drawn node when both
## are bound (a mover then carries it). The attachment point after the name is ignored. No per-frame cost.
func set_parent(io: RefCounted, param: String) -> void:
	var target := param.strip_edges().split(" ", false, 1)[0] if not param.strip_edges().is_empty() else ""
	if target.begins_with("!"):
		target = ""
	if target.to_lower() == parentname.to_lower():
		return
	parentname = target
	_reparent_node(io)
	io.report_state(self, "parent", parentname)


func _reparent_node(io: RefCounted) -> void:
	if node == null or not node.is_inside_tree() or node is RigidBody3D:
		return
	var np: Node = null
	if not parentname.is_empty():
		for p: GSMapEntity in io.resolve(parentname, self, null):
			if p != self and p.node != null and p.node.is_inside_tree() and not node.is_ancestor_of(p.node):
				np = p.node
				break
	if np == null:
		var home: Variant = node.get_meta(&"dm_home_parent", null)
		if home is Node and is_instance_valid(home) and (home as Node).is_inside_tree() and node.get_parent() != home:
			node.reparent(home, true)
		return
	if not node.has_meta(&"dm_home_parent") and node.get_parent() != null:
		node.set_meta(&"dm_home_parent", node.get_parent())
	if node.get_parent() != np:
		node.reparent(np, true)


## Fires an output: queues every link of that name on the runtime.
func fire(io: RefCounted, output: String, activator: Variant, param: String = "") -> int:
	return io.fire(self, output, activator, param)


func set_enabled(io: RefCounted, on: bool) -> void:
	if enabled == on:
		return
	enabled = on
	_enabled_changed(io, on)
	io.report_state(self, "enabled", on)


## [code]AddOutput[/code]: "key value" sets a key, "OnX target:input:param:delay:times" adds a link.
func add_output(io: RefCounted, param: String) -> void:
	var parts := param.strip_edges().split(" ", true, 1)
	if parts.size() < 2:
		return
	var k := parts[0]
	var v := parts[1].strip_edges()
	state_rev += 1
	if k.to_lower().begins_with("on") and (v.count(":") >= 4 or v.count(",") >= 4):
		var f := v.split(":" if v.count(":") >= 4 else ",")
		links.push_front({"output": k.to_lower(), "target": f[0], "input": f[1], "param": f[2],
				"delay": f[3].to_float(), "times": int(f[4].to_float())})
		return
	keys[k.to_lower()] = v
	if k.to_lower() == "targetname":
		io.rename(self, v)
	else:
		_key_changed(io, k.to_lower(), v)


## Puts [param n] under this entity's control and shows the state it already has.
func bind_node(n: Node3D) -> void:
	node = n
	_bound()
	var st := state()
	for k: Variant in st:
		_view_changed(str(k), st[k])


## Runs the entity's own on-tick view update (a mover's pose); [param io] says what tick it is.
func tick_view(_io: RefCounted) -> void:
	pass


## What the use key would do here now, for a prompt; empty when nothing.
# hot-script: rules what the use key offers, a default without a loop
func use_state() -> StringName:
	return &""


## [method use_state] for a body of Source team [param _team] (0: no side).
# hot-script: rules what the use key offers a side, a default without a loop
func use_state_for(_team: int) -> StringName:
	return use_state()


## A game or client touched/used it: a class that answers returns true. Doors and buttons do.
func touched(_io: RefCounted, _activator: Variant, _use: bool) -> bool:
	return false


## Takes a state change from the authority ([method state] keys) without running any logic, and
## shows it. Returns false for a key this class does not know.
func apply_state(io: RefCounted, key: String, value: Variant, tick: int) -> bool:
	match key:
		"enabled":
			enabled = bool(value)
			_enabled_changed(io, enabled)
		"alive":
			alive = reset_alive(bool(value))
		"color":
			color = str(value)
		"parent":
			parentname = str(value)
			_reparent_node(io)
		_:
			if not _apply(io, key, value, tick):
				return false
	io.report_state(self, key, value)
	return true


## Shows [param on] on [member node] and every body under it: drawn and solid, or neither. A body's
## own layers are kept in metadata so it comes back as it was.
static func set_active(n: Node, on: bool, solid: bool = true) -> void:
	if n == null:
		return
	if n is Node3D:
		(n as Node3D).visible = on
	set_solid(n, on and solid)


## Null (a prop entity whose model this build does not draw) is no body.
static func set_solid(n: Node, on: bool) -> void:
	if n is CollisionObject3D:
		var co := n as CollisionObject3D
		if not co.has_meta(&"dm_layers"):
			co.set_meta(&"dm_layers", [co.collision_layer, co.collision_mask])
		var l: Array = co.get_meta(&"dm_layers")
		co.collision_layer = int(l[0]) if on else 0
		co.collision_mask = int(l[1]) if on else 0
	for c in (n.get_children() if n != null else []):
		set_solid(c, on)


## A body entered this entity's volume ([param info]: id, body, position, kind, name, class).
## The default fires [code]OnStartTouch[/code]; a class with a volume of its own overrides it.
func body_enter(io: RefCounted, info: Dictionary) -> void:
	fire(io, "OnStartTouch", info.get("body"))


## A body left the volume.
func body_leave(io: RefCounted, info: Dictionary) -> void:
	fire(io, "OnEndTouch", info.get("body"))


## Once a step for each body still inside (after [method body_enter]).
func body_inside(_io: RefCounted, _info: Dictionary) -> void:
	pass


## The entity's [code]origin[/code] key in the game's metres and axes ([member GSMapIO.unit_scale],
## [member GSMapIO.world_offset]). Parsed once and kept while the key text, scale and offset stay the same
## (soundscapes and fires ask every tick for every body).
func origin(io: RefCounted) -> Vector3:
	var text := key("origin", "0 0 0")
	var scale: float = io.unit_scale
	var offset: Vector3 = io.world_offset
	if text == _origin_text and scale == _origin_scale and offset == _origin_offset:
		return _origin_at
	var f := text.split_floats(" ", false)
	var at := offset
	if f.size() >= 3:
		at = Vector3(f[0], f[2], -f[1]) * scale + offset
	_origin_text = text
	_origin_scale = scale
	_origin_offset = offset
	_origin_at = at
	return at


## A Source direction vector (x, y, z) in Godot axes.
static func to_godot_dir(v: Vector3) -> Vector3:
	return Vector3(v.x, v.z, -v.y)


## Called once the keys are read.
func _configure() -> void:
	pass


## A class's own inputs (lower-cased name); return true when handled.
func _input(_io: RefCounted, _name: String, _param: String, _activator: Variant, _caller: Variant) -> bool:
	return false


## Called at map start, after every entity is built.
func on_map_spawn(_io: RefCounted) -> void:
	pass


func _enabled_changed(_io: RefCounted, _on: bool) -> void:
	pass


## What [method reset_round] leaves as it is: what the entity is bound to, not what it did.
func reset_keeps() -> PackedStringArray:
	return ["node", "record", "state_rev", "animated"]


## A round restart: back to the record, as if the map had just loaded. The queue is empty by then and [method on_map_spawn] follows; [GSMapRound] sends what changed.
func reset_round(io: RefCounted) -> void:
	var first_name := str(record.get("targetname", ""))
	if targetname != first_name:
		io.rename(self, first_name)
	var script: GDScript = get_script()
	if not _own_vars.has(script):
		var names := PackedStringArray()
		for p: Dictionary in get_property_list():
			if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
				names.append(str(p["name"]))
		_own_vars[script] = names
	var fresh: GSMapEntity = script.new()
	fresh.load_record(record)
	var kept := reset_keeps()
	var was_parent := parentname
	var was_alive := alive
	for n: String in _own_vars[script]:
		if not kept.has(n):
			set(n, fresh.get(n))
	state_rev += 1
	if parentname != was_parent:
		_reparent_node(io)
	alive = was_alive
	alive = reset_alive(true)


## Its new [member alive]; one that exists again after a round restart shows what its removal hid.
func reset_alive(on: bool) -> bool:
	if on and not alive:
		set_active(node, true)
	return on


## A bound node arrived; remember what you need from it.
func _bound() -> void:
	pass


## A state key changed (here or from the authority): show it on [member node].
func _view_changed(key: String, value: Variant) -> void:
	if node != null and key == "alive" and not bool(value):
		set_active(node, false)


## A class's own keys from the authority; true when it took the key.
func _apply(_io: RefCounted, _key: String, _value: Variant, _tick: int) -> bool:
	return false


func _key_changed(_io: RefCounted, _name: String, _value: String) -> void:
	pass


## Per-entity state a client would need; logic classes add their own values.
func state() -> Dictionary:
	var st := {"enabled": enabled, "alive": alive, "color": color}
	if parentname != str(record.get("parentname", "")):
		st["parent"] = parentname
	return st


func describe() -> Dictionary:
	return {"index": index, "classname": classname, "targetname": targetname, "links": links.size(),
			"enabled": enabled, "alive": alive}
