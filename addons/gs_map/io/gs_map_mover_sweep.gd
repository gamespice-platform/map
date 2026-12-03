class_name GSMapMoverSweep
extends RefCounted

## Where a [GSMapMoverNode]'s push box can be over its whole travel, so a step can skip a mover nobody is near
## without working out its poses. Every pose keeps the box centre within [member off] metres of [member centre] (a
## rotation about the pivot, a slide along its travel); [member off] is negative for a train, whose path has no such
## bound. [member stretch] bounds how much the box frame's basis stretches a vector (1 for a rotation), for the
## world-space distance culls. Found again whenever the mover or its box changes ([method bound]).

var centre := Vector3.ZERO
var off := -1.0
var stretch := 1.0
var _frame := Transform3D.IDENTITY
var _dirty := true


func invalidate() -> void:
	_dirty = true


## Finds the bound for [param mover] pushing with a box at [param frame], unless it is already known.
func bound(mover: GSMapMover, frame: Transform3D) -> void:
	if not _dirty and frame == _frame:
		return
	_dirty = false
	_frame = frame
	stretch = stretch_of(frame.basis)
	var o := frame.origin
	if mover.kind == GSMapMover.KIND_PATH:
		off = -1.0
	elif mover.kind == GSMapMover.KIND_SPIN or mover.kind == GSMapMover.KIND_HINGE \
			or mover.kind == GSMapMover.KIND_HINGE_BUTTON:
		# Turned about the pivot (an inanimate hinge stays put, which this also bounds).
		centre = mover.origin
		off = o.distance_to(mover.origin) + 0.01
	elif mover.is_animatable():
		var travel := mover.direction * mover.distance
		centre = o + travel * 0.5
		off = travel.length() * 0.5 + 0.01
	else:
		centre = o
		off = 0.01


## Whether any body could ride or be pushed by the box in some pose: the widest of the two distance culls in
## [method GSMapMoverNode.push_bodies], grown by how far the box centre can travel. True for a train.
func any_near(feet_of: PackedVector3Array, height_of: PackedFloat32Array, radius_of: PackedFloat32Array,
		reach: float, ride: float, pushes: bool) -> bool:
	if off < 0.0:
		return true
	for i in feet_of.size():
		var r := radius_of[i]
		var far := 0.0
		if ride > 0.0:
			far = stretch * (reach + r + ride + 0.06)
		if pushes:
			far = maxf(far, stretch * (reach + r * 1.415 + 0.01) + height_of[i] + 0.05)
		far += off
		if feet_of[i].distance_squared_to(centre) <= far * far:
			return true
	return false


## An upper bound on how far [param b] stretches any vector: 1 (plus rounding) for a rotation, else its Frobenius norm.
static func stretch_of(b: Basis) -> float:
	if b.orthonormalized().is_equal_approx(b):
		return 1.0001
	return sqrt(b.x.length_squared() + b.y.length_squared() + b.z.length_squared())
