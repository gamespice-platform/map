class_name GSMapPhysbox
extends GSMapBreakable

## func_physbox: a brush that is a physics object. [GSMapWorld] gives its model a [RigidBody3D] (convex
## hulls, the drawn meshes riding on it) and binds it with [method bind_body]; the authority simulates it and
## a client keeps it frozen.

var body: RigidBody3D = null
var motion := true
var _wake_damage := 0.0
var _pose_sent := Transform3D()
var _pose_tick := -1000000
var _pose_target := Transform3D()
var _has_target := false
## Where the body stood when it was bound; a round restart puts it back.
var _home := Transform3D.IDENTITY


func _configure() -> void:
	super._configure()
	_wake_damage = maxf(key_float("damagetoenablemotion"), key_float("forcetoenablemotion"))
	motion = _wake_damage <= 0.0
	animated = true


## Takes the world's rigid body for this model; mass follows [code]massscale[/code].
func bind_body(rb: RigidBody3D, authoritative: bool) -> void:
	body = rb
	_home = rb.transform
	rb.mass = maxf(key_float("massscale", 1.0), 0.01) * rb.mass
	_apply_motion(authoritative)


func reset_keeps() -> PackedStringArray:
	return super.reset_keeps() + PackedStringArray(["body", "_home", "_pose_sent", "_pose_tick", "_pose_target", "_has_target"])


func reset_round(io: RefCounted) -> void:
	super.reset_round(io)
	if body == null:
		return
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.transform = _home
	_apply_motion(io.authoritative)


func _apply_motion(authoritative := true) -> void:
	if body == null:
		return
	body.freeze = not (motion and authoritative)
	body.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC


## Authority: reports a moved body's pose (tenth of a second apart, and once more when it stops).
## Client: eases the frozen body toward the last pose received.
func tick_view(io: RefCounted) -> void:
	io._clock.physbox_view(io, self)


static func _pose_array(t: Transform3D) -> Array:
	var q := t.basis.get_rotation_quaternion()
	return [t.origin.x, t.origin.y, t.origin.z, q.x, q.y, q.z, q.w]


func _apply(io: RefCounted, key_: String, value: Variant, tick: int) -> bool:
	if key_ == "pose":
		if not value is Array or (value as Array).size() != 7:
			return false
		var a: Array = value
		_pose_target = Transform3D(Basis(Quaternion(float(a[3]), float(a[4]), float(a[5]), float(a[6])).normalized()),
				Vector3(float(a[0]), float(a[1]), float(a[2])))
		if not _has_target and body != null:
			body.transform = _pose_target
		_has_target = true
		return true
	if key_ == "motion":
		motion = bool(value)
		_apply_motion(io.authoritative)
		return true
	return super._apply(io, key_, value, tick)


func state() -> Dictionary:
	var s := super.state()
	s["motion"] = motion
	if body != null:
		s["pose"] = _pose_array(body.transform)
	return s
