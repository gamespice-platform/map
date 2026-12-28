extends "io_world_base.gd"

## Rounds on a map: the restart, the map's own timers with their setup phase, and the outputs of captures, wins and flags.

const CHECKS := 108
const SECTIONS := 11

const _Barriers := preload("../addons/gs_map/io/gs_map_barriers.gd")


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	print("gs-map io round")
	if _without_sim():
		return
	_test_restart()
	_test_restart_things()
	_test_restart_replicates()
	_test_setup()
	_test_setup_options()
	_test_timer_inputs()
	_test_objectives()
	_test_rules()
	_test_barriers()
	_test_spawn_line()
	_test_spawn_stages()
	_finish(CHECKS, SECTIONS)


func _count(io: GSMapIO, index: int) -> float:
	return (io.entity_of(index) as GSMapCounter).value


## A counter that adds what each listed output is worth.
func _log_rec(index: int) -> Dictionary:
	return _rec(index, "math_counter", "log", [["max", "100000"]])


func _test_restart() -> void:
	_section("a restart puts logic, names and doors back and runs the spawn again")
	var io := _io([
		_rec(0, "func_door", "gate", [["model", "*1"]]),
		_rec(1, "logic_auto", "", [], [["OnMultiNewRound", "log", "Add", "1"]]),
		_log_rec(2),
		_rec(3, "logic_relay", "once", [["spawnflags", "1"]], [["OnTrigger", "log", "Add", "10"], ["OnTrigger", "gate", "Open", "", 30.0]]),
		_rec(4, "logic_relay", "off", [["startdisabled", "1"]]),
	])
	io.bind_movers([_door_rec(0, "slide", {"targetname": "gate", "wait": -1.0})])
	io.start()
	io.advance(2)
	_check(_count(io, 2) == 1.0, "the first spawn ran")
	io.send("once", "Trigger")
	io.send("gate", "Open")
	io.send("off", "Enable")
	io.advance(60)
	var door := io.entity_of(0) as GSMapMoverNode
	_check(is_equal_approx(door.fraction_at(io.now, io.rate), 1.0), "the gate is open")
	io.rename(io.entity_of(4), "other")
	_check(GSMapRound.restart(io).ok, "the restart runs")
	io.advance(2)
	_check(is_equal_approx(door.fraction_at(io.now, io.rate), 0.0), "the gate is shut again")
	_check(not io.entity_of(4).enabled and io.entity_of(4).targetname == "off", "a relay is disabled and named as its record says")
	_check(io.resolve("off", null, null).size() == 1 and io.resolve("other", null, null).is_empty(), "and found by that name only")
	_check(_count(io, 2) == 1.0, "the counter began again and the round's spawn output ran once")
	io.send("once", "Trigger")
	io.advance(2)
	_check(_count(io, 2) == 11.0, "a fire-once relay can fire again")
	GSMapRound.restart(io)
	io.advance(700)
	_check(is_equal_approx(door.fraction_at(io.now, io.rate), 0.0), "an output queued before the restart never arrives")
	var extra := io.spawn_record(_rec(99, "logic_relay", "copy"))
	GSMapRound.restart(io)
	_check(io.entity_of(extra.index) == null and io.resolve("copy", null, null).is_empty(), "an entity the map spawned is gone")
	_done()


