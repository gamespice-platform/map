extends "io_world_base.gd"

## Bomb targets, and the shots of a game's own guns reaching the map: planted and defused by the right side, a shot-only button, panes the game built.

const CHECKS := 44
const SECTIONS := 4


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	print("gs-map bomb targets and shot bodies")
	if _without_sim():
		return
	_test_bomb_target()
	_test_shot_bodies()
	await _test_bomb_use()
	_test_hung()
	print("")
	print("%d passed, %d failed" % [_passed, _failed])
	for line in _failures:
		print("  FAIL  %s" % line)
	print("%d of %d sections ran to their last line" % [_completed, _entered])
	if _entered != SECTIONS or _completed != _entered:
		print("ERROR: %d sections entered and %d completed, %d expected." % [_entered, _completed, SECTIONS])
		get_tree().quit(1)
		return
	if _passed + _failed != CHECKS:
		print("ERROR: %d checks ran, %d expected. A section aborted part-way." % [_passed + _failed, CHECKS])
		get_tree().quit(1)
		return
	get_tree().quit(1 if _failed > 0 else 0)


func _test_bomb_target() -> void:
	_section("dod_bomb_target: plant, defuse, fuse, blast, one use a round")
	var io := _io([
		_rec(0, "dod_bomb_target", "bomb", [["bombing_team", "2"], ["origin", "0 0 0"], ["target_control_point", "cp"],
				["add_timer_seconds", "60"]], [["OnBombPlanted", "c", "Add", "1"], ["OnBombDisarmed", "c", "Add", "10"],
				["OnBombExploded", "c", "Add", "100"]]),
		_rec(1, "math_counter", "c", [["max", "1000"]]),
		_rec(2, "team_control_point", "cp", []),
		_rec(3, "dod_bomb_target", "off", [["StartDisabled", "1"]]),
	])
	var told: Array = []
	io.event_fn = func(kind: String, data: Dictionary) -> void: told.append([kind, data])
	# Presses as the use key does, for the side the user number stands for.
	var press := func(side: int) -> void:
		io.user_team = side
		var _r := io.use(0, side)
		io.user_team = 0
	io.start()
	var bomb := io.entity_of(0) as GSMapBombTarget
	var count := io.entity_of(1) as GSMapCounter
	_check(bomb.use_state_for(3) == &"" and bomb.use_state_for(2) == &"plant", "only the bombing side is offered the plant")
	press.call(3)
	_check(not bomb.armed and count.value == 0.0, "the defenders cannot plant")
	press.call(2)
	_check(bomb.armed and count.value == 1.0 and not told.is_empty() and told[-1][0] == "bomb_planted",
			"the bombing side plants: OnBombPlanted and the event")
	_check(bomb.use_state_for(2) == &"" and bomb.use_state_for(3) == &"defuse", "a set charge is the other side's to take off")
	press.call(3)
	_check(not bomb.armed and count.value == 11.0 and told[-1][0] == "bomb_defused", "the defenders take it off: OnBombDisarmed")
	io.advance(io.ticks_for(GSMapBombTarget.FUSE * 0.5))
	press.call(2)
	io.advance(io.ticks_for(GSMapBombTarget.FUSE * 0.75))
	_check(bomb.armed and count.value == 12.0, "the first charge's cut fuse does not set off the second")
	io.advance(io.ticks_for(GSMapBombTarget.FUSE * 0.5))
	_check(bomb.spent and not bomb.armed and count.value == 112.0 and io.area_damage.size() == 1,
			"the fuse runs out: OnBombExploded and one blast")
	var data: Dictionary = told[-1][1]
	_check(told[-1][0] == "bomb_exploded" and data["point"] == 2 and data["add_seconds"] == 60.0 and data["team"] == 2,
			"the game hears which control point it wins and the seconds it adds")
	_check(bomb.use_state() == &"" and (io.entity_of(3) as GSMapBombTarget).use_state() == &"", "a spent or disabled target takes no charge")
	bomb.reset_round(io)
	_check(bomb.use_state() == &"plant", "a new round has it back")
	_done()


