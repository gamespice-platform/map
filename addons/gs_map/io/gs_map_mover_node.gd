class_name GSMapMoverNode
extends GSMapEntity

## Doors, lifts, buttons, spinners and trains as entities of the I/O runtime, driving the converter's
## [GSMapMover] record from inputs. Motion is a function of the tick.

## Ticks a body may stay inside a moving mover before it counts as blocked.
const BLOCK_TICKS := 3
## Metres either side of a corner over which a tank train turns.
const TANK_TURN_M := 1.0

var mover: GSMapMover = null
## The solid the mover pushes with at rest: its frame in the world and half extents (metres).
var hit_frame := Transform3D.IDENTITY:
	set(v): hit_frame = v; motion_rev += 1
var hit_half := Vector3.ZERO:
	set(v): hit_half = v; motion_rev += 1
## Goes up whenever the motion, the box or the model changes; gs-sim's GSSimMapMovers reads them again then.
var motion_rev := 0:
	set(v): motion_rev = v; moves_rev += 1
var _press_on := GSMapMoverPress.new()
static var _motion := GSSimMapMotion.new()
var locked := false
## Slide, hinge and button: fraction at the move's start, its target, the start tick, and seconds a full travel takes.
var _from := 0.0
var _to := 0.0
var _t0 := 0:
	set(v): _t0 = v; motion_rev += 1
var _tt := 1.0
var _in := false
## A hinge's turn direction, 1 or -1 times the record's degrees; a door that opens away from its opener picks it on opening.
var _side := 1.0:
	set(v): _side = v; motion_rev += 1
var _gen := 0
## Spin: angle (radians) at the start tick and the signed turn rate; a train: distance along its path and signed speed.
var _a0 := 0.0:
	set(v): _a0 = v; motion_rev += 1
var _v := 0.0:
	set(v): _v = v; motion_rev += 1
var _last_dir := 1.0
## A spinner's velocity at [code]_t0[/code] and its acceleration (rad/s^2, 0 for none); it ramps from one to [code]_v[/code].
var _vf := 0.0
var _acc := 0.0
var _base := Transform3D.IDENTITY:
	set(v): _base = v; motion_rev += 1
var _cum: PackedFloat64Array = PackedFloat64Array()
var _corners: Array = []
var _ring := false
var _length := 0.0
## Gives the entity its record; the starting pose and a train's path are read from it.
func set_mover(m: GSMapMover) -> void:
	mover = m
	motion_rev += 1
	animated = true
	locked = m.locked
	_tt = m.travel_time if m.travel_time > 0.0 else 0.0
	_from = m.rest_fraction()
	_to = _from
	_side = 1.0
	if m.spawn_side != 0.0 and m.degrees != 0.0:
		_side = m.spawn_side * signf(m.degrees)
	_in = false
	if m.record.has("mins") and m.record.has("maxs"):
		var lo := GSMapMover._vec(m.record["mins"])
		var hi := GSMapMover._vec(m.record["maxs"])
		set_hit_box(Transform3D(Basis.IDENTITY, (lo + hi) * 0.5), (hi - lo) * 0.5)
	if m.kind == GSMapMover.KIND_PATH:
		_build_path()
	elif m.is_spinner():
		_v = m.spin_rate() if m.start_open else 0.0
		_vf = _v
		_acc = m.spin_acceleration()


## The solid a body can be pushed or blocked by, at rest: [param frame] places a box of
## [param half] extents in the world (a mover without a brush model, such as a drawn door, says so).
func set_hit_box(frame: Transform3D, half: Vector3) -> void:
	hit_frame = frame
	hit_half = half


func is_bound() -> bool:
	return mover != null


## The slide/hinge fraction at [param tick].
func fraction_at(tick: int, rate: int) -> float:
	return _motion.fraction(self, tick, rate)


## A spinner's angle in radians at [param tick].
func angle_at(tick: int, rate: int) -> float:
	return _motion.angle(self, tick, rate)


