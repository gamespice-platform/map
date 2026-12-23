class_name GSMapMoverSet
extends RefCounted

## Asks gs-sim's [code]GSSimMovers[/code] once a tick which of a list's [GSMapMoverNode]s have anybody to push, or
## where each has travelled to, so a course's still movers cost no call each. Without it [method take] says no and
## the caller asks every mover in turn; [method GSMapMoverNode.push_bodies] stays the rule for every mover it names.
## A mover whose script overrides one of [constant HOOKS] is always asked in script.

## The methods the native answer stands in for.
const HOOKS: PackedStringArray = ["push_bodies", "tick_view", "_view", "_travel_at", "fraction_at", "angle_at", "path_at", "_wrap"]
const HOOKS_PATH := "res://addons/gs_core/core/gs_native_hooks.gd"

## Off: every mover is asked in turn, as without gs-sim.
static var native := true
## Native answers taken, the movers they covered and the movers still asked in script, for a run to print.
static var answers := 0
static var covered := 0
static var asked := 0

var _native: Object = null
var _looked := false
## The list's movers in order; null for one always asked: another entity, or a mover with an override.
var _movers: Array[GSMapMoverNode] = []
var _all: Array[GSMapEntity] = []
## [member GSMapMoverNode.motion_rev] of the row the native holds, by place.
var _revs := PackedInt64Array()
var _row := PackedFloat64Array()


## Forgets the list, for a caller that starts another.
func clear() -> void:
	_movers.clear()
	_all.clear()
	_revs.clear()


## True once the native holds every mover of [param list] (entities; only ever added to, else [method clear]).
func take(list: Array) -> bool:  # perf-lint: allow untyped_array the caller's own list, typed or not
	if not native or not _ready_native():
		return false
	if _all.size() != list.size():
		_build(list)
	for i in _movers.size():
		var m := _movers[i]
		if m != null and m.motion_rev != _revs[i]:
			_write(i, m)
	return true


## [method GSMapMoverNode.push_bodies] for the movers it can do anything for, in order. Call after [method take].
func push(io: RefCounted, bodies: Array, feet: PackedVector3Array, heights: PackedFloat32Array, radii: PackedFloat32Array) -> void:  # perf-lint: allow untyped_array the list step() is handed, passed on
	var tick: int = io.now
	var rate: int = io.rate
	var ride: float = io.mover_ride
	var pushes: bool = io.mover_push
	var due: PackedInt32Array = _native.due(tick, rate, feet, heights, radii, ride, pushes)
	answers += 1
	covered += _all.size()
	var at := 0
	var last := due.size()
	for i in _all.size():
		var hit := at < last and due[at] == i
		if hit:
			at += 1
		var m := _movers[i]
		# One that held a body lets go of it in script; one an earlier mover's push set going is no longer the row's.
		if hit or m == null or not m._inside.is_empty() or m.motion_rev != _revs[i]:
			asked += 1
			(_all[i] as GSMapMoverNode).push_bodies(io, bodies, feet, heights, radii)


## [method GSMapEntity.tick_view] for the entities whose view can change, in order. Call after [method take].
func view(io: RefCounted) -> void:
	var tick: int = io.now
	var rate: int = io.rate
	var travels: PackedFloat64Array = _native.travels(tick, rate)
	answers += 1
	covered += _all.size()
	for i in _all.size():
		var m := _movers[i]
		if m != null and (m.node == null or (travels[i] == m._shown and m.motion_rev == _revs[i])):
			continue
		asked += 1
		_all[i].tick_view(io)


## The counters as one line.
static func describe_native() -> String:
	return "GSSimMovers: %d answers for %d movers, %d asked in script" % [answers, covered, asked]


func _ready_native() -> bool:
	if not _looked:
		_looked = true
		if ClassDB.class_exists(&"GSSimMovers"):
			_native = ClassDB.instantiate(&"GSSimMovers")
	return _native != null


func _build(list: Array) -> void:  # perf-lint: allow untyped_array the caller's own list, typed or not
	clear()
	for e: GSMapEntity in list:
		var m := e as GSMapMoverNode
		_all.append(e)
		_movers.append(null if m == null or _overridden(m) else m)
	_revs.resize(_all.size())
	_revs.fill(-1)
	_native.resize(_all.size())


## Whether [param m]'s script overrides a hook; without gs-core's [code]GSNativeHooks[/code] any subclass counts.
static func _overridden(m: GSMapMoverNode) -> bool:
	if m.get_script() == GSMapMoverNode:
		return false
	if not ResourceLoader.exists(HOOKS_PATH):
		return true
	return load(HOOKS_PATH).overridden(m, GSMapMoverNode, HOOKS, "map movers")


## Writes the row [code]GSSimMovers.set_mover[/code] documents. No record or no box: a reach of -1, never pushing.
func _write(i: int, m: GSMapMoverNode) -> void:
	_revs[i] = m.motion_rev
	_row.resize(17)
	_row.fill(0.0)
	_row[13] = -1.0
	if m.mover != null:
		var sweep := m._sweep
		sweep.bound(m.mover, m.hit_frame)
		match m.mover.kind:
			GSMapMover.KIND_SPIN:
				_row[0] = 1.0
			GSMapMover.KIND_PATH:
				_row[0] = 2.0
		_row[1] = m._from
		_row[2] = m._to
		_row[3] = m._t0
		_row[4] = m._tt
		_row[5] = m._a0
		_row[6] = m._v
		_row[7] = m._vf
		_row[8] = m._acc
		_row[9] = m._length
		_row[10] = 1.0 if m._ring else 0.0
		_row[11] = sweep.off
		_row[12] = sweep.stretch
		if m.hit_half != Vector3.ZERO:
			_row[13] = m.hit_half.length()
		_row[14] = sweep.centre.x
		_row[15] = sweep.centre.y
		_row[16] = sweep.centre.z
	_native.set_mover(i, _row)
