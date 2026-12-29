extends "../suite_base.gd"

## The manifest-volume helpers and the Office and jail-glass sections of the volumes suite.

const OFFICE := "res://examples/io/office_io.doc.json"


## A manifest volume record for a box from [param lo] to [param hi] (metres).
func _vol(entity: int, kind: String, cls: String, lo: Vector3, hi: Vector3, extra: Dictionary = {}) -> Dictionary:
	var planes: Array = [[1, 0, 0, hi.x], [-1, 0, 0, -lo.x], [0, 1, 0, hi.y], [0, -1, 0, -lo.y], [0, 0, 1, hi.z], [0, 0, -1, -lo.z]]
	var r := {"entity": entity if entity >= 0 else null, "model": 1, "classname": cls, "kind": kind,
			"targetname": "", "spawnflags": 1, "disabled": false, "outputs": [], "brushes": [planes]}
	r.merge(extra, true)
	return r


func _body(id: int, pos: Vector3, kind: String = "player", name: String = "") -> Dictionary:
	return {"id": id, "body": "b%d" % id, "position": pos, "kind": kind, "name": name, "height": 1.8}


## Runs [param ticks] rounds of advance then step; [param bodies] is a Callable(tick) -> Array.
func _run_ticks(io: GSMapIO, vols: GSMapVolumes, ticks: int, bodies: Callable) -> void:
	for i in ticks:
		io.advance(1)
		vols.step(bodies.call(io.now))


func _office_world(doc: Dictionary) -> Array:
	var io := GSMapIO.new()
	io.rate = 60
	io.rng_seed = 1
	io.record_history = true
	_check(io.load_document(doc).ok, "the Office document loads")
	var ents := GSMapEntities.from_manifest({"volumes": [
		_vol(128, "hurt", "trigger_hurt", Vector3(4, 0, 0), Vector3(8, 4, 8), {"targetname": "Obstacle2_Hurt"}),
		_vol(130, "multiple", "trigger_multiple", Vector3(0, 0, 0), Vector3(8, 4, 8), {"targetname": "Obstacle2_trigger", "wait": 1.0}),
	]})
	return [io, GSMapVolumes.build(ents, io)]


func _test_office_timing(doc: Dictionary) -> void:
	_section("Office: the lava room's hurt timing from the map's own outputs (a player standing in it)")
	var w := _office_world(doc)
	var io: GSMapIO = w[0]
	var vols: GSMapVolumes = w[1]
	var hits: Array = []
	io.damage_fn = func(_b: Variant, amount: float, _kind: String, attacker: Variant) -> void:
		hits.append([io.now, amount, (attacker as GSMapEntity).targetname])
	io.start()
	var pos := [Vector3(2, 0, 4)]
	var provider := func(_t: int) -> Array: return [_body(1, pos[0], "player", "p1")]
	_run_ticks(io, vols, 1, provider)
	var t0 := io.now
	var hurt := io.find("Obstacle2_Hurt")[0] as GSMapEntity
	_check(t0 == 1 and not hurt.enabled and hits.is_empty(), "map start: the hurt volume is off and a player inside it is not hurt")
	var trig_hits := 0
	for h: Dictionary in io.history:
		if h["name"] == "Obstacle2_trigger" and h["key"] == "triggered":
			trig_hits += 1
	_check(trig_hits == 1, "the player standing in the trigger on tick 1 started the 3 s timer")
	_run_ticks(io, vols, 98, provider)
	pos[0] = Vector3(6, 0, 4)
	_run_ticks(io, vols, 80, provider)
	_check(hits.is_empty(), "walking into the hurt volume while it is off costs nothing (tick %d)" % io.now)
	_run_ticks(io, vols, 2, provider)
	_check(hits.size() == 1 and hits[0][0] == t0 + 180, "the hurt volume comes on 3 s after entry and hits at once: %s" % [hits])
	_check(hits.size() == 1 and hits[0][1] == 100.0 and hits[0][2] == "Obstacle2_Hurt", "200 a second at hurtrate 0.5 is 100, enough for a 100 hp player")
	_run_ticks(io, vols, 90, provider)
	var ticks: Array = hits.map(func(h: Array) -> int: return h[0])
	_check(ticks == [t0 + 180, t0 + 210, t0 + 240, t0 + 270], "and again every 0.5 s while he stays: %s" % [ticks])
	io.damage_fn = Callable()  # the lambda captures io: a cycle, reported as a leak at exit
	_done()