## A spinner's angular velocity in rad/s at [param tick], on its ramp up or down.
func spin_velocity_at(tick: int, rate: int) -> float:
	return _motion.velocity(self, tick, rate)


## A train's distance along its path (metres) at [param tick].
func path_at(tick: int, rate: int) -> float:
	return _motion.distance(self, tick, rate)


## Where a train's path point is at [param s] metres along it, in the map's own coordinates.
func path_point(s: float) -> Vector3:
	return _motion.point(self, s)


## True for a [code]func_tanktrain[/code]: it turns to face its path as it runs; a track train keeps its orientation.
func turns_with_path() -> bool:
	return mover != null and mover.kind == GSMapMover.KIND_PATH and mover.classname == "func_tanktrain"


## A tank train's heading (radians about up) at [param s] metres along its path, relative to its heading at the start.
## A corner is turned over [constant TANK_TURN_M] metres either side of it.
func path_yaw(s: float) -> float:
	return _motion.yaw(self, s)


func on_map_spawn(io: RefCounted) -> void:
	if mover == null:
		return
	if mover.kind == GSMapMover.KIND_PATH and float(mover.record.get("start_speed", 0.0)) > 0.0:
		_drive(io, 1.0, float(mover.record["start_speed"]))
	_view(io)


func reset_keeps() -> PackedStringArray:
	return super.reset_keeps() + PackedStringArray(["mover", "hit_frame", "hit_half", "motion_rev", "_base", "_cum", "_corners", "_ring",
			"_length"])


func reset_round(io: RefCounted) -> void:
	var was := [_from, _to, _tt, _v, _vf]
	var t0 := _t0
	var a0 := _a0
	var dir := _last_dir
	var frame := hit_frame
	var half := hit_half
	super.reset_round(io)
	if mover == null:
		return
	set_mover(mover)
	set_hit_box(frame, half)
	# One that already rests (or turns) as it should keeps its clock, so nothing is sent for it.
	var same: bool = was == [_from, _to, _tt, _v, _vf]
	_t0 = t0 if same else int(io.now)
	if same:
		_a0 = a0
		_last_dir = dir


func _input(io: RefCounted, name: String, param: String, activator: Variant, _caller: Variant) -> bool:
	return _motion.order(self, io, name, param, activator)


## What pressing it would do now: "ready", "pressed" (a button still in, waiting to come out), "locked" or "".
func use_state() -> StringName:
	if mover == null or not alive or not mover.use:
		return &""
	if locked:
		return &"locked"
	if mover.kind in [GSMapMover.KIND_BUTTON, GSMapMover.KIND_HINGE_BUTTON] and _in and not mover.toggle:
		return &"pressed"
	return &"ready"


## A body used or touched it: a button presses, a door opens, and a use may shut it again; locked ones fire OnLockedUse.
## A touch never shuts a door: whoever stands in the open doorway still touches where it stood.
func touched(io: RefCounted, activator: Variant, use: bool) -> bool:
	if mover == null or not alive:
		return false
	if (use and not mover.use) or (not use and not mover.touch):
		return false
	if locked:
		fire(io, "OnUseLocked" if mover.kind.ends_with("button") else "OnLockedUse", activator)
		return true
	if mover.kind in [GSMapMover.KIND_BUTTON, GSMapMover.KIND_HINGE_BUTTON]:
		_press(io, activator)
	elif _to < 1.0 or use and (mover.toggle or mover.wait < 0.0):
		accept(io, "Toggle", "", activator, null)
	return true


## Whether a shot at it does anything: a button flagged "damage activates", or an OnDamaged that is linked.
# hot-script: rules whether bullets matter to it, once per mover at load
func hears_shots() -> bool:
	return (classname.to_lower().ends_with("button") and has_spawnflag(512)) \
			or links.any(func(link: Dictionary) -> bool: return link["output"] == "ondamaged")


