class_name GSMapTouchDoors
extends RefCounted

## Opens a map's touch doors (a mover with `touch`) for the bodies that overlap them, as a body walking in
## would: [member GSMapWorld.touch_doors] calls [method step] every tick.

## gs-sim's tick of the doors: bodies, boxes and the wait between touches; it calls [method GSMapIO.touch].
const NATIVE_CLASS := &"GSSimTouchDoors"
const NativeClass := preload("../core/gs_map_native.gd")

var _read := false
var _native: Object = NativeClass.make(NATIVE_CLASS, &"add_door", 209)


## Each body ({id, position (feet), radius, height, body}) overlapping a touch door's box touches it, once per
## [param interval] steps; [param now] counts them.
# native-twin: GSSimTouchDoors.step
func step(io: GSMapIO, bodies: Array, now: int, interval: int) -> void:  # perf-lint: allow untyped_array the list GSMapWorld.step is handed, passed on
	if _native == null or bodies.is_empty():
		return
	if not _read:
		_read_doors(io)
	_native.step(io, bodies, now, interval) # perf-lint: allow dynamic_call the library has no script type


func _read_doors(io: GSMapIO) -> void:
	_read = true
	for ent: GSMapEntity in io.entities:
		var e := ent as GSMapMoverNode
		if e == null or e.mover == null or not e.mover.touch or e.hit_half == Vector3.ZERO:
			continue
		var box := AABB(e.hit_frame.origin, Vector3.ZERO)
		for corner in 8:
			box = box.expand(e.hit_frame * Vector3(e.hit_half.x if corner & 1 else -e.hit_half.x,
				e.hit_half.y if corner & 2 else -e.hit_half.y, e.hit_half.z if corner & 4 else -e.hit_half.z))
		_native.add_door(e.index, box.grow(0.1))
