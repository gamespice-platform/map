extends Node

## Times [method GSMapWorld.step] part by part on a converted map the way a game host runs it (movers only, no draw,
## authoritative, state sent through a [GSMapStateTransport] to one peer), with bodies walking from the map's spawns.
## hv <worktree> scene res://examples/world_step_bench.tscn -- --prefix=<dir>/<name> [--bodies=31] [--ticks=4000] [--rate=66]
## [--events=1] (an event_fn, so soundscapes are worked out as for a host that plays them)
## Prints one line per part in microseconds per tick, then the whole step timed as callers see it.

var _parts: Dictionary[String, int] = {}
var _transport := GSMapStateTransport.new()
var _rng := RandomNumberGenerator.new()
var _at: Array[Vector3] = []
var _dir: Array[Vector3] = []


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _arg(name: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + name + "="):
			return a.get_slice("=", 1)
	return fallback


func _lap(part: String, since: int) -> int:
	var t := Time.get_ticks_usec()
	_parts[part] = _parts.get(part, 0) + t - since
	return t


func _run() -> void:
	var count := int(_arg("bodies", "31"))
	var ticks := int(_arg("ticks", "4000"))
	var world := _build()
	if world == null:
		return
	var spawns := world.spawn_points()
	_rng.seed = 7
	for i in count:
		_at.append((spawns[i % spawns.size()]["origin"] as Vector3) if not spawns.is_empty() else Vector3.ZERO)
		_dir.append(_heading())
	print("BENCH map ", world.map_id, " entities ", world.io.entities.size(), " volumes ", world.volumes.nodes.size(),
			" animated ", world.io._animated.size(), " bodies ", count, " ticks ", ticks)
	var whole := 0
	for pass_i in 2:
		for k in ticks:
			var t := Time.get_ticks_usec()
			var bodies := _walk(k)
			t = _lap("bodies (game side)", t)
			if pass_i == 1:
				world.step(bodies)
				whole += Time.get_ticks_usec() - t
			else:
				_step_parts(world, bodies, t)
	for part in _parts:
		var per := float(_parts[part]) / float(ticks if part != "bodies (game side)" else ticks * 2)
		print("BENCH_PART %-28s %8.2f us/tick" % [part, per])
	print("BENCH_STEP world.step %.2f us/tick (payloads %d)" % [float(whole) / ticks, _transport.payloads])
	get_tree().quit(0)


## The world as a game host builds it, with one peer the state goes to; null (and quit) when the map fails.
func _build() -> GSMapWorld:
	var hooks := {"send_fn": _transport.send}
	if _arg("events", "0") == "1":
		hooks["event_fn"] = func(_kind: String, _data: Dictionary) -> void: pass
	var made := GSMapWorld.build(_arg("prefix", ""), hooks, {"movers_only": true, "environment": false,
			"props": false, "sounds": false, "draw": false, "authoritative": true, "rate": int(_arg("rate", "66"))})
	if not made.ok:
		print("BENCH_FAIL ", made.error.message)
		get_tree().quit(1)
		return null
	var world: GSMapWorld = made.value
	add_child(world)
	_transport.flush_on(world.io)
	world.add_peer(2)
	return world


func _heading() -> Vector3:
	return Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)).normalized() * 5.0 / 66.0


## Every body one tick further on its walk, turning every two seconds; the dictionaries a game hands to step.
func _walk(k: int) -> Array:
	var bodies: Array = []
	for i in _at.size():
		if k % 132 == 0:
			_dir[i] = _heading()
		_at[i] += _dir[i]
		bodies.append({"id": i + 1, "body": i + 1, "position": _at[i], "height": 1.83, "radius": 0.41})
	return bodies


## One GSMapWorld.step taken apart, each part timed.
func _step_parts(world: GSMapWorld, bodies: Array, t: int) -> void:
	var io := world.io
	var vol := world.volumes
	io.now += 1
	io._tick_events = 0
	io._flush()
	t = _lap("io.flush", t)
	io._views()
	t = _lap("io.views", t)
	io.settled.emit(io.now)
	t = _lap("io.settled (sync+transport)", t)
	var n := bodies.size()
	vol._feet.resize(n)
	vol._heights.resize(n)
	var j := 0
	for info: Dictionary in bodies:
		vol._feet[j] = info["position"]
		vol._heights[j] = float(info.get("height", 1.8))
		j += 1
	var lo := Vector3.INF
	var hi := -Vector3.INF
	for i in n:
		lo = lo.min(vol._feet[i])
		hi = hi.max(vol._feet[i] + Vector3(0.0, vol._heights[i], 0.0))
	t = _lap("vol.pack", t)
	for node in vol.nodes:
		if not node.idle_outside(lo, hi):
			node.step(io, bodies, vol._feet, vol._heights)
	t = _lap("vol.nodes", t)
	vol._fires(bodies)
	t = _lap("vol.fires", t)
	vol._blasts(bodies)
	vol._soundscapes(bodies)
	t = _lap("vol.blasts+scapes", t)
	vol._movers(bodies)
	t = _lap("vol.movers", t)
	io._flush()
	t = _lap("settle.flush", t)
	io._views()
	t = _lap("settle.views", t)
	io.settled.emit(io.now)
	_lap("settle.settled", t)