## A shot at a button or door: fires OnDamaged, and a button flagged "damage activates" (512) is pressed.
func shot(io: RefCounted, amount: float, by: Variant) -> bool:
	if mover == null or not alive or amount <= 0.0:
		return false
	fire(io, "OnDamaged", by)
	if mover.kind in [GSMapMover.KIND_BUTTON, GSMapMover.KIND_HINGE_BUTTON] and has_spawnflag(512) and not locked:
		_press(io, by)
	return true


func _press(io: RefCounted, activator: Variant) -> void:
	_motion.press(self, io, activator)


func _move_to(io: RefCounted, target: float) -> void:
	_motion.move_to(self, io, target)


func _build_path() -> void:
	_corners = []
	_ring = false
	var cs: Array = []
	for c: Variant in mover.path():
		if (c as Dictionary).has("loop"):
			_ring = true
		else:
			cs.append(c)
	_cum = PackedFloat64Array()
	var total := 0.0
	var prev := Vector3.ZERO
	for i in cs.size():
		var p := GSMapMover._vec((cs[i] as Dictionary).get("at"))
		_corners.append(p)
		if i > 0:
			total += prev.distance_to(p)
		_cum.append(total)
		prev = p
	if _ring and _corners.size() > 1:
		total += prev.distance_to(_corners[0])
	_length = total
	_a0 = 0.0
	_v = 0.0


func _drive(io: RefCounted, dir: float, speed: float) -> void:
	_motion.drive(self, io, dir, speed)


func _apply(_io: RefCounted, key_: String, value: Variant, _tick: int) -> bool:
	match key_:
		"motion":
			var m: Array = value
			_from = float(m[0])
			_to = float(m[1])
			_t0 = int(m[2])
			_tt = float(m[3])
		"spin":
			var m: Array = value
			_a0 = float(m[0])
			_v = float(m[1])
			_t0 = int(m[2])
			_last_dir = float(m[3])
			_vf = float(m[4]) if m.size() > 4 else _v
			_acc = float(m[5]) if m.size() > 5 else 0.0
		"side":
			if not (value is float or value is int):
				return false
			var sv := float(value)
			if is_nan(sv) or is_inf(sv):
				return false
			if sv != 0.0:
				_side = signf(sv)
		"locked":
			locked = bool(value)
		"in":
			_in = bool(value)
		_:
			return false
	return true


func _bound() -> void:
	if node != null:
		_base = node.transform
		if mover != null and mover.kind == GSMapMover.KIND_PATH and _corners.size() > 0:
			_base = Transform3D(_base.basis, _base.origin - _corners[0])


## The mover's pose at [param tick] relative to its rest pose, in world space.
func pose_delta(tick: int, rate: int) -> Transform3D:
	if mover == null:
		return Transform3D.IDENTITY
	return _motion.pose(self, _travel_at(tick, rate))


## The one number the pose follows, in radians, metres or fraction open.
func _travel_at(tick: int, rate: int) -> float:
	return _motion.travel(self, tick, rate)


## gs-sim found body [param info] in the way for the [param n]th step in a row that it did not move. The box it
## tests is the whole model's: a rider between the parts of a hollow lift is in it and in nobody's way.
func _blocked(io: RefCounted, info: Dictionary, _n: int) -> void:
	_motion.blocked(self, io, info)


## A body that was blocked is out of the box again.
# hot-script: rules forgets who it hurt, once per body that gets free
func _freed(id: Variant) -> void:
	_press_on.forget(id)


func tick_view(io: RefCounted) -> void:
	_view(io)


func _view(io: RefCounted) -> void:
	io.show_mover(self)


func state() -> Dictionary:
	var s := super.state()
	s["locked"] = locked
	s["in"] = _in
	s["side"] = _side
	s["motion"] = [_from, _to, _t0, _tt]
	s["spin"] = [_a0, _v, _t0, _last_dir, _vf, _acc]
	return s