func _test_restart_things() -> void:
	_section("a restart brings back what broke, fell and came loose")
	var io := _io([
		_rec(0, "func_breakable", "crate", [["health", "30"], ["model", "*2"]]),
		_rec(1, "func_physbox", "box", [["model", "*3"]]),
		_rec(2, "func_brush", "wall", [["model", "*4"]]),
		_rec(3, "phys_hinge", "hinge"),
		_rec(4, "func_breakable_surf", "pane", [["model", "*5"]]),
	])
	var crate := _model_node(2)
	var wall := _model_node(4)
	io.entity_of(0).bind_node(crate)
	io.entity_of(2).bind_node(wall)
	var rb := RigidBody3D.new()
	rb.position = Vector3(1, 5, 1)
	add_child(rb)
	(io.entity_of(1) as GSMapPhysbox).bind_body(rb, true)
	var joint := HingeJoint3D.new()
	joint.node_a = ^"../a"
	add_child(joint)
	io.entity_of(3).node = joint
	var pane := GSMapGlass.new()
	pane.collision_layer = 1
	pane.health = 3.0
	add_child(pane)
	(io.entity_of(4) as GSMapBreakable).glass = pane
	io.start()
	io.hurt(0, 50.0)
	io.send("wall", "Kill")
	io.send("hinge", "Break")
	pane.hurt(9.0)
	rb.position = Vector3(9, 0, 9)
	_check((io.entity_of(0) as GSMapBreakable).broken and not crate.visible and not wall.visible, "the crate and the wall are gone")
	_check(joint.node_a == NodePath(), "the joint let go")
	GSMapRound.restart(io)
	var c := io.entity_of(0) as GSMapBreakable
	_check(not c.broken and c.alive and c.health == 30.0, "the crate is whole with its first health")
	_check(crate.visible and _solid(crate), "drawn and solid")
	_check(wall.visible and _solid(wall) and io.entity_of(2).alive, "a killed brush is back too")
	_check(rb.position.is_equal_approx(Vector3(1, 5, 1)), "the box stands where it began")
	_check(joint.node_a == ^"../a", "the joint holds again")
	_check(pane.health == 3.0, "the pane has its health")
	for n: Node in [crate, wall, rb, joint, pane]:
		n.free()
	_done()


func _test_restart_replicates() -> void:
	_section("a client follows a restart, and only what differs is sent")
	var recs := [_rec(0, "func_door", "gate", [["model", "*1"]]), _rec(1, "func_brush", "wall", [["model", "*4"]]),
			_rec(2, "func_breakable", "crate", [["health", "30"], ["model", "*2"]])]
	var host := _io(recs)
	var client := _io(recs)
	client.authoritative = false
	for io: GSMapIO in [host, client]:
		io.bind_movers([_door_rec(0, "slide", {"targetname": "gate", "wait": -1.0})])
	var wall := _model_node(4)
	var crate := _model_node(2)
	client.entity_of(1).bind_node(wall)
	client.entity_of(2).bind_node(crate)
	var sync := GSMapStateSync.new()
	var csync := GSMapStateSync.new()
	var inbox: Array = []
	sync.attach_host(host, func(_p: Variant, msg: Dictionary) -> void: inbox.append(msg))
	sync.add_peer("a")
	host.start()
	host.advance(1)
	inbox.clear()
	GSMapRound.restart(host)
	host.advance(1)
	_check(inbox.is_empty(), "a restart of an untouched map sends nothing: %s" % [inbox])
	host.send("gate", "Open")
	host.send("wall", "Kill")
	host.hurt(2, 50.0)
	host.advance(60)
	_play(csync, client, inbox)
	client.advance(host.now - client.now)
	_check(is_equal_approx((client.entity_of(0) as GSMapMoverNode).fraction_at(client.now, client.rate), 1.0) and not wall.visible and not crate.visible, "the client saw the round")
	GSMapRound.restart(host)
	host.advance(1)
	_play(csync, client, inbox)
	client.advance(host.now - client.now)
	_check(is_equal_approx((client.entity_of(0) as GSMapMoverNode).fraction_at(client.now, client.rate), 0.0), "its gate is shut")
	_check(wall.visible and _solid(wall), "its wall is back")
	_check(crate.visible and _solid(crate) and not (client.entity_of(2) as GSMapBreakable).broken, "and its crate")
	wall.free()
	crate.free()
	_done()


func _play(sync: GSMapStateSync, client: GSMapIO, inbox: Array) -> void:
	for m: Dictionary in inbox:
		sync.apply(client, m)
	inbox.clear()


func _setup_map() -> Array:
	return [
		_rec(0, "team_round_timer", "timer", [["setup_length", "10"], ["timer_length", "60"], ["max_length", "90"]], [
			["OnSetupStart", "log", "Add", "1"], ["OnSetupFinished", "gate", "Open"], ["OnSetupFinished", "log", "Add", "10"],
			["OnRoundStart", "log", "Add", "100"], ["On30SecRemain", "log", "Add", "1000"], ["OnFinished", "log", "Add", "10000"]]),
		_log_rec(1),
		_rec(2, "func_door", "gate", [["model", "*1"]]),
		_rec(3, "team_round_timer", "later", [["setup_length", "5"], ["timer_length", "60"], ["startdisabled", "1"]], [["OnSetupFinished", "log", "Add", "20000"]]),
	]


