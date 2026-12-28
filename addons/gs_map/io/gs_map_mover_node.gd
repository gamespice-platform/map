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
## The last two poses [method pose_delta] worked out, keyed by travel, side and path: the volumes hung from a
## mover, its push and the game's carry ask for the same pose or the one a tick before, several times a tick.
## [member _pose_gen] changes when the path or the record does, so a key never outlives what the pose came from.
var _pose_gen := 0
var _memo_f0 := NAN
var _memo_s0 := NAN
var _memo_g0 := -1
var _memo_p0 := Transform3D.IDENTITY
var _memo_f1 := NAN
var _memo_s1 := NAN
var _memo_g1 := -1
var _memo_p1 := Transform3D.IDENTITY


## Gives the entity its record; the starting pose and a train's path are read from it.
func set_mover(m: GSMapMover) -> void:
	mover = m
	motion_rev += 1
	_pose_gen += 1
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
	if _to == _from or _tt <= 0.0:
		return _to
	var step := float(tick - _t0) / float(rate) / _tt
	var d := absf(_to - _from)
	if step >= d:
		return _to
	return _from + signf(_to - _from) * step


## A spinner's angle in radians at [param tick].
func angle_at(tick: int, rate: int) -> float:
	var dt := float(tick - _t0) / float(rate)
	if _acc <= 0.0 or _vf == _v:
		return _a0 + _v * dt
	var dv := _v - _vf
	var tr := absf(dv) / _acc
	if dt >= tr:
		return _a0 + _vf * tr + dv * 0.5 * tr + _v * (dt - tr)
	return _a0 + _vf * dt + signf(dv) * _acc * dt * dt * 0.5


## A spinner's angular velocity in rad/s at [param tick], on its ramp up or down.
func spin_velocity_at(tick: int, rate: int) -> float:
	if _acc <= 0.0:
		return _v
	return move_toward(_vf, _v, _acc * float(tick - _t0) / float(rate))


## A train's distance along its path (metres) at [param tick].
func path_at(tick: int, rate: int) -> float:
	return _wrap(_a0 + _v * float(tick - _t0) / float(rate))


## Where a train's path point is at [param s] metres along it, in the map's own coordinates.
func path_point(s: float) -> Vector3:
	var n := _corners.size()
	if n == 0:
		return Vector3.ZERO
	if n == 1:
		return _corners[0]
	var ss := _wrap(s)
	var segs := n if _ring else n - 1
	for i in segs:
		var a: float = _cum[i]
		var b: float = _cum[i + 1] if i + 1 < _cum.size() else _length
		if ss <= b or i == segs - 1:
			var p0: Vector3 = _corners[i]
			var p1: Vector3 = _corners[(i + 1) % n]
			return p0.lerp(p1, clampf((ss - a) / (b - a), 0.0, 1.0) if b > a else 0.0)
	return _corners[n - 1]


## True for a [code]func_tanktrain[/code]: it turns to face its path as it runs; a track train keeps its orientation.
func turns_with_path() -> bool:
	return mover != null and mover.kind == GSMapMover.KIND_PATH and mover.classname == "func_tanktrain"


## A tank train's heading (radians about up) at [param s] metres along its path, relative to its heading at the start.
## A corner is turned over [constant TANK_TURN_M] metres either side of it.
func path_yaw(s: float) -> float:
	var n := _corners.size()
	if n < 2:
		return 0.0
	var segs := n if _ring else n - 1
	var ss := _wrap(s)
	var i := segs - 1
	for k in segs:
		if ss <= (_cum[k + 1] if k + 1 < _cum.size() else _length):
			i = k
			break
	var a: float = _cum[i]
	var b: float = _cum[i + 1] if i + 1 < _cum.size() else _length
	var cur := _seg_heading(i, n)
	var half := minf(TANK_TURN_M, (b - a) * 0.5)
	var out := cur
	if half > 0.0:
		if ss > b - half and (_ring or i < segs - 1):
			out = lerp_angle(cur, _seg_heading((i + 1) % segs, n), (ss - (b - half)) / (2.0 * half))
		elif ss < a + half and (_ring or i > 0):
			out = lerp_angle(_seg_heading((i - 1 + segs) % segs, n), cur, 0.5 + (ss - a) / (2.0 * half))
	return wrapf(out - _seg_heading(0, n), -PI, PI)


