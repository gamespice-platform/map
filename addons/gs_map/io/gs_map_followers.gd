extends RefCounted
## The props parented to a mover (a prop record's [code]follows[/code], the door panels of most team maps), hung under the
## mover's own model node: whatever moves the model (gs-sim, a replicated state) moves them with it, with nothing to do per tick.


## Where each followed model stands before its mover's logic first poses it: model -> [Transform3D].
static func shut_poses(visual: Node3D, rows: Array, model_of: Dictionary) -> Dictionary:
	var wanted := {}
	for rec: Dictionary in rows:
		wanted[int(model_of[int(rec["follows"])])] = true
	var out := {}
	for c: Node in visual.get_children():
		if c is Node3D and c.has_meta(&"model") and wanted.has(int(c.get_meta(&"model"))):
			out[int(c.get_meta(&"model"))] = (c as Node3D).transform
	return out


## Hangs [param built] ([method GSMapBspMesh.prop_stand_ins] of [param rows]) under the models. One whose model has no node
## stays under [param visual], where the map put it. Returns the nodes.
static func hang(visual: Node3D, rows: Array, built: Array[Dictionary], model_of: Dictionary, poses: Dictionary) -> Array[Node3D]:
	var nodes := {}
	for c: Node in visual.get_children():
		if c is Node3D and c.has_meta(&"model"):
			nodes[int(c.get_meta(&"model"))] = c
	var out: Array[Node3D] = []
	for i: int in rows.size():
		var n: Node3D = built[i]["node"]
		if n == null:
			continue
		var model := int(model_of[int(rows[i]["follows"])])
		if nodes.has(model):
			n.transform = (poses.get(model, Transform3D.IDENTITY) as Transform3D).affine_inverse() * n.transform
			(nodes[model] as Node3D).add_child(n)
		else:
			visual.add_child(n)
		out.append(n)
	return out