func _setup_io() -> GSMapIO:
	var io := _io(_setup_map())
	io.bind_movers([_door_rec(2, "slide", {"targetname": "gate", "wait": -1.0})])
	io.start()
	return io


func _test_setup() -> void:
	_section("the setup phase holds its gates and then opens them")
	var io := _setup_io()
	var gate := io.entity_of(2) as GSMapMoverNode
	var timer := io.entity_of(0) as GSMapRoundTimer
	io.advance(400)
	_check(_count(io, 1) == 0.0 and gate.fraction_at(io.now, io.rate) == 0.0, "a timer does nothing until a round begins")
	_check(GSMapRound.setup_seconds(io) == 10.0, "the map's setup is 10 s; a timer that starts disabled does not count")
	GSMapRound.begin(io)
	io.advance(199)
	_check(_count(io, 1) == 1.0 and gate.fraction_at(io.now, io.rate) == 0.0, "the gate is shut to the end of setup")
	_check(timer.phase == GSMapRoundTimer.PHASE_SETUP and is_equal_approx(timer.seconds_left(io), 0.05), "one tick is left")
	io.advance(45)
	_check(_count(io, 1) == 111.0 and is_equal_approx(gate.fraction_at(io.now, io.rate), 1.0), "then it opens and the round starts")
	io.advance(600)
	_check(_count(io, 1) == 1111.0, "the 30 s mark runs once")
	io.advance(600)
	_check(_count(io, 1) == 11111.0 and timer.phase == GSMapRoundTimer.PHASE_DONE, "and OnFinished at the end")
	GSMapRound.restart(io)
	GSMapRound.begin(io)
	io.advance(100)
	_check(gate.fraction_at(io.now, io.rate) == 0.0 and _count(io, 1) == 1.0, "the next round holds the gate again")
	io.send("later", "Enable")
	io.advance(98)
	_check(_count(io, 1) == 1.0, "a timer enabled in the round runs its own setup")
	io.advance(10)
	_check(_count(io, 1) == 20111.0, "and finishes it")
	_done()


func _test_setup_options() -> void:
	_section("a game picks its own setup time, none, or no round clock")
	var io := _setup_io()
	GSMapRound.begin(io, 2.0)
	io.advance(39)
	_check(_count(io, 1) == 1.0, "2 s of setup")
	io.advance(2)
	_check(_count(io, 1) == 111.0, "end after 2 s")
	io = _setup_io()
	GSMapRound.begin(io, 0.0, false)
	io.advance(45)
	_check(_count(io, 1) == 110.0 and is_equal_approx((io.entity_of(2) as GSMapMoverNode).fraction_at(io.now, io.rate), 1.0), "without setup the gate opens at once")
	io.advance(4000)
	_check(_count(io, 1) == 110.0, "and an untimed round never finishes")
	io = _setup_io()
	GSMapRound.begin(io, 0.0, false, true)
	io.advance(2)
	_check(_count(io, 1) == 20110.0, "a mode that plays the whole map opens the later gates too")
	var held := _setup_map()
	(held[0]["pairs"] as Array).append(["start_paused", "1"])
	io = _io(held)
	io.start()
	GSMapRound.begin(io, -1.0, false)
	io.advance(202)
	_check(_count(io, 1) == 111.0, "a timer that starts paused still ends its setup when the game keeps no clock")
	_done()