func _test_office_second_entry(doc: Dictionary) -> void:
	_section("Office: leaving is safe, the trigger re-arms at 6 s, and entering again undoes the hurt volume")
	var w := _office_world(doc)
	var io: GSMapIO = w[0]
	var vols: GSMapVolumes = w[1]
	var hits: Array = []
	io.damage_fn = func(_b: Variant, amount: float, _k: String, _a: Variant) -> void: hits.append([io.now, amount])
	io.start()
	var pos := [Vector3(2, 0, 4)]
	var provider := func(_t: int) -> Array: return [_body(1, pos[0], "player", "p1")]
	_run_ticks(io, vols, 99, provider)
	pos[0] = Vector3(6, 0, 4)
	_run_ticks(io, vols, 82, provider)
	_check(hits.size() == 1, "first hit at 3 s")
	pos[0] = Vector3(50, 0, 50)
	_run_ticks(io, vols, 90, provider)
	_check(hits.size() == 1 and io.now == 271, "he steps out at once: no more hits")
	var hurt := io.find("Obstacle2_Hurt")[0] as GSMapEntity
	var trig := io.find("Obstacle2_trigger")[0] as GSMapEntity
	_check(hurt.enabled and not trig.enabled, "the hurt volume stays on until the next entry; the trigger is still disarmed")
	_run_ticks(io, vols, 89, provider)
	_check(not trig.enabled, "one tick before 6 s still disarmed")
	_run_ticks(io, vols, 1, provider)
	_check(trig.enabled and io.now == 361, "armed again at 6 s (tick %d)" % io.now)
	pos[0] = Vector3(2, 0, 4)
	hits.clear()
	_run_ticks(io, vols, 1, provider)
	pos[0] = Vector3(6, 0, 4)
	_run_ticks(io, vols, 5, provider)
	_check(not hurt.enabled and hits.is_empty(), "entering again undoes the hurt volume before it can hit")
	var snap := io.snapshot()
	_check((snap["entities"][128] as Dictionary)["enabled"] == false, "a joiner's snapshot says it is off")
	io.damage_fn = Callable()  # the lambda captures io: a cycle, reported as a leak at exit
	_done()


func _test_jail_glass_cell() -> void:
	_section("jail glass: the cell is found by shape, seen solid from inside only")
	var dests := {
		"cell": {"at": [0, -40, 0]}, "cell_b": {"at": [2, -40, 1]}, "far_low": {"at": [200, -40, 0]},
		"top": {"at": [0, 20, 100]},
	}
	var vols: Array = []
	for i in 3:
		vols.append({"kind": "teleport", "target": "cell"})
	vols.append({"kind": "teleport", "target": "cell_b"})
	vols.append({"kind": "teleport", "target": "top"})
	vols.append({"kind": "teleport", "target": "top"})
	vols.append({"kind": "teleport", "target": "top"})
	var cell := GSMapOneWayGlass.cell_of({"destinations": dests, "volumes": vols})
	_check(not cell.is_empty(), "the low destination three pits aim at is the jail cell")
	var centre: Vector3 = cell["centre"]
	_check(centre.distance_to(Vector3(1, -39, 0.5)) < 0.01, "its centre averages the destinations within 5 m, a metre up: %s" % [centre])
	_check(GSMapOneWayGlass.sees_solid(centre + Vector3(2, 0, 0), centre, 6.0), "a camera inside the cell sees the glass solid")
	_check(not GSMapOneWayGlass.sees_solid(centre + Vector3(20, 0, 0), centre, 6.0), "a camera outside sees through it")
	var ramp := GSMapOneWayGlass.cell_of({"destinations": {"a": {"at": [0, 0, 0]}, "t": {"at": [0, 5, 0]}}, "volumes": vols.slice(0, 3).map(func(v): return {"kind": "teleport", "target": "a"}) + [{"kind": "teleport", "target": "t"}]})
	_check(ramp.is_empty(), "a destination less than 10 m under the top is a ramp, not a cell")
	_check(GSMapOneWayGlass.cell_of({}).is_empty(), "a manifest without teleports has no cell")
	var m := GSMapOneWayGlass.material(&"glass", [0.5, 0.6, 0.7, 0.4], centre, 6.0)
	_check(m != null and m.get_shader_parameter("cell_centre") == centre, "the glass material carries the cell centre")
	_check(m.get_shader_parameter("cell_radius") == 6.0, "and the radius")
	_done()


