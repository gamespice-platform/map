class_name GSMapGlobal
extends GSMapEntity

## env_global: a named on/off flag with a counter, shared through [member GSMapIO.globals] by every
## entity that names the same globalstate. The map reads it back with the counter outputs.


func on_map_spawn(io: RefCounted) -> void:
	var g := _state(io)
	if not g.get("init", false):
		g["init"] = true
		g["on"] = key_float("initialstate") != 0.0
		g["counter"] = int(key_float("counter"))


func _state(io: RefCounted) -> Dictionary:
	var name := key("globalstate", targetname)
	if not io.globals.has(name):
		io.globals[name] = {"on": false, "counter": 0}
	return io.globals[name]