func _test_shot_bodies() -> void:
	_section("a shot-only button's own body and the panes a game built pass their hits to the map")
	var w := GSMapWorld.new()
	add_child(w)
	w.io = _io([
		_rec(0, "func_button", "btn", [["spawnflags", "512"], ["model", "*6"]], [["OnPressed", "c", "Add", "1"]]),
		_rec(1, "math_counter", "c", [["max", "100"]]),
		_rec(2, "func_door", "quiet", [["model", "*7"]]),
		_rec(3, "func_breakable", "pane", [["health", "20"], ["model", "*5"]], [["OnBreak", "c", "Add", "10"]]),
		_rec(4, "func_breakable", "scripted", [["health", "20"], ["model", "*8"], ["spawnflags", "1"]]),
	])
	w.io.bind_movers([_door_rec(2, "slide"), GSMapMover.from_record({"entity": 0, "model": 6, "kind": "button",
			"classname": "func_button", "distance": 0.0, "direction": [1, 0, 0], "wait": 1.0, "targetname": "btn"})])
	w.io.start()
	var ears := w._build_mover_body(6) as GSMapShotBody
	var plain := w._build_mover_body(7)
	var count := w.io.entity_of(1) as GSMapCounter
	_check(ears != null and not plain is GSMapShotBody, "only a mover that listens for bullets gets the listening body")
	_check(ears != null and ears.shot(5.0, Vector3.ZERO, Vector3.FORWARD, 7) and count.value == 1.0, "a hit on it presses the button")
	_check(ears != null and not ears.is_broken(), "the round stops there")
	var panes: Array[GSMapGlass] = []
	for model: int in [5, 8, 99]:
		var p := GSMapGlass.new()
		p.model = model
		p.health = 1.0
		p.shard_count = 0
		p.collision_layer = 1
		add_child(p)
		panes.append(p)
	var got: Array = []
	panes[0].broken.connect(func(at: Vector3, _by: StringName) -> void: got.append(at))
	_check(w.bind_panes(panes) == 2, "two of three panes have an entity")
	var pane := panes[0]
	_check(not pane.shot(5.0, Vector3.ONE, Vector3.FORWARD, 7) and not pane.is_broken(), "the entity's health counts, not the pane's")
	_check(pane.shot(50.0, Vector3.ONE, Vector3.FORWARD, 7) and pane.is_broken() and count.value == 11.0, "enough breaks it: OnBreak ran")
	_check(got == [Vector3.ONE], "it bursts once, where the hit landed")
	var scripted := panes[1]
	_check(not scripted.shot(500.0, Vector3.ONE, Vector3.FORWARD, 7) and not scripted.is_broken(), "a trigger-only one shrugs a shot off")
	w.io.entity_of(4).accept(w.io, "Break", "", null, null)
	_check(scripted.is_broken(), "the map's own Break does break it")
	(w.io.entity_of(3) as GSMapBreakable).reset_round(w.io)
	_check(not pane.is_broken(), "a new round has the pane back")
	_check(panes[2].shot(5.0, Vector3.ONE, Vector3.FORWARD, 7), "a pane with no entity still breaks by itself")
	for p: Node in panes:
		p.queue_free()
	w.queue_free()
	_done()