func _test_jail_glass_rays() -> void:
	_section("jail glass: rays from inside are stopped, from outside pass, per cvar")
	var layer := 1 << 9
	var body := StaticBody3D.new()
	body.collision_layer = layer
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.2, 4, 8)
	shape.shape = box
	body.add_child(shape)
	body.position = Vector3(4, 0, 0)
	add_child(body)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := body.get_world_3d().direct_space_state
	var sight := GSMapGlassSight.new(Vector3.ZERO, 3.0, layer)
	var inside := Vector3(0, 0, 0)
	var outside := Vector3(10, 0, 0)
	_check(sight.blocks(space, inside, outside), "a ray from inside the cell is stopped by the glass")
	_check(not sight.blocks(space, outside, inside), "the same line from outside passes")
	_check(not sight.blocks(space, inside, Vector3(2, 0, 0)), "inside, a ray that stops short of the glass is clear")
	_check(not sight.blocks(space, Vector3(20, 0, 0), Vector3(30, 0, 0)), "outside to outside is clear")
	var los := sight.sight_fn(func() -> PhysicsDirectSpaceState3D: return space, func(_a: Vector3, _b: Vector3) -> bool: return true)
	_check(not los.call(inside, outside), "a bot inside cannot see out")
	_check(los.call(outside, inside), "a bot outside sees in")
	_check(sight.shot_mask(inside, 1) == (1 | layer), "a shot from inside counts the glass layer")
	_check(sight.shot_mask(outside, 1 | layer) == 1, "a shot from outside never does")
	var shared := GSMapGlassSight.new(Vector3.ZERO, 3.0, 1)
	shared.world_mask = 1
	_check(shared.shot_mask(outside, 1) == 1, "a glass bit shared with the world is never stripped from an outside shot")
	_check(shared.problem() != "" and sight.problem() == "", "a shared glass layer is reported, an own one is not")
	var q := PhysicsRayQueryParameters3D.create(inside, outside, sight.shot_mask(inside, 1))
	_check(not space.intersect_ray(q).is_empty(), "the masked ray from inside hits the glass")
	q = PhysicsRayQueryParameters3D.create(outside, inside, sight.shot_mask(outside, 1))
	_check(space.intersect_ray(q).is_empty(), "the masked ray from outside passes through to the inside")
	sight.set_cvar("sv_glass_block_sight", "0")
	_check(los.call(inside, outside), "sv_glass_block_sight 0 lets the bot see out")
	_check(sight.shot_mask(inside, 1) == (1 | layer), "and leaves shots blocked")
	sight.set_cvar("sv_glass_block_shots", "0")
	_check(sight.shot_mask(inside, 1) == 1, "sv_glass_block_shots 0 lets a shot out")
	_check(not sight.set_cvar("sv_other", "1"), "a foreign cvar name is refused")
	_check(sight.cvar_specs().size() == 2, "two cvars are offered")
	_check(not GSMapGlassSight.new(Vector3.ZERO, 3.0, 0).blocks(space, inside, outside), "with no glass layer nothing blocks")
	body.free()
	_done()


func _world(records: Array, vols: Array, rate: int = 60) -> Array:
	var io := GSMapIO.new()
	io.rate = rate
	io.record_history = true
	var r := io.load_records(records)
	_check(r.ok, "records load")
	var ents := GSMapEntities.from_manifest({"volumes": vols})
	return [io, GSMapVolumes.build(ents, io)]


