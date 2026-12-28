extends RefCounted
## Brush entities parented to a mover (a wall on a lift, a board on a door, a button in a train), hung under the mover's own model
## node: whatever poses the mover takes them along, body and mesh, with nothing to do per tick.


## Every node under [param visual] that stands for a model of the map, however deep a carrier put it: model -> [Node3D].
static func build_model_index(visual: Node3D) -> Dictionary[int, Node3D]:
	var out: Dictionary[int, Node3D] = {}
	for c: Node in visual.find_children("*", "Node3D", true, false):
		if c.has_meta(&"model"):
			out[int(c.get_meta(&"model"))] = c as Node3D
	return out


## The models that ride another: model -> the model of the nearest mover up its [code]parentname[/code] chain. Without [param panes] a
## breakable stays out: a game that builds its own panes holds their bodies elsewhere.
static func carried(io: GSMapIO, panes: bool) -> Dictionary[int, int]:
	var out: Dictionary[int, int] = {}
	for e: GSMapEntity in io.entities:
		if e.parentname.is_empty() or (not panes and e is GSMapBreakable and not e is GSMapPhysbox):
			continue
		var model := _model_of(e)
		if model <= 0:
			continue
		for m: GSMapMoverNode in GSMapVolumeNode._movers_above(io, e.parentname):
			var under := _model_of(m)
			if under > 0 and under != model:
				out[model] = under
				break
	return out


## Hangs the nodes of [param rides] ([method carried]) while every model still stands where the map compiled it, and the bodies of
## [param glass] with their drawn models. Returns how many ride.
static func hang(visual: Node3D, rides: Dictionary[int, int], glass: Array[GSMapGlass]) -> int:
	if rides.is_empty():
		return 0
	var nodes := build_model_index(visual)
	var n := 0
	for model: int in rides:
		var node: Node3D = nodes.get(model)
		var under: Node3D = nodes.get(rides[model])
		if node == null or under == null or node.is_ancestor_of(under):
			continue
		# The carrier undoes the mover's own rest pose, so the hung node keeps the numbers it had and may be posed itself.
		var carrier := Node3D.new()
		carrier.name = "Carried%d" % model
		carrier.transform = under.transform.affine_inverse()
		under.add_child(carrier)
		node.set_meta(&"dm_home_parent", visual)
		node.reparent(carrier, false)
		for pane: GSMapGlass in glass:
			if pane.model == model:
				pane.reparent(carrier, false)
		n += 1
	return n


static func _model_of(e: GSMapEntity) -> int:
	var key := e.key("model")
	return int(key.substr(1)) if key.begins_with("*") else -1