func _test_timer_inputs() -> void:
	_section("a round timer's inputs, and what a client knows of it")
	var io := _setup_io()
	var timer := io.entity_of(0) as GSMapRoundTimer
	var told: Array = []
	io.event_fn = func(kind: String, data: Dictionary) -> void: told.append([kind, data["phase"]])
	GSMapRound.begin(io, 0.0)
	_check(told == [["round_phase", GSMapRoundTimer.PHASE_ROUND]], "the game hears the phase begin: %s" % [told])
	io.send("timer", "AddTime", "20")
	_check(is_equal_approx(timer.seconds_left(io), 80.0), "AddTime adds")
	io.send("timer", "AddTeamTime", "3 60")
	_check(is_equal_approx(timer.seconds_left(io), 90.0), "up to the longest it may be")
	io.send("timer", "SetTime", "40")
	io.send("timer", "Pause")
	io.advance(400)
	_check(is_equal_approx(timer.seconds_left(io), 40.0), "Pause holds it")
	var client := _io(_setup_map())
	client.authoritative = false
	var seen: Array = []
	client.event_fn = func(kind: String, data: Dictionary) -> void: seen.append([kind, data["phase"], roundi(data["left"])])
	var host := GSMapStateSync.new()
	host.attach_host(io, func(_peer: Variant, _msg: Dictionary) -> void: pass)
	_check(GSMapStateSync.new().apply(client, host.snapshot_message()).ok, "a client that joins takes the snapshot")
	_check(is_equal_approx((client.entity_of(0) as GSMapRoundTimer).seconds_left(client), 40.0), "a client that joins reads the same clock")
	_check(seen == [["round_phase", GSMapRoundTimer.PHASE_ROUND, 40]], "and its game hears the phase too: %s" % [seen])
	io.send("timer", "Resume")
	io.advance(195)
	_check(_count(io, 1) == 110.0, "no mark yet")
	io.advance(10)
	_check(_count(io, 1) == 1110.0, "after Resume the marks run")
	io.send("timer", "Disable")
	io.advance(1000)
	_check(_count(io, 1) == 1110.0, "a disabled timer never finishes")
	_check(io.unhandled.is_empty(), "every input was known: %s" % [io.unhandled])
	_done()


func _test_objectives() -> void:
	_section("captures, wins and flags run the outputs the map wired to them")
	var io := _io([
		_rec(0, "team_control_point", "cp1", [["point_index", "0"]], [["OnCapTeam2", "log", "Add", "1"], ["OnCapReset", "log", "Add", "5"]]),
		_rec(1, "trigger_capture_area", "", [["area_cap_point", "CP1"]], [["OnCapTeam2", "gate", "Open"], ["OnCapTeam1", "log", "Add", "1000"], ["OnEndCap", "log", "Add", "10"], ["OnStartCap", "log", "Add", "100"]]),
		_rec(2, "func_door", "gate", [["model", "*1"]]),
		_log_rec(3),
		_rec(4, "team_control_point_master", "", [], [["OnWonByTeam2", "log", "Add", "2000"]]),
		_rec(5, "item_teamflag", "", [["TeamNum", "2"]], [["OnPickup", "log", "Add", "10000"], ["OnCapture", "log", "Add", "20000"]]),
		_rec(6, "func_capturezone", "", [["TeamNum", "3"]], [["OnCapture", "log", "Add", "40000"]]),
		_rec(7, "func_capturezone", "", [["TeamNum", "2"]], [["OnCapture", "log", "Add", "7"]]),
		_rec(8, "dod_control_point", "flag", [], [["OnAlliesCap", "log", "Add", "3"]]),
	])
	io.bind_movers([_door_rec(2, "slide", {"targetname": "gate", "wait": -1.0})])
	io.start()
	GSMapRound.capture_started(io, 0, GSMapRound.BLUE)
	io.advance(1)
	_check(_count(io, 3) == 100.0, "a started capture")
	GSMapRound.point_captured(io, 0, GSMapRound.BLUE)
	io.advance(60)
	_check(_count(io, 3) == 111.0, "the area's and the point's outputs ran once each: %s" % _count(io, 3))
	_check(is_equal_approx((io.entity_of(2) as GSMapMoverNode).fraction_at(io.now, io.rate), 1.0), "and the gate behind the point is open")
	GSMapRound.point_captured(io, 0, 0)
	io.advance(1)
	_check(_count(io, 3) == 116.0, "a point nobody holds any more resets")
	GSMapRound.point_captured(io, 8, GSMapRound.RED)
	io.advance(1)
	_check(_count(io, 3) == 119.0, "a flag of the 1944 maps names its sides")
	GSMapRound.round_won(io, GSMapRound.BLUE)
	io.advance(1)
	_check(_count(io, 3) == 2119.0, "the master hears who won")
	GSMapRound.flag_event(io, GSMapRound.RED, "pickup")
	io.advance(1)
	_check(_count(io, 3) == 12119.0, "red's flag is taken")
	GSMapRound.flag_event(io, GSMapRound.BLUE, "pickup")
	io.advance(1)
	_check(_count(io, 3) == 12119.0, "blue's flag is not this one")
	GSMapRound.flag_event(io, GSMapRound.RED, "capture")
	io.advance(1)
	_check(_count(io, 3) == 72119.0, "its capture runs the flag's and the capturing side's zone only: %s" % _count(io, 3))
	_done()