## Bodies walking through a row of hurt volumes: each volume on the way hurts its walker for its own amount.
func _test_native_touched() -> void:
	_section("walkers are hurt by exactly the volumes they walk through")
	var records: Array = []
	var boxes: Array = []
	for i in 12:
		records.append(_rec(i, "trigger_hurt", "h%d" % i, [["damage", str(10 + i)], ["damagetype", "1"]]))
		var at := Vector3(6.0 * i, 0.0, 3.0 * (i % 3))
		boxes.append(_vol(i, "hurt", "trigger_hurt", at, at + Vector3(4, 3, 4), {"targetname": "h%d" % i}))
	var w := _world(records, boxes)
	var io: GSMapIO = w[0]
	var vols: GSMapVolumes = w[1]
	var hits: Array = []
	io.damage_fn = func(body: Variant, _amount: float, _kind: String, attacker: Variant) -> void:
		var hurt := attacker as GSMapEntity
		var x := 0.3 * io.now if body == "b1" else 70.0 - 0.3 * io.now
		var at := 6.0 * hurt.key_float("damage", 0.0) - 60.0
		# Half a metre and one tick of slack around the volume for the body's own width.
		hits.append([body, hurt.targetname, x > at - 1.0 and x < at + 5.0])
	var provider := func(t: int) -> Array:
		return [_body(1, Vector3(0.3 * t, 0, 1)), _body(2, Vector3(70.0 - 0.3 * t, 0, 4)), _body(3, Vector3(20, 40, 0))]
	_run_ticks(io, vols, 240, provider)
	io.damage_fn = Callable()
	_check(vols._native != null, "gs-sim answers who touches which volume")
	_check(hits.size() > 10, "the walkers are hurt on the way: %d hits" % hits.size())
	_check(hits.all(func(h: Array) -> bool: return h[2]), "every hit is from a volume the walker stood in")
	_check(hits.all(func(h: Array) -> bool: return h[0] != "b3"), "the body far above is never hurt")
	_done()


## Four doors, two of them sent on their way, with one body in the way, one riding and one far off.
func _test_native_movers() -> void:
	_section("gs-sim pushes, carries and shows the movers where their own pose has them")
	var records: Array = []
	for i in 4:
		records.append(_rec(i, "func_door", "slab%d" % i, []))
	var w := _world(records, [])
	var io: GSMapIO = w[0]
	var vols: GSMapVolumes = w[1]
	var movers: Array = []
	var nodes: Array[Node3D] = []
	for i in 4:
		var x := 10.0 * i
		movers.append(GSMapMover.from_record({"entity": i, "model": 1, "kind": "slide", "classname": "func_door",
				"targetname": "slab%d" % i, "direction": [1, 0, 0], "distance": 2.0, "travel_time": 2.0, "wait": 1.0,
				"origin": [x, 0, 0], "mins": [x - 1.0, 0, -1], "maxs": [x + 1.0, 2, 1], "solid": true}))
	io.bind_movers(movers)
	for i in 4:
		var n := Node3D.new()
		nodes.append(n)
		(io.find("slab%d" % i)[0] as GSMapMoverNode).node = n
	var log: Array = []
	io.move_fn = func(body: Variant, motion: Variant) -> void: log.append([io.now, body, motion])
	io.start()
	io.send("slab0", "Open")
	io.send("slab2", "Open")
	var bodies := [_body(1, Vector3(1.5, 0, 0)), _body(2, Vector3(20, 2.0, 0)), _body(3, Vector3(90, 0, 0))]
	var astray := 0
	var opened := false
	for i in 400:
		_run_ticks(io, vols, 1, func(_t: int) -> Array: return bodies)
		for k in 4:
			var pose := (io.find("slab%d" % k)[0] as GSMapMoverNode).pose_delta(io.now, io.rate)
			opened = opened or pose.origin.x > 1.9
			if not nodes[k].transform.is_equal_approx(pose):
				astray += 1
	io.move_fn = Callable()
	for n in nodes:
		n.free()
	_check(vols._mover_push != null, "gs-sim answers for the movers")
	_check(log.size() > 10 and log.all(func(e: Array) -> bool: return e[1] != "b3"), "the near bodies were moved, never the far one: %d moves" % log.size())
	_check(opened and astray == 0, "a door opened and every model stood at its pose each tick: %d astray" % astray)
	_done()