func _seg_heading(i: int, n: int) -> float:
	var d: Vector3 = _corners[(i + 1) % n] - _corners[i]
	return atan2(d.x, d.z) if absf(d.x) + absf(d.z) > 0.0001 else 0.0


func on_map_spawn(io: RefCounted) -> void:
	if mover == null:
		return
	if mover.kind == GSMapMover.KIND_PATH and float(mover.record.get("start_speed", 0.0)) > 0.0:
		_drive(io, 1.0, float(mover.record["start_speed"]))
	_view(io)


func reset_keeps() -> PackedStringArray:
	return super.reset_keeps() + PackedStringArray(["mover", "hit_frame", "hit_half", "motion_rev", "_base", "_cum", "_corners", "_ring",
			"_length", "_pose_gen", "_memo_g0", "_memo_g1"])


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
	if mover == null:
		return false
	match mover.kind:
		GSMapMover.KIND_SPIN:
			return _spin_input(io, name, param)
		GSMapMover.KIND_PATH:
			return _path_input(io, name, param, activator)
		GSMapMover.KIND_BUTTON, GSMapMover.KIND_HINGE_BUTTON:
			if name == "press":
				_press(io, activator)
				return true
	match name:
		"open":
			_open(io, activator)
		"close":
			_close(io, activator)
		"toggle":
			if _to >= 1.0:
				_close(io, activator)
			else:
				_open(io, activator)
		"lock":
			_set_locked(io, true)
		"unlock":
			_set_locked(io, false)
		"setposition":
			_move_to(io, clampf(param.to_float(), 0.0, 1.0))
		"setspeed":
			_set_speed(io, param.to_float())
		"__arrive":
			if int(param) == _gen:
				_arrived(io, activator)
		"__autoclose":
			if int(param) == _gen and _to > 0.0:
				if not mover.kind.ends_with("button"):
					fire(io, "OnClose", null)
				_move_to(io, 0.0)
		_:
			return false
	return true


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
	if locked:
		fire(io, "OnUseLocked", activator)
		return
	if _in and mover.toggle:
		_in = false
		io.report_state(self, "in", false)
		_move_to(io, 0.0)
		return
	if _in:
		return
	_in = true
	io.report_state(self, "in", true)
	fire(io, "OnPressed", activator)
	_move_to(io, 1.0)


func _open(io: RefCounted, activator: Variant) -> void:
	if locked or _to >= 1.0:
		return
	if mover.open_dir == 0 and fraction_at(io.now, io.rate) <= 0.0:
		var opener: Variant = _position_of(activator)
		if opener is Vector3 and (opener as Vector3).is_finite():
			var side := mover.side_away_from(opener)
			if side != _side:
				_side = side
				io.report_state(self, "side", side)
	fire(io, "OnOpen", activator)
	_move_to(io, 1.0)


## Where an activator stands (map metres): a Vector3, a Node3D, or a body dictionary with [code]position[/code].
static func _position_of(activator: Variant) -> Variant:
	if activator is Vector3:
		return activator
	if activator is Node3D:
		return (activator as Node3D).global_position
	if activator is Dictionary and (activator as Dictionary).get("position") is Vector3:
		return (activator as Dictionary)["position"]
	return null


func _close(io: RefCounted, activator: Variant) -> void:
	if locked or _to <= 0.0:
		return
	fire(io, "OnClose", activator)
	_move_to(io, 0.0)


func _set_locked(io: RefCounted, on: bool) -> void:
	if locked != on:
		locked = on
		io.report_state(self, "locked", on)


func _set_speed(io: RefCounted, units_per_second: float) -> void:
	if units_per_second <= 0.0 or mover == null:
		return
	var full := absf(mover.degrees) if mover.kind in [GSMapMover.KIND_HINGE, GSMapMover.KIND_HINGE_BUTTON] else mover.distance
	var per_second := units_per_second if full == absf(mover.degrees) else units_per_second * 0.0254
	if full <= 0.0:
		return
	var f := fraction_at(io.now, io.rate)
	_tt = full / per_second
	_start_move(io, f, _to)


func _move_to(io: RefCounted, target: float) -> void:
	_start_move(io, fraction_at(io.now, io.rate), target)


func _start_move(io: RefCounted, from: float, target: float) -> void:
	_from = from
	_to = target
	_t0 = io.now
	_gen += 1
	var ticks := 0
	if _tt > 0.0:
		ticks = int(ceil(absf(_to - _from) * _tt * float(io.rate) - 1.0e-6))
	io.schedule_self(self, "__arrive", str(_gen), float(ticks) / float(io.rate))
	io.report_state(self, "motion", [_from, _to, _t0, _tt])