func _test_rules() -> void:
	_section("a map that ends the round or gives a point away asks the game")
	var io := _io([_rec(0, "game_round_win", "win", [["TeamNum", "3"]], [["OnRoundWin", "log", "Add", "1"]]), _log_rec(1),
			_rec(2, "team_control_point_master", "master"), _rec(3, "team_control_point", "cp1")])
	var heard: Array = []
	io.event_fn = func(kind: String, data: Dictionary) -> void: heard.append([kind, data["entity"], data.get("team", data.get("locked"))])
	io.start()
	io.send("win", "RoundWin")
	io.send("master", "SetWinner", "2")
	io.send("cp1", "SetOwner", "3")
	io.send("cp1", "SetLocked", "1")
	io.advance(1)
	_check(heard == [["round_win", 0, 3], ["round_win", 2, 2], ["point_owner", 3, 3], ["point_locked", 3, true]], "each as an event: %s" % [heard])
	_check(_count(io, 1) == 1.0, "and OnRoundWin runs")
	_done()


## A 2 m cube of planes about the origin, as the converter writes a brush.
func _cube() -> Array:
	return [[1, 0, 0, 1], [-1, 0, 0, 1], [0, 1, 0, 1], [0, -1, 0, 1], [0, 0, 1, 1], [0, 0, -1, 1]]


func _test_barriers() -> void:
	_section("a team barrier stops one team, follows its room and its mover, and clients see it turn")
	var recs := [
		_rec(0, "func_respawnroom", "room", [["teamnum", "2"]]),
		_rec(1, "func_respawnroomvisualizer", "vis", [["respawnroomname", "room"]]),
		_rec(2, "func_team_wall", "wall", [["blockteam", "2"]]),
		_rec(3, "func_teamblocker", "axis", [["teamnum", "3"], ["parentname", "lift"]]),
		_rec(4, "func_door", "lift", [["model", "*4"]]),
	]
	var rows := [
		{"entity": 1, "stops": 3, "room": 0, "brushes": [_cube()]},
		{"entity": 2, "stops": 2, "brushes": [_cube()]},
		{"entity": 3, "stops": 3, "parentname": "Lift", "brushes": [_cube()]},
	]
	var ents := GSMapEntities.new()
	ents.movers.append(_door_rec(4, "slide", {"targetname": "lift"}))
	var by_team := _Barriers.layers_of({"solid": 1, "barrier_2": 64, "barrier_3": 128})
	_check(by_team == {2: 64, 3: 128} and _Barriers.layers_of({"solid": 1}).is_empty(), "the game names the two layers, and none means none")
	var host := _io(recs)
	var client := _io(recs)
	client.authoritative = false
	var built: Array[Array] = []
	var lift := _model_node(4, Vector3(5, 0, 0))
	for io: GSMapIO in [host, client]:
		var visual := Node3D.new()
		add_child(visual)
		if io == host:
			lift.reparent(visual)
		else:
			visual.add_child(lift.duplicate())
		built.append(_Barriers.build(visual, rows, ents, io, by_team, _Barriers.rest_poses(visual, rows, ents)))
	var h: Array = built[0]
	var c: Array = built[1]
	_check(h.size() == 3 and c.size() == 3, "each record is a body")
	var hull := ((h[0] as Node).get_child(0) as CollisionShape3D).shape as ConvexPolygonShape3D
	_check(hull.points.size() == 8 and hull.points.has(Vector3(1, 1, 1)), "with the brush's corners")
	_check(_bits(h) == [128, 64, 128] and (h[0] as StaticBody3D).collision_mask == 0, "each on the layer of the team it stops: %s" % [_bits(h)])
	_check((h[2] as Node).get_parent() == lift and (h[2] as Node3D).global_position.is_equal_approx(Vector3.ZERO), "one parented to a mover stands where the map has it")
	lift.position.y += 2.0
	_check((h[2] as Node3D).global_position.is_equal_approx(Vector3(0, 2, 0)), "and moves with it")
	var sync := GSMapStateSync.new()
	var csync := GSMapStateSync.new()
	var inbox: Array = []
	sync.attach_host(host, func(_p: Variant, msg: Dictionary) -> void: inbox.append(msg))
	sync.add_peer("a")
	host.start()
	host.advance(1)
	host.send("room", "SetTeam", "3")
	host.send("vis", "SetTeam", "3")
	host.send("wall", "Disable")
	host.send("axis", "Kill")
	host.advance(2)
	_check(_bits(h) == [64, 0, 0], "the room's team, Disable and Kill: %s" % [_bits(h)])
	_play(csync, client, inbox)
	client.advance(host.now - client.now)
	_check(_bits(c) == [64, 0, 0], "a client has the same: %s" % [_bits(c)])
	host.send("room", "SetTeam", "0")
	host.send("wall", "Enable")
	host.send("wall", "SetTeam", "3")
	host.advance(2)
	_check(_bits(h) == [0, 128, 0], "a room of no team stops nobody: %s" % [_bits(h)])
	GSMapRound.restart(host)
	host.advance(1)
	_check(_bits(h) == [128, 64, 128], "a restart puts them back: %s" % [_bits(h)])
	_play(csync, client, inbox)
	client.advance(host.now - client.now)
	_check(_bits(c) == [128, 64, 128], "for a client too: %s" % [_bits(c)])
	host.send("room", "SetTeam", "3")
	host.advance(2)
	_check(_bits(h) == [64, 64, 128], "the room still has its barrier after the restart: %s" % [_bits(h)])
	_done()


