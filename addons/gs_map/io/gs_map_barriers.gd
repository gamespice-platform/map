extends RefCounted
## The manifest's [code]barriers[/code] as bodies: one static body per record on the layer of the team it stops. A game that
## gives no [code]barrier_2[/code] / [code]barrier_3[/code] layer gets none, and one parented to a mover hangs under its model.


## The team layers among a world's [code]layers[/code] option; empty when the game has none.
static func layers_of(layers: Dictionary) -> Dictionary[int, int]:
	var out: Dictionary[int, int] = {}
	for team: int in [2, 3]:
		var bits := int(layers.get("barrier_%d" % team, 0))
		if bits != 0:
			out[team] = bits
	return out


## Where the models that carry a barrier stand before their logic first poses them: model -> [Transform3D].
static func rest_poses(visual: Node3D, rows: Array, ents: GSMapEntities) -> Dictionary[int, Transform3D]:
	var out: Dictionary[int, Transform3D] = {}
	for rec: Dictionary in rows:
		var model := _carrier(rec, ents)
		if model >= 0 and not out.has(model):
			var n := _model_node(visual, model)
			if n != null:
				out[model] = n.transform
	return out


## Builds the bodies, binds each to its entity and tells each spawn room its barriers. Returns the bodies.
static func build(visual: Node3D, rows: Array, ents: GSMapEntities, io: GSMapIO, by_team: Dictionary[int, int], poses: Dictionary[int, Transform3D]) -> Array[StaticBody3D]:
	var out: Array[StaticBody3D] = []
	for rec: Dictionary in rows:
		var e := io.entity_of(int(rec["entity"])) as GSMapTeamBarrier
		if e == null:
			continue
		var body := _body(rec)
		if body.get_child_count() == 0:
			body.free()
			continue
		var model := _carrier(rec, ents)
		if poses.has(model):
			body.transform = poses[model].affine_inverse()
			_model_node(visual, model).add_child(body)
		else:
			visual.add_child(body)
		e.aim_first(int(rec.get("stops", 0)), by_team)
		e.bind_node(body)
		if rec.get("room") != null:
			var room := io.entity_of(int(rec["room"])) as GSMapSpawnRoom
			if room != null:
				room.barriers.append(e)
		out.append(body)
	return out


static func _body(rec: Dictionary) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "TeamBarrier%d" % int(rec["entity"])
	body.collision_layer = 0
	body.collision_mask = 0
	for sides: Array in rec.get("brushes", []):
		var corners := _hull_points(sides)
		if corners.size() < 4:
			continue
		var hull := ConvexPolygonShape3D.new()
		hull.points = corners
		var cs := CollisionShape3D.new()
		cs.shape = hull
		body.add_child(cs)
	return body


## The corners of one brush given as [code][nx, ny, nz, d][/code] per side: every meeting of three sides that no other cuts off.
## Not Geometry3D.compute_convex_mesh_points, which drops a corner that rounding puts a hair outside a fourth side.
static func _hull_points(sides: Array) -> PackedVector3Array:
	var planes: Array[Plane] = []
	for s: Array in sides:
		planes.append(Plane(Vector3(s[0], s[1], s[2]), float(s[3])))
	var out := PackedVector3Array()
	for i in planes.size():
		for j in range(i + 1, planes.size()):
			for k in range(j + 1, planes.size()):
				var hit: Variant = planes[i].intersect_3(planes[j], planes[k])
				if hit != null and not planes.any(func(p: Plane) -> bool: return p.distance_to(hit) > 0.002):
					out.append(hit)
	return out


static func _carrier(rec: Dictionary, ents: GSMapEntities) -> int:
	var parent := str(rec.get("parentname", ""))
	if parent == "":
		return -1
	var m := ents.mover_named(parent)
	return m.model if m != null else -1


static func _model_node(visual: Node3D, model: int) -> Node3D:
	for c: Node in visual.get_children():
		if c is Node3D and c.has_meta(&"model") and int(c.get_meta(&"model")) == model:
			return c
	return null
