extends "tests_deferred.gd"


## Props a game gives bodies of its own: gone from the drawn world and the static bodies, and handed over one by one.
func _test_physics_props(world: GSMapBspMesh, ell: Callable) -> void:
	var scene_for := func(id: String) -> PackedScene: return null if id == "none" else ell.call(id)
	var before: Array = world.manifest["props"]
	var phys := {"kind": "barrel", "mass": 40.0, "health": 30.0, "material": "metal"}
	world.manifest["props"] = [
		{"model": "models/a.mdl", "stand_in": "ell", "at": [0, 0, 0], "yaw": 0.0, "scale": 1.0, "solid": 6},
		{"model": "models/a.mdl", "stand_in": "ell", "at": [5, 0, 0], "yaw": 90.0, "scale": 1.0, "solid": 6, "phys": phys},
		{"model": "models/can.mdl", "stand_in": "none", "at": [9, 0, 0], "solid": 6, "phys": phys, "collide": {"box": [0.2, 0.2, 0.2], "at": [9, 0.1, 0], "yaw": 0.0}},
		{"model": "models/a.mdl", "stand_in": "ell", "at": [7, 0, 0], "solid": 6, "phys": phys, "sky3d": true}]
	_check(world.phys_props().size() == 2, "phys_props lists the props with a phys record, not the 3D sky's: %d" % world.phys_props().size())
	var all := world.build_prop_collision(scene_for)
	var rows := [{"model": "models/can.mdl", "at": [9, 0, 0]}, {"model": "models/a.mdl", "at": [5.01, 0, 0]}, {"model": "models/gone.mdl", "stand_in": "none", "at": [0, 0, 0]}]
	_check(world.skip_props(rows) == 2, "skip_props matches by model and place")
	var left := world.build_prop_collision(scene_for)
	var stray := left.get_children().filter(func(c: Node) -> bool: return (c as Node3D).position.x > 3.0 and (c as Node3D).position.x < 6.5)
	_check(left.get_child_count() < all.get_child_count() and stray.is_empty(), "a skipped prop leaves no static box behind")
	var drawn := world.build_props(scene_for)
	_check(drawn.get_child_count() == 2, "...and is not drawn: %d" % drawn.get_child_count())
	var own := world.prop_stand_ins(rows, scene_for)
	_check(own.size() == 3 and own[0]["node"] != null and (own[0]["boxes"] as Array).size() == 1 and (own[0]["boxes"][0]["size"] as Vector3).is_equal_approx(Vector3.ONE * 0.2),
			"a can too small for a static box still has one for its body")
	_check((own[1]["node"] as Node3D).position.is_equal_approx(Vector3(5, 0, 0)) and (own[1]["boxes"] as Array).size() >= 2, "a stand-in stands where the map drew it, with its boxes")
	_check(own[2]["node"] == null and (own[2]["boxes"] as Array).is_empty(), "a row with nothing to draw gives nothing, in its place in the list")
	var by_itself := world.prop_stand_ins([{"model": "models/added.mdl", "stand_in": "none", "at": [2, 0, 0], "size": [1.0, 2.0, 0.5]}], scene_for)
	_check(by_itself[0]["node"] != null and by_itself[0]["boxes"][0]["size"] == Vector3(1.0, 2.0, 0.5), "a row the manifest has not, with its three sides, still has a stand-in")
	var bare := world.prop_stand_ins(rows, scene_for, false)
	_check(bare[1]["node"] == null and (bare[1]["boxes"] as Array).size() == (own[1]["boxes"] as Array).size(), "a server gets the same boxes and no meshes")
	_check(world.skip_props([]) == 0 and world.kept_props().size() == 4, "an empty list puts them back")
	for n: Node in [all, left, drawn, own[0]["node"], own[1]["node"], by_itself[0]["node"]]:
		n.free()
	world.manifest["props"] = [{"model": "models/oak.mdl", "stand_in": "tree", "at": [0, 0, 0], "solid": 6, "collide": {"box": [12.0, 18.0, 11.0], "at": [0, 9, 0], "yaw": 0.0}},
		{"model": "models/roof.mdl", "stand_in": "none", "at": [40, 0, 0], "solid": 6, "collide": {"box": [12.0, 3.0, 11.0], "at": [40, 9, 0], "yaw": 0.0}}]
	var big := world.build_prop_collision(scene_for)
	var trunk: Vector3 = ((big.get_child(0) as CollisionShape3D).shape as BoxShape3D).size if big.get_child_count() > 0 else Vector3.ZERO
	_check(big.get_child_count() == 1 and trunk.is_equal_approx(Vector3(0.8, 18.0, 0.8)), "a tree wider than the largest solid prop still has its trunk, a roof has nothing: %d %s" % [big.get_child_count(), trunk])
	big.free()
	world.manifest["props"] = before


