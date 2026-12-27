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