func _bits(bodies: Array) -> Array:
	return bodies.map(func(b: StaticBody3D) -> int: return b.collision_layer)


func _sides(stages: GSMapSpawnStages) -> Array:
	return stages.spawns().map(func(s: GSMapTeamSpawn) -> int: return s.side())


func _spawn_rec(index: int, team: int, more: Array = []) -> Dictionary:
	return _rec(index, "info_player_teamspawn", "spawn%d" % index, [["TeamNum", str(team)]] + more)


func _point_rec(index: int, name: String, order: int, owner: int) -> Dictionary:
	return _rec(index, "team_control_point", name, [["point_index", str(order)], ["point_default_owner", str(owner)]])


func _test_spawn_line() -> void:
	_section("spawns follow the farthest point a side holds")
	var io := _io([_point_rec(0, "red_end", 0, 2), _point_rec(1, "mid", 1, 0), _point_rec(2, "blue_end", 2, 3),
			_spawn_rec(3, 2, [["controlpoint", "Red_End"]]), _spawn_rec(4, 2, [["controlpoint", "mid"]]),
			_spawn_rec(5, 3, [["controlpoint", "mid"]]), _spawn_rec(6, 3), _spawn_rec(7, 3, [["StartDisabled", "1"]]),
			_spawn_rec(8, 2, [["controlpoint", "nowhere"]])])
	var heard: Array = []
	io.event_fn = func(kind: String, data: Dictionary) -> void: heard.append([kind, data["entity"], data["team"]])
	io.start()
	var stages := GSMapSpawnStages.new(io)
	stages.open(io)
	_check(_sides(stages) == [2, 0, 0, 3, 0, 2], "at the start each side has its own end, and a name that is no point is ignored: %s" % [_sides(stages)])
	stages.captured(io, {1: 2})
	_check(_sides(stages) == [0, 2, 0, 3, 0, 2], "a side that takes the middle spawns there: %s" % [_sides(stages)])
	heard.clear()
	stages.captured(io, {1: 3})
	_check(_sides(stages) == [2, 0, 3, 3, 0, 2], "and falls back when it is lost: %s" % [_sides(stages)])
	_check(heard.has(["team_spawn", 3, 2]) and heard.has(["team_spawn", 4, 0]), "the game hears each change: %s" % [heard])
	io.send("spawn7", "Enable")
	io.send("spawn6", "Disable")
	io.advance(1)
	_check(_sides(stages) == [2, 0, 3, 0, 3, 2], "a spawn without a point follows the map's wiring: %s" % [_sides(stages)])
	GSMapRound.restart(io)
	stages.open(io)
	_check(_sides(stages) == [2, 0, 0, 3, 0, 2], "a new round starts over: %s" % [_sides(stages)])
	_done()