## A solid prop too wide to collide as one box: split so the gaps the drawn mesh leaves stay open, and a tree as its trunk however wide.
func _test_big_props(world: GSMapBspMesh) -> void:
	var before: Array = world.manifest["props"]
	var parts := {
		# Five posts 2.4 m apart with no rails, a 10 m arch 6 m wide inside, a container, a planted patch.
		"posts": [[Vector3(-4.8, 1, 0), Vector3(0.2, 2, 0.2)], [Vector3(-2.4, 1, 0), Vector3(0.2, 2, 0.2)], [Vector3(0, 1, 0), Vector3(0.2, 2, 0.2)],
				[Vector3(2.4, 1, 0), Vector3(0.2, 2, 0.2)], [Vector3(4.8, 1, 0), Vector3(0.2, 2, 0.2)]],
		"arch": [[Vector3(-4, 3, 0), Vector3(2, 6, 1)], [Vector3(4, 3, 0), Vector3(2, 6, 1)], [Vector3(0, 6.5, 0), Vector3(10, 1, 1)]],
		"container": [[Vector3(0, 1.5, 0), Vector3(12, 3, 3)]]}
	var scene_for := func(id: String) -> PackedScene:
		var root := Node3D.new()
		for part: Array in parts.get(id, parts["container"]):
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = part[1]
			mi.mesh = bm
			mi.position = part[0]
			root.add_child(mi)
			mi.owner = root
		var packed := PackedScene.new()
		packed.pack(root)
		root.free()
		return packed
	var body_of := func(id: String, yaw: float, more: Dictionary) -> StaticBody3D:
		# A stand-in faces a quarter turn from its record's yaw.
		var rec := {"stand_in": id, "at": [20, 0, 0], "yaw": yaw - 90.0, "scale": 1.0, "solid": 6}
		rec.merge(more)
		world.manifest["props"] = [rec]
		return world.build_prop_collision(scene_for)

	var posts: StaticBody3D = body_of.call("posts", 0.0, {})
	var blocked := 0
	var open := 0
	for i in 5:
		blocked += int(_solid_at(posts, Vector3(15.2 + 2.4 * i, 1, 0)))
	for i in 4:
		# The whole width a standing body needs, at three heights.
		for y: float in [0.1, 1.0, 1.9]:
			for x: float in [-0.7, 0.0, 0.7]:
				open += int(not _solid_at(posts, Vector3(16.4 + 2.4 * i + x, y, 0)))
	_check(blocked == 5, "every post of a 10 m fence collides: %d of 5" % blocked)
	_check(open == 36, "...and the gaps between them do not: %d of 36 points free" % open)
	posts.free()

	for yaw: float in [0.0, 90.0]:
		var arch: StaticBody3D = body_of.call("arch", yaw, {})
		var turn := Basis(Vector3.UP, deg_to_rad(yaw))
		var at := func(p: Vector3) -> bool: return _solid_at(arch, Vector3(20, 0, 0) + turn * p)
		_check(at.call(Vector3(-4, 1, 0)) and at.call(Vector3(4, 1, 0)) and at.call(Vector3(0, 6.5, 0)), "a big arch at yaw %d collides at its legs and its top" % yaw)
		_check(not at.call(Vector3(0, 1, 0)) and not at.call(Vector3(-2.4, 1, 0)) and not at.call(Vector3(2.4, 4, 0)), "...and is open under it")
		arch.free()

	var container: StaticBody3D = body_of.call("container", 0.0, {})
	_check(container.get_child_count() == 1 and ((container.get_child(0) as CollisionShape3D).shape as BoxShape3D).size.is_equal_approx(Vector3(12, 3, 3)), "a big plain box is one box")
	container.free()
	_check(body_of.call("lib/fxbush_wide-bush", 0.0, {}) == null, "a wide planted patch is walked through")
	for id: String in ["lib/fxbaretreewide", "lib/fxbaretreetall"]:
		var tree: StaticBody3D = body_of.call(id, 0.0, {"collide": {"box": [9, 12, 9], "at": [20, 6, 0], "yaw": 0.0}})
		_check(tree != null and tree.get_child_count() == 1 and ((tree.get_child(0) as CollisionShape3D).shape as BoxShape3D).size.is_equal_approx(Vector3(0.8, 12, 0.8)), "%s collides as its trunk only" % id)
		if tree != null:
			tree.free()
	_test_tilted_props(world)
	world.manifest["props"] = before


func _solid_at(body: StaticBody3D, p: Vector3) -> bool:
	for node: Node in body.get_children():
		var cs := node as CollisionShape3D
		var half := (cs.shape as BoxShape3D).size * 0.5
		var q := (cs.transform.affine_inverse() * p).abs()
		if q.x <= half.x and q.y <= half.y and q.z <= half.z:
			return true
	return false


## A leaning slab's upright box is mostly air: it is cut into upright boxes that follow it, which is all a yaw-only record holds.
func _test_tilted_props(world: GSMapBspMesh) -> void:
	world.manifest["props"] = [{"stand_in": "slab", "at": [0, 0, 0], "yaw": 30.0, "tilt": [0.0, 40.0], "scale": 1.0, "solid": 6,
			"collide": {"box": [2.0, 1.44, 1.66], "at": [0, 0, 0], "yaw": 30.0}}]
	var slab := func(_id: String) -> PackedScene:
		var root := Node3D.new()
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(2, 0.2, 2)
		mi.mesh = bm
		root.add_child(mi)
		mi.owner = root
		var packed := PackedScene.new()
		packed.pack(root)
		root.free()
		return packed
	var cut := world.build_prop_collision(slab)
	var volume := 0.0
	var upright := true
	for cs: Node in cut.get_children():
		var shape := cs as CollisionShape3D
		var sz := (shape.shape as BoxShape3D).size
		volume += sz.x * sz.y * sz.z
		upright = upright and shape.transform.basis.y.is_equal_approx(Vector3.UP)
	_check(cut.get_child_count() >= 2 and cut.get_child_count() <= GSMapBspMesh.decompose_max_boxes, "a tilted slab is cut into a few boxes: %d" % cut.get_child_count())
	_check(volume < 0.6 * 2.0 * 1.44 * 1.66, "...which leave the air under it free: %.2f m3 of %.2f" % [volume, 2.0 * 1.44 * 1.66])
	_check(upright, "...every one upright, as a yaw-only box record needs")
	cut.free()
