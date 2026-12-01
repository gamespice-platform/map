extends Node3D

## [GSMapBoxWorld]: a box map built from its document. Same collision on a server and a client, boxes
## batched by material, tint and cell under stable names, props found by hit and by point, spawn rings,
## a game's hooks, and the sun shadow reach (document, then the game's cvar, then 60 m). Needs no
## gs-lighting or gs-props: without them the sky and toys are left out.
## Run: [code]godot --headless --path . res://examples/box_world_demo.tscn[/code]

const CHECKS := 25


## A game's extension: glass is see-through, and a doors line in the description.
class GameMap extends GSMapBoxWorld:
	var cleared := 0

	func _init() -> void:
		log_channel = "demo.map"

	func _is_transparent(mat: String) -> bool:
		return mat == "glass"

	func _describe_counts() -> PackedStringArray:
		return PackedStringArray(["doors      0"])

	func _on_clear() -> void:
		cleared += 1


## A prop catalogue: one crate, a box a metre each way, drawn as one box mesh.
class Catalogue extends RefCounted:
	var _mesh := BoxMesh.new()

	func has(id: StringName) -> bool:
		return id == &"crate"

	func size_of(_id: StringName) -> Vector3:
		return Vector3.ONE

	func shapes_of(_id: StringName) -> Array:
		var cube := BoxShape3D.new()
		cube.size = Vector3.ONE
		return [[cube, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.5, 0.0))]]

	func pieces_of(_id: StringName) -> Array:
		return []

	func entry(_id: StringName) -> Dictionary:
		return {"kit": "furniture"}

	func parts(_id: StringName) -> Array:
		return [[_mesh, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.5, 0.0))]]

	func instance(_id: StringName) -> Node3D:
		return Node3D.new()


class Profile extends RefCounted:
	var sun_shadow_distance := 45.0
	var sun_shadow_blur := 0.5


var _passed := 0
var _failed := 0
var _failures := PackedStringArray()


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		_failures.append(what)


func _doc() -> Dictionary:
	return {
		"id": "demo", "name": "Demo",
		"boxes": [
			{"at": [0, -0.5, 0], "size": [20, 1, 20], "mat": "floor", "tint": [1, 1, 1]},
			{"at": [5, 1, 0], "size": [1, 2, 4], "mat": "floor", "tint": [1, 1, 1], "yaw": 90},
			{"at": [30, 1, 0], "size": [1, 2, 4], "mat": "floor", "tint": [1, 1, 1]},
			{"at": [0, 0.01, 3], "size": [2, 0.02, 2], "mat": "paint", "tint": [1, 0, 0], "solid": false},
			{"at": [-3, 1, 0], "size": [0.1, 2, 3], "mat": "glass", "tint": [1, 1, 1]},
			{"at": [0, 3, 0], "size": [1, 1, 1], "mat": "floor", "tint": [1, 1, 1], "visible": false},
			{"at": [8, 1, 8], "size": [4, 0.2, 2], "mat": "ramp", "tint": [1, 1, 1], "turn": [1, 0, 0, 20]},
		],
		"props": [
			{"id": "crate", "at": [2, 0, 2], "yaw": 0},
			{"id": "crate", "at": [-2, 0, -2], "yaw": 45},
			{"id": "sofa", "at": [0, 0, 0]},
		],
		"lights": [{"at": [0, 3, 0], "range": 8, "energy": 1, "colour": [1, 1, 1]}],
		"environment": {"sun_pitch": -50, "sun_yaw": 30, "sun_energy": 1, "ambient_energy": 0.5,
			"sky_top": [0.3, 0.5, 0.9], "sky_horizon": [0.8, 0.8, 0.9], "sun_colour": [1, 1, 1], "ambient": [1, 1, 1]},
		"spawns": {"players": [{"at": [1, 0, 1], "yaw": 90}, {"at": [-1, 0, -1], "yaw": 0}]},
	}


func _shapes(map: GSMapBoxWorld) -> Array[CollisionShape3D]:
	var out: Array[CollisionShape3D] = []
	for n in map.get_node("Solid").find_children("*", "CollisionShape3D", true, false):
		out.append(n as CollisionShape3D)
	return out


## The sun's shadow reach and blur: static, so no gs-lighting is needed.
func _sun_checks() -> void:
	# The sun's shadow reach: the map, then the game's cvar (a profile's value), then 60 m.
	_check(is_equal_approx(GSMapBoxWorld.sun_shadow_distance({"sun_shadow_distance": 90.0}, Profile.new()), 90.0)
		and is_equal_approx(GSMapBoxWorld.sun_shadow_distance({}, Profile.new()), 45.0)
		and is_equal_approx(GSMapBoxWorld.sun_shadow_distance({}, null), GSMapBoxWorld.SUN_SHADOW_FALLBACK),
		"the sun shadow reach is the map's, else the cvar's, else 60 m")
	# The sun's shadow blur: the profile's (a game's _light_profile), else the box world's 1.5.
	_check(is_equal_approx(GSMapBoxWorld.sun_shadow_blur(Profile.new()), 0.5)
		and is_equal_approx(GSMapBoxWorld.sun_shadow_blur(null), GSMapBoxWorld.SUN_SHADOW_BLUR)
		and is_equal_approx(GSMapBoxWorld.SUN_SHADOW_BLUR, 1.5),
		"the sun shadow blur is the profile's, else 1.5")


