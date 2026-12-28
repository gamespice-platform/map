extends "tests_physics_props.gd"


## A prop parented to a door (its record's [code]follows[/code]) is drawn by the world that moves the door, and moves with it.
func _test_followers() -> void:
	_section("a door's panel rides the door")
	var src := {"format": "gs-bsp-source", "version": 1, "entities": [
		{"index": 4, "classname": "func_door", "targetname": "gate", "parentname": "", "outputs": [],
				"pairs": [["model", "*1"], ["speed", "100"], ["wait", "-1"], ["movedir", "-90 0 0"]]}]}
	var options := {"doc": src, "environment": false, "draw": true, "props": false, "sounds": false, "collision": false}
	var at := Vector3(4.8768, 0.3048 + 2.1 / 2.0, -4.8768)  # a stand-in box turns about its middle
	var world := _follower_world(options, true)
	_check(world.followers.size() == 1, "the panel of a mover is built, the one of an entity that is none is not: %d" % world.followers.size())
	if world.followers.size() != 1:
		world.free()
		_done()
		return
	var panel := world.followers[0]
	var door := panel.get_parent() as Node3D
	_check(int(door.get_meta(&"model", -1)) == 1, "it hangs under the door's own model")
	var shut := door.transform * panel.transform
	_check(shut.origin.distance_to(at) < 0.01, "where the map put it: %s" % shut.origin)
	var before := door.position
	world.io.send("gate", "Open")
	for _i: int in 200:
		world.io.advance(1)
	var moved := door.position - before
	_check(moved.length() > 1.0, "the door opened: %s" % moved)
	_check((door.transform * panel.transform).origin.distance_to(at + moved) < 0.01, "and took its panel along")
	_check(world.mesh.kept_props().size() == 1, "nothing else draws the panel a second time: %d" % world.mesh.kept_props().size())
	world.free()
	var late_options := options.duplicate()
	late_options["defer_draw"] = true
	var late := _follower_world(late_options, true)
	var early := late.followers.size()
	late.draw_deferred()
	_check(early == 0 and late.followers.size() == 1 and (late.followers[0].get_parent() as Node3D).has_meta(&"model"), "a deferred draw hangs it with the meshes")
	late.free()
	var server_options := options.duplicate()
	server_options["draw"] = false
	var server := _follower_world(server_options, true)
	_check(server.followers.is_empty(), "a server builds none")
	server.free()
	var other := _follower_world(options, false)
	_check(other.followers.is_empty() and other.mesh.kept_props().size() == 2, "a game that did not ask keeps them all with the static props")
	other.free()
	_done()


func _follower_world(options: Dictionary, carried: bool) -> GSMapWorld:
	var mesh: GSMapBspMesh = GSMapBspMesh.load_prefix(DEFERRED_FIXTURE).value
	mesh.manifest["props"] = [
		{"model": "models/door.mdl", "stand_in": "none", "at": [4.8768, 0.3048, -4.8768], "yaw": 90.0, "size": [1.2, 2.1, 0.1], "follows": 4},
		{"model": "models/door.mdl", "stand_in": "none", "at": [9.0, 0.0, 0.0], "yaw": 0.0, "size": [1.2, 2.1, 0.1], "follows": 999}]
	var own := options.duplicate()
	if carried:
		own["followers"] = true
	return GSMapWorld.build(mesh, {}, own).value as GSMapWorld