func _test_spawn_stages() -> void:
	_section("a map in stages names the spawns of each")
	var held := [["cpr_restrict_team_cap_win", "2"]]
	var io := _io([_point_rec(0, "a", 1, 2), _point_rec(1, "b", 2, 2),
			_rec(2, "team_control_point_round", "second", [["cpr_cp_names", "b"], ["cpr_priority", "1"]] + held),
			_rec(3, "team_control_point_round", "first", [["cpr_cp_names", "a"], ["cpr_priority", "5"]] + held),
			_spawn_rec(4, 3, [["round_bluespawn", "first"]]),
			_spawn_rec(5, 0, [["round_bluespawn", "second"], ["round_redspawn", "first"]]),
			_spawn_rec(6, 2, [["StartDisabled", "1"], ["controlpoint", "b"]]), _spawn_rec(7, 2)])
	io.start()
	var stages := GSMapSpawnStages.new(io)
	stages.open(io)
	_check(stages.stage() == "first" and _sides(stages) == [3, 2, 0, 0], "the first by priority: %s %s" % [stages.stage(), _sides(stages)])
	io.send("spawn7", "Enable")
	io.advance(1)
	stages.captured(io, {})
	_check(_sides(stages) == [3, 2, 0, 2], "the map's wiring holds during a stage: %s" % [_sides(stages)])
	stages.captured(io, {0: 3})
	_check(stages.stage() == "second" and _sides(stages) == [0, 3, 2, 0], "a won stage moves both sides on: %s %s" % [stages.stage(), _sides(stages)])
	stages.captured(io, {0: 2})
	_check(stages.stage() == "second", "a won stage is not played again: %s" % stages.stage())
	stages.captured(io, {0: 3, 1: 3})
	_check(stages.stage() == "second" and _sides(stages) == [0, 3, 2, 0], "the last stage stays: %s" % [_sides(stages)])
	_test_stage_gates()
	_done()


## The two stages of a map whose setup opens the gates of the stage being played, and the relays that take turns.
func _staged() -> GSMapIO:
	var held := [["cpr_restrict_team_cap_win", "2"]]
	var io := _io([_point_rec(0, "a", 1, 2), _point_rec(1, "b", 2, 2),
			_rec(2, "team_control_point_round", "first", [["cpr_cp_names", "a"], ["cpr_priority", "5"]] + held, [["OnWonByTeam2", "log", "Add", "100"]]),
			_rec(3, "team_control_point_round", "second", [["cpr_cp_names", "b"], ["cpr_priority", "1"]] + held, [["OnStart", "log", "Add", "1000"]]),
			_rec(4, "team_round_timer", "timer", [["setup_length", "10"], ["timer_length", "60"]], [["OnSetupFinished", "one", "Trigger"], ["OnSetupFinished", "two", "Trigger"]]),
			_rec(5, "logic_relay", "one", [], [["OnTrigger", "two", "Enable"], ["OnTrigger", "log", "Add", "1"], ["OnTrigger", "one", "Disable", "", 1.0]]),
			_rec(6, "logic_relay", "two", [["startdisabled", "1"]], [["OnTrigger", "log", "Add", "10"]]), _log_rec(7)])
	io.start()
	return io


func _test_stage_gates() -> void:
	var io := _staged()
	var stages := GSMapSpawnStages.new(io)
	stages.open(io)
	GSMapRound.begin(io, -1.0, false)
	io.advance(12 * io.rate)
	_check(_count(io, 7) == 1, "the first setup opens the first stage's gates only: %d" % _count(io, 7))
	stages.captured(io, {0: 3})
	_check(GSMapRound.setup_seconds(io) == 10.0 and _count(io, 7) == 1101, "a won stage is heard and the next begins: %d" % _count(io, 7))
	io.advance(5 * io.rate)
	_check(_count(io, 7) == 1101, "its gates wait for a setup of their own: %d" % _count(io, 7))
	io.advance(7 * io.rate)
	_check(_count(io, 7) == 1111, "and open after it: %d" % _count(io, 7))
	io = _staged()
	GSMapRound.open(io)
	io.advance(15 * io.rate)
	_check(_count(io, 7) == 11, "a mode without the objectives has the gates of every stage open: %d" % _count(io, 7))