func _test_box_cache() -> void:
	_section("ladder boxes are gathered again only when a volume turns on or off")
	var lo := Vector3.ZERO
	var w := _world([_rec(0, "func_ladder", "lad", [])], [
		_vol(0, "ladder", "func_ladder", lo, lo + Vector3.ONE, {"targetname": "lad"}),
		_vol(-1, "ladder", "func_ladder", lo + Vector3(5, 0, 0), lo + Vector3(6, 1, 1))])
	var vols: GSMapVolumes = w[1]
	var first := vols.ladder_boxes()
	_check(first.size() == 2 and is_same(first, vols.ladder_boxes()), "two ladders, one list")
	(w[0] as GSMapIO).find("lad")[0].enabled = false
	_check(vols.ladder_boxes().size() == 1 and first.size() == 2, "one off: another list, the old one untouched")
	(w[0] as GSMapIO).find("lad")[0].enabled = true
	_check(vols.ladder_boxes() == first and vols.water_boxes().is_empty(), "on again: both, and no water")
	_done()


## The model is two slabs with a gap; the body stands in the gap, inside the box of the whole.
func _test_hollow_mover(rec: Dictionary) -> void:
	for between: bool in [true, false]:
		var w := _world([_rec(0, "func_door", "slab", [["dmg", "10"]])], [], 20)
		var io: GSMapIO = w[0]
		var wide := rec.duplicate()
		wide["mins"] = [-2.2, 0.0, -1.0]
		wide["maxs"] = [2.2, 3.0, 1.0]
		io.bind_movers([GSMapMover.from_record(wide)])
		var model := Node3D.new()
		var body := AnimatableBody3D.new()
		model.add_child(body)
		for x: float in ([-2.1, 2.1] if between else [0.0]):
			var cs := CollisionShape3D.new()
			var hull := ConvexPolygonShape3D.new()
			var pts := PackedVector3Array()
			for k in 8:
				pts.append(Vector3(x + (0.1 if k & 1 else -0.1), 3.0 if k & 2 else 0.0, 1.0 if k & 4 else -1.0))
			hull.points = pts
			cs.shape = hull
			body.add_child(cs)
		add_child(model)
		var slab := io.entity_of(0) as GSMapMoverNode
		slab.bind_node(model)
		var hurt: Array = []
		io.damage_fn = func(_b: Variant, amount: float, _k: String, _a: Variant) -> void: hurt.append(amount)
		io.start()
		io.send("slab", "Open")
		_run_ticks(io, w[1], 8, func(_t: int) -> Array: return [_body(1, Vector3.ZERO)])
		if between:
			_check(hurt.is_empty() and slab._to == 1.0, "a body between the parts of a hollow mover does not block it: %s" % [hurt])
		else:
			_check(not hurt.is_empty() and slab._to == 0.0, "and one inside a part does: %s" % [hurt])
		io.damage_fn = Callable()
		model.queue_free()


func _test_body_box() -> void:
	_section("a body touches with its sides: a trigger that ends 0.27 m before a shut door catches who stands at the door")
	var w := _world([_rec(0, "trigger_multiple", "lift", [["wait", "0"]])],
			[_vol(0, "multiple", "trigger_multiple", Vector3(0, 0, 0), Vector3(4, 3, 1), {"targetname": "lift"})])
	var io: GSMapIO = w[0]
	var vols: GSMapVolumes = w[1]
	var node := vols.nodes[0]
	var at := func(z: float, r: float) -> bool:
		var b := _body(1, Vector3(2, 0, z))
		if r > 0.0:
			b["radius"] = r
		vols.step([b])
		return node.inside.has(1) and node._touches(b)
	_check(at.call(1.3, 0.0), "0.3 m beside the trigger is in it at the default 0.4 m")
	_check(not at.call(1.5, 0.0) and not node._touches(_body(1, Vector3(2, 0, 1.5))), "0.5 m beside it is not")
	_check(at.call(1.5, 0.6), "and is with a radius of 0.6 m")
	_check(not at.call(1.3, 0.2), "a thin body 0.3 m beside it is not")
	io.settle()
	_done()