func _arrived(io: RefCounted, activator: Variant) -> void:
	if _to >= 1.0:
		fire(io, "OnFullyOpen" if not mover.kind.ends_with("button") else "OnIn", activator)
		var button := mover.kind.ends_with("button")
		if not mover.toggle and (mover.wait >= 0.0 if button else mover.wait > 0.0):
			io.schedule_self(self, "__autoclose", str(_gen), mover.wait)
	else:
		fire(io, "OnFullyClosed" if not mover.kind.ends_with("button") else "OnOut", activator)
		if _in:
			_in = false
			io.report_state(self, "in", false)


func _spin_input(io: RefCounted, name: String, param: String) -> bool:
	var top := mover.spin_rate()
	match name:
		"start":
			_spin(io, absf(top) * _last_dir)
		"stop":
			_spin(io, 0.0)
		"toggle":
			_spin(io, 0.0 if _v != 0.0 else absf(top) * _last_dir)
		"reverse":
			_last_dir = -_last_dir
			_spin(io, -_v if _v != 0.0 else 0.0)
		"setspeed":
			_spin(io, clampf(param.to_float(), 0.0, 1.0) * absf(top) * _last_dir)
		_:
			return false
	return true


func _spin(io: RefCounted, rate_rad: float) -> void:
	_a0 = angle_at(io.now, io.rate)
	_vf = spin_velocity_at(io.now, io.rate)
	_t0 = io.now
	_v = rate_rad
	io.report_state(self, "spin", [_a0, _v, _t0, _last_dir, _vf, _acc])


func _build_path() -> void:
	_pose_gen += 1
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


func _max_speed() -> float:
	return mover.speed if mover.speed > 0.0 else float(mover.record.get("start_speed", 0.0))


func _wrap(s: float) -> float:
	if _length <= 0.0:
		return 0.0
	return fposmod(s, _length) if _ring else clampf(s, 0.0, _length)


func _path_input(io: RefCounted, name: String, param: String, activator: Variant) -> bool:
	var top := _max_speed()
	match name:
		"startforward", "resume":
			_drive(io, 1.0, top)
		"startbackward":
			_drive(io, -1.0, top)
		"stop", "toggle":
			_drive(io, _last_dir, 0.0 if name == "stop" or _v != 0.0 else top)
		"setspeed":
			_drive(io, _last_dir, top * clampf(param.to_float(), 0.0, 1.0))
		"setspeeddir", "setspeeddiraccel":
			_drive(io, signf(param.to_float()) if param.to_float() != 0.0 else _last_dir, top * minf(absf(param.to_float()), 1.0))
		"setspeedreal":
			_drive(io, _last_dir, maxf(param.to_float() * 0.0254, 0.0))
		"teleporttopathtrack":
			var at := _corner_distance(param)
			if at < 0.0:
				return true
			_a0 = at
			_t0 = io.now
			_drive(io, _last_dir, absf(_v))
		"__pass":
			if int(param.get_slice(":", 0)) == _gen:
				_passed(io, int(param.get_slice(":", 1)), activator)
		_:
			return false
	return true


func _corner_distance(corner_name: String) -> float:
	for i in _corners.size():
		if str((mover.path()[i] as Dictionary).get("name", "")).to_lower() == corner_name.strip_edges().to_lower():
			return _cum[i]
	return -1.0


func _drive(io: RefCounted, dir: float, speed: float) -> void:
	_a0 = path_at(io.now, io.rate)
	_t0 = io.now
	if speed > 0.0:
		_last_dir = dir
	_v = 0.0 if GSMapPathTrack.shut_from(io, mover, _cum, _a0, dir) else dir * speed
	_gen += 1
	_schedule_pass(io)
	io.report_state(self, "spin", [_a0, _v, _t0, _last_dir])


func _schedule_pass(io: RefCounted) -> void:
	if _v == 0.0 or _corners.size() < 2:
		return
	var s := _a0
	var best := -1
	var best_d := INF
	var n := _corners.size()
	for k in n + (1 if _ring else 0):
		var c: float = _cum[k] if k < n else _length
		var d := (c - s) * signf(_v)
		if d > 1.0e-6 and d < best_d:
			best_d = d
			best = k
	if best < 0:
		return
	var ticks := int(ceil(best_d / absf(_v) * float(io.rate) - 1.0e-6))
	io.schedule_self(self, "__pass", "%d:%d" % [_gen, best], float(maxi(ticks, 1)) / float(io.rate))