func _test_bomb_use() -> void:
	_section("the use key finds a bomb target in the world")
	var w := GSMapWorld.new()
	add_child(w)
	w.io = _io([_rec(0, "dod_bomb_target", "bomb", [["bombing_team", "2"], ["origin", "0 0 0"]])])
	w.visual = Node3D.new()
	w.add_child(w.visual)
	w.io.start()
	w._build_targets(true)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := w.get_world_3d().direct_space_state
	var use := GSMapUse.new(w)
	var from := Vector3(0, 0, 1.5)
	_check(use.aim(space, from, Vector3.FORWARD, [], 3).is_empty(), "no prompt for the defenders")
	var info := use.aim(space, from, Vector3.FORWARD, [], 2)
	_check(info.get("label", "") == "Hold to plant the charge", "the bombing side is asked to plant")
	_check(not use.press(space, from, Vector3.FORWARD, 3, null, [], 3).ok, "a defender's press does nothing")
	var target := w.io.entity_of(0) as GSMapBombTarget
	_check(use.press(space, from, Vector3.FORWARD, 2, null, [], 2).ok and not target.armed, "a press only begins it")
	w.io.advance(w.io.ticks_for(1.0))
	use.release(2)
	w.io.advance(w.io.ticks_for(3.0))
	_check(not target.armed, "a key let go of early plants nothing")
	use.hold_fn = func(_user: Variant, _e: GSMapEntity) -> bool: return false
	var _far := use.press_entity(0, 2, null, Vector3.ZERO, 2)
	w.io.advance(w.io.ticks_for(3.0))
	_check(not target.armed, "nor does one who died or walked off")
	use.hold_fn = Callable()
	var _held := use.press_entity(0, 2, null, Vector3.ZERO, 2)
	w.io.advance(w.io.ticks_for(1.9))
	_check(not target.armed, "not before its two seconds")
	w.io.advance(w.io.ticks_for(0.2))
	_check(target.armed, "held for two seconds it plants")
	_check(use.aim(space, from, Vector3.FORWARD, [], 3).get("state", &"") == &"defuse", "then the defenders are asked to defuse")
	var _off := use.press_entity(0, 3, null, Vector3.ZERO, 3)
	w.io.advance(w.io.ticks_for(2.5))
	_check(target.armed, "taking it off is slower")
	w.io.advance(w.io.ticks_for(0.6))
	_check(not target.armed, "three seconds take it off")
	var _on := use.set_cvar("sv_bomb_plant_time", "0")
	_check(use.press_entity(0, 2, null, Vector3.ZERO, 2).ok and target.armed, "with 0 seconds one press plants")
	w.queue_free()
	_done()


## A mover's parented brush: *1 is the drawn, solid model of the fixture; a second one is made from it.
func _test_hung() -> void:
	_section("a brush parented to a mover rides it, mesh and body")
	for cls: String in ["func_physbox", "func_door"]:
		var w := _hung_world(cls)
		_check(w != null, "%s: the world builds" % cls)
		if w == null:
			continue
		var node := w.io.entity_of(9).node as Node3D
		var body := node.find_child("col_solid", true, false) as PhysicsBody3D
		_check(body is AnimatableBody3D, "%s: its body is one a mover carries, not a loose one" % cls)
		var at := body.global_position
		w.io.send("gate", "Open")
		for _i: int in 200:
			w.io.advance(1)
		_check((body.global_position - at).is_equal_approx(Vector3(0, 1.9431, 0)), "%s: it went up with the gate: %s" % [cls, body.global_position - at])
		if cls == "func_door":
			w.io.send("wing", "Open")
			for _i: int in 200:
				w.io.advance(1)
			_check((body.global_position - at).y > 2.5, "a door on a door adds its own travel: %s" % (body.global_position - at))
		w.queue_free()
	GSMapEntity.set_solid(null, false)
	_check(true, "a prop entity with no node can be told to stop being solid")
	_done()


func _hung_world(cls: String) -> GSMapWorld:
	var mesh: GSMapBspMesh = GSMapBspMesh.load_prefix("res://examples/bsp_mesh/fixture").value
	for rows: Array in [mesh.hulls, mesh.surfaces]:
		for rec: Dictionary in rows.filter(func(r: Dictionary) -> bool: return int(r["model"]) == 1):
			var twin := rec.duplicate()
			twin["model"] = 2
			twin["entity"] = 9
			rows.append(twin)
	if cls == "func_door":
		var movers: Array = mesh.manifest["movers"]
		movers[0]["wait"] = -1.0
		var wing := (movers[0] as Dictionary).duplicate()
		wing.merge({"entity": 9, "model": 2, "targetname": "wing", "distance": 1.0, "opened_by": []}, true)
		movers.append(wing)
	var src := {"format": "gs-bsp-source", "version": 1, "entities": [
		{"index": 4, "classname": "func_door", "targetname": "gate", "parentname": "", "outputs": [], "pairs": [["model", "*1"], ["wait", "-1"]]},
		{"index": 9, "classname": cls, "targetname": "wing", "parentname": "gate", "outputs": [], "pairs": [["model", "*2"], ["wait", "-1"]]}]}
	var res := GSMapWorld.build(mesh, {}, {"doc": src, "environment": false, "draw": false, "movers_only": true, "props": false, "sounds": false})
	if not res.ok:
		return null
	add_child(res.value as Node)
	return res.value as GSMapWorld