func _test_disable_while_inside() -> void:
	_section("disabled or killed with somebody inside: a disabled trigger still sends the end touch")
	var w := _world([
		_rec(0, "trigger_multiple", "near", [["wait", "1"]], [["OnStartTouchAll", "door", "Add", "1"], ["OnEndTouch", "e", "Add", "1"],
				["OnEndTouchAll", "door", "Subtract", "1"]]),
		_rec(1, "trigger_hurt", "lava", [["damage", "20"]], [["OnEndTouch", "h", "Add", "1"]]),
		_rec(2, "trigger_gravity", "low", [["gravity", "0.5"]], [["OnEndTouch", "g", "Add", "1"]]),
		_rec(3, "trigger_multiple", "selfoff", [["wait", "1"]], [["OnTrigger", "selfoff", "Disable", ""], ["OnEndTouchAll", "s", "Add", "1"]]),
		_rec(4, "trigger_multiple", "doomed", [["wait", "1"]], [["OnEndTouch", "k", "Add", "1"], ["OnEndTouchAll", "k", "Add", "1"]]),
		_rec(5, "math_counter", "door"), _rec(6, "math_counter", "e"), _rec(7, "math_counter", "h"),
		_rec(8, "math_counter", "g"), _rec(9, "math_counter", "s"), _rec(10, "math_counter", "k"),
	], [
		_vol(0, "multiple", "trigger_multiple", Vector3(0, 0, 0), Vector3(2, 2, 2), {"wait": 1.0}),
		_vol(1, "hurt", "trigger_hurt", Vector3(10, 0, 0), Vector3(12, 2, 2)),
		_vol(2, "gravity", "trigger_gravity", Vector3(20, 0, 0), Vector3(22, 2, 2), {"gravity": 0.5}),
		_vol(3, "multiple", "trigger_multiple", Vector3(30, 0, 0), Vector3(32, 2, 2), {"wait": 1.0}),
		_vol(4, "multiple", "trigger_multiple", Vector3(40, 0, 0), Vector3(42, 2, 2), {"wait": 1.0}),
	])
	var io: GSMapIO = w[0]
	var vols: GSMapVolumes = w[1]
	var cv := func(n: String) -> float: return (io.find(n)[0] as GSMapCounter).value
	var hits := [0]
	io.damage_fn = func(_b: Variant, _a: float, _k: String, _s: Variant) -> void: hits[0] += 1
	var scales: Array[float] = []
	io.event_fn = func(kind: String, info: Dictionary) -> void:
		if kind == "gravity":
			scales.append(float(info["scale"]))
	var still := [_body(1, Vector3(1, 0, 1)), _body(2, Vector3(1.5, 0, 1.5)), _body(3, Vector3(11, 0, 1)),
			_body(4, Vector3(21, 0, 1)), _body(5, Vector3(31, 0, 1)), _body(6, Vector3(41, 0, 1))]
	var provider := func(_t: int) -> Array: return still
	_run_ticks(io, vols, 5, provider)
	_check(cv.call("door") == 1.0 and cv.call("e") == 0.0, "two bodies in the trigger hold its door open")
	_check(cv.call("s") == 1.0, "a trigger its own OnTrigger disabled still ends the touch, once")
	io.send("near", "Disable")
	io.send("near", "Enable")
	_run_ticks(io, vols, 5, provider)
	_check(cv.call("door") == 1.0 and cv.call("e") == 0.0, "off and on between two steps ends no touch")
	io.send("lava", "Disable")
	io.send("lava", "Enable")
	var before: int = hits[0]
	_run_ticks(io, vols, 60, provider)
	_check(hits[0] > before and cv.call("h") == 0.0, "and a hurt volume switched off and on goes on hurting")
	for n: String in ["near", "lava", "low"]:
		io.send(n, "Disable")
	io.send("doomed", "Kill")
	_run_ticks(io, vols, 2, provider)
	_check(cv.call("e") == 2.0, "disabled with two inside: OnEndTouch for each")
	_check(cv.call("door") == 0.0, "and one OnEndTouchAll, which shuts the door")
	_check(cv.call("h") == 1.0 and cv.call("g") == 1.0, "a hurt and a gravity volume end their touch too")
	_check(scales == ([0.5, 1.0] as Array[float]), "and the body gets its gravity back")
	_check(cv.call("k") == 0.0, "a killed trigger sends nothing")
	before = hits[0]
	_run_ticks(io, vols, 60, provider)
	_check(cv.call("e") == 2.0 and cv.call("door") == 0.0 and hits[0] == before, "nothing repeats while it stays off, and nobody is hurt")
	io.send("near", "Enable")
	_run_ticks(io, vols, 2, provider)
	_check(cv.call("door") == 1.0, "enabled again with them inside is a new entry")
	io.damage_fn = Callable()
	io.event_fn = Callable()
	_done()