func _passed(io: RefCounted, k: int, activator: Variant) -> void:
	var n := _corners.size()
	var corner: Dictionary = mover.path()[k % n]
	_a0 = path_at(io.now, io.rate)
	_t0 = io.now
	for e: GSMapEntity in io.find(str(corner.get("name", ""))):
		e.fire(io, "OnPass", self)
		break
	var at_end := not _ring and ((_v > 0.0 and k == n - 1) or (_v < 0.0 and k == 0))
	if at_end or GSMapPathTrack.shut_after(io, mover, k, _v):
		_a0 = _length if k >= n else _cum[k]
		_v = 0.0
		io.report_state(self, "spin", [_a0, _v, _t0, _last_dir])
		return
	if corner.has("speed") and float(corner["speed"]) > 0.0:
		_v = signf(_v) * float(corner["speed"])
	_gen += 1
	_schedule_pass(io)
	io.report_state(self, "spin", [_a0, _v, _t0, _last_dir])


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
	var f := _travel_at(tick, rate)
	if f == _memo_f0 and _side == _memo_s0 and _pose_gen == _memo_g0:
		return _memo_p0
	if f == _memo_f1 and _side == _memo_s1 and _pose_gen == _memo_g1:
		return _memo_p1
	var pose := _pose_at(f)
	_memo_f1 = _memo_f0
	_memo_s1 = _memo_s0
	_memo_g1 = _memo_g0
	_memo_p1 = _memo_p0
	_memo_f0 = f
	_memo_s0 = _side
	_memo_g0 = _pose_gen
	_memo_p0 = pose
	return pose


## The pose for travel [param f] ([method _travel_at]: a spinner's angle, a train's distance, a door's fraction).
func _pose_at(f: float) -> Transform3D:
	match mover.kind:
		GSMapMover.KIND_SPIN:
			return _about(mover.origin, Basis(mover.axis.normalized(), f))
		GSMapMover.KIND_PATH:
			var c0: Vector3 = _corners[0] if _corners.size() > 0 else Vector3.ZERO
			if turns_with_path():
				return Transform3D(Basis.IDENTITY, path_point(f) - c0) * _about(c0, Basis(Vector3.UP, path_yaw(f)))
			return Transform3D(Basis.IDENTITY, path_point(f) - c0)
		_:
			if not mover.is_animatable():
				return Transform3D.IDENTITY
			var t := mover.transform_at(f, _side)
			if mover.kind == GSMapMover.KIND_HINGE or mover.kind == GSMapMover.KIND_HINGE_BUTTON:
				return _about(mover.origin, t.basis)
			return Transform3D(Basis.IDENTITY, t.origin)


static func _about(pivot: Vector3, b: Basis) -> Transform3D:
	return Transform3D(b, pivot - b * pivot)


## The one number the pose at [param tick] follows: a spinner's angle, a train's distance, otherwise the fraction open.
func _travel_at(tick: int, rate: int) -> float:
	match mover.kind:
		GSMapMover.KIND_SPIN:
			return angle_at(tick, rate)
		GSMapMover.KIND_PATH:
			return path_at(tick, rate)
	return fraction_at(tick, rate)


## gs-sim found body [param info] in the way for the [param n]th step in a row that it did not move. The box it
## tests is the whole model's: a rider between the parts of a hollow lift is in it and in nobody's way.
func _blocked(io: RefCounted, info: Dictionary, _n: int) -> void:
	var n := _press_on.count(node, info)
	if n == 0:
		return
	var dmg := key_float("dmg")
	if dmg > 0.0 and _press_on.may_hurt(io, info["id"]):
		io.damage(info.get("body"), dmg, "crush", self)
	if n != BLOCK_TICKS:
		return
	var opening := _to >= 1.0
	fire(io, "OnBlockedOpening" if opening else "OnBlockedClosing", info.get("body"))
	if mover.kind in [GSMapMover.KIND_SLIDE, GSMapMover.KIND_HINGE, GSMapMover.KIND_PLAT] and mover.wait >= 0.0:
		_move_to(io, 0.0 if opening else 1.0)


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