func _run() -> void:
	var catalogue := Catalogue.new()

	# A server: collision only.
	var server := GameMap.new()
	server.catalogue = catalogue
	add_child(server)
	_check(server.build(_doc()).ok, "a server builds the map")
	var server_shapes := _shapes(server)
	_check(server_shapes.size() == 6, "every solid box is one shape (6, the paint has none): %d" % server_shapes.size())
	_check(server.get_node_or_null("Drawn") == null and server.get_node_or_null("Lighting") == null, "a server draws nothing")
	_check(str(server_shapes[0].get_meta(&"surface", "")) == "floor", "a shape says what it sounds like underfoot")
	var ramp: CollisionShape3D = server_shapes[server_shapes.size() - 1]
	_check(ramp.transform.basis.is_equal_approx(Basis(Vector3.RIGHT, deg_to_rad(20.0))), "a turned box is turned about its axis")
	_check(server.props.size() == 2 and server._missing == PackedStringArray(["sofa"]), "an unknown prop is left out and named")

	# A client: the same collision, drawn.
	var client := GameMap.new()
	client.catalogue = catalogue
	client.draw_world = true
	add_child(client)
	_check(client.build(_doc()).ok, "a client builds the map")
	var client_shapes := _shapes(client)
	var same := client_shapes.size() == server_shapes.size()
	for i in range(mini(client_shapes.size(), server_shapes.size())):
		same = same and client_shapes[i].transform.is_equal_approx(server_shapes[i].transform)
	_check(same, "a client collides exactly where the server does")
	var drawn := client.get_node("Drawn")
	var batches: Array[MeshInstance3D] = []
	for c in drawn.get_children():
		if c is MeshInstance3D and c.has_meta(GSMapBoxWorld.META_BOX_BATCH):
			batches.append(c as MeshInstance3D)
	# floor cell (0,0), floor cell (2,0), paint, glass, ramp: the hidden box is not drawn.
	_check(batches.size() == 5, "boxes fold by material, tint and cell into 5 batches: %d" % batches.size())
	var names := PackedStringArray()
	for b in batches:
		names.append(String(b.name))
	_check(names == PackedStringArray(["Boxes_0", "Boxes_1", "Boxes_2", "Boxes_3", "Boxes_4"]), "batches are named in build order: %s" % ", ".join(names))
	_check(batches[2].has_meta(&"gs_no_collision") and not batches[0].has_meta(&"gs_no_collision"), "only the painted batch opts out of the collision audit")
	_check(batches[3].cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and batches[0].cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "the game's glass casts no shadow")
	var props_drawn := drawn.get_node_or_null("Props_crate") as MultiMeshInstance3D
	_check(props_drawn != null and props_drawn.multimesh.instance_count == 2, "both crates are one MultiMesh")
	_check(client._drawn_at.size() == 2, "each prop knows where it is drawn")
	_check(drawn.get_children().any(func(n: Node) -> bool: return n is OmniLight3D), "the lamp is lit")

	# Asking.
	var seat0: Array = client.spawn("players", 0)
	var seat2: Array = client.spawn("players", 2)
	_check(seat0[0] == Vector3(1, 0, 1) and is_equal_approx(float(seat0[1]), 90.0), "seat 0 starts on the first spawn")
	_check(is_equal_approx((seat2[0] as Vector3).distance_to(Vector3(1, 0, 1)), 1.1), "seat 2 stands a ring of 1.1 m round the first spawn")
	_check(client.spawn("seekers", 0)[0] == Vector3(0, 1, 0) and is_equal_approx(client.kill_height(), -30.0), "no spawns start at the origin; kill height -30")
	_check(client.bounds().has_point(Vector3(30, 1, 0)) and client.bounds().has_point(Vector3(-9, 0, -9)), "the bounds hold every box")
	var crate_shape := (client.get_node("Furniture") as StaticBody3D).get_child(1) as CollisionShape3D
	_check(int(crate_shape.get_meta(GSMapBoxWorld.META_PROP, -1)) == 1, "a prop's shape carries its index")
	_check(client.prop_containing(Vector3(2, 0.5, 2)) == 0 and client.prop_containing(Vector3(0, 5, 0)) == -1, "a point on a crate finds it, one in the air nothing")
	_check(client.describe_lines()[2] == "doors      0" and client.describe_lines().size() == 5, "the game adds its own description lines")

	_sun_checks()

	client.clear()
	_check(client.get_child_count() == 0 and client.props.is_empty() and client.cleared == 2, "clear drops everything and tells the game")

	server.queue_free()
	client.queue_free()
	print("")
	print("%d passed, %d failed" % [_passed, _failed])
	for line in _failures:
		print("  FAIL  %s" % line)
	if _passed + _failed != CHECKS:
		print("ERROR: %d checks ran; %d expected." % [_passed + _failed, CHECKS])
		get_tree().quit(1)
		return
	get_tree().quit(1 if _failed > 0 else 0)
