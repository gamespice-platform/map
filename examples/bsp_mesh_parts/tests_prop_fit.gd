extends "tests_toggle.gd"

## The prop placement section of the bsp mesh suite: a stand-in fitted to the original model's measured box
## ([GSMapPropFit]): turned to its sides, scaled to fit inside it, its bottom on the original's bottom.


func _test_prop_fit() -> void:
	_section("a stand-in is turned, scaled and seated to the original's measured box")
	var w := GSMapBspMesh.new()
	var cache := {}
	var longest_of := {}
	# A 2 x 1 x 0.5 m block, its bottom on its origin, long along its own x.
	var template := Node3D.new()
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2.0, 1.0, 0.5)
	mi.mesh = bm
	mi.position = Vector3(0.0, 0.5, 0.0)
	template.add_child(mi)
	var scene_for := func(_id: String) -> Node3D: return template

	# The record's facing draws it long along z; the original is long along x, so the quarter turn wins.
	var cross := {"stand_in": "t/block", "at": [5.0, 2.0, -3.0], "yaw": 0.0, "size": 2.0,
			"bounds": {"box": [2.0, 1.0, 0.5], "at": [5.0, 2.5, -3.0], "yaw": 0.0}}
	var n := w._place_prop(cross, scene_for, cache, longest_of)
	var m := GSMapPropFit.misfit(n, cross["bounds"])
	var ratio: Vector3 = m["ratio"]
	_check(ratio.is_equal_approx(Vector3.ONE), "a crosswise stand-in is turned to the original's sides (%s)" % ratio)
	_check(absf(float(m["bottom"])) < 0.001, "its bottom sits on the original's bottom (%.3f)" % float(m["bottom"]))
	_check(float(m["across"]) < 0.001, "its middle is the original's middle (%.3f)" % float(m["across"]))
	n.free()

	# Bigger than the stand-in by 2, 3 and 2: scaled by 2, never past the original on any side.
	var big := {"stand_in": "t/block", "at": [0.0, 0.0, 0.0], "yaw": 30.0,
			"collide": {"box": [4.0, 3.0, 1.0], "at": [1.0, 1.5, 1.0], "yaw": 30.0}}
	n = w._place_prop(big, scene_for, cache, longest_of)
	m = GSMapPropFit.misfit(n, big["collide"])
	ratio = m["ratio"]
	_check(is_equal_approx(n.scale.x, 2.0) and n.scale.is_equal_approx(Vector3.ONE * 2.0), "scaled uniformly to fit inside (%s)" % n.scale)
	_check(maxf(maxf(ratio.x, ratio.y), ratio.z) <= 1.001, "no side is drawn bigger than the original's (%s)" % ratio)
	_check(absf(float(m["bottom"])) < 0.001 and float(m["across"]) < 0.001, "seated on a turned box's bottom and middle")
	n.free()

	# A sign: the original's 5 cm depth decides neither the turn nor the scale.
	var plate := {"stand_in": "t/block", "at": [0.0, 0.0, 0.0], "yaw": 90.0,
			"bounds": {"box": [0.05, 1.0, 2.0], "at": [0.0, 0.5, 0.0], "yaw": 0.0}}
	n = w._place_prop(plate, scene_for, cache, longest_of)
	m = GSMapPropFit.misfit(n, plate["bounds"])
	ratio = m["ratio"]
	_check(n.scale.is_equal_approx(Vector3.ONE) and is_equal_approx(ratio.y, 1.0) and is_equal_approx(ratio.z, 1.0),
			"a thin side is left out of the fit (scale %s, ratio %s)" % [n.scale, ratio])
	n.free()

	# A 3D-sky copy (bounds not moved with it) and a block keep the longest-side fit at the record's point.
	var sky := {"stand_in": "t/block", "at": [1.0, 2.0, 3.0], "yaw": 0.0, "size": 1.0, "sky3d": true,
			"bounds": {"box": [9.0, 9.0, 9.0], "at": [50.0, 50.0, 50.0], "yaw": 0.0}}
	n = w._place_prop(sky, scene_for, cache, longest_of)
	_check(GSMapPropFit.source_box(sky).is_empty() and n.scale.is_equal_approx(Vector3.ONE * 0.5) \
			and n.position.is_equal_approx(Vector3(1.0, 2.0, 3.0)), "a 3D-sky prop keeps its point and longest-side size")
	n.free()
	_check(GSMapPropFit.source_box({"box": [1, 1, 1], "bounds": {"box": [1, 1, 1], "at": [0, 0, 0]}}).is_empty(),
			"a block record is not fitted")
	_check(GSMapPropFit.source_box({"bounds": {"box": [1, 0, 1], "at": [0, 0, 0]}}).is_empty(), "nor is a flat box")
	template.free()
	_done()
