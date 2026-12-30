class_name GSMapTouchDoors
extends RefCounted

## Opens a map's touch doors (a mover with `touch`) for the bodies that overlap them, as a body walking in
## would, when [member GSMapWorld.touch_doors] is on: gs-sim runs them with the world's step.

## gs-sim's tick of the doors: bodies, boxes and the wait between touches; it calls [method GSMapIO.touch].
const NATIVE_CLASS := &"GSSimTouchDoors"
const NativeClass := preload("../core/gs_map_native.gd")

var _read := false
var _native: Object = NativeClass.make(NATIVE_CLASS, &"add_door", 209)


## The doors, handed over once, before the first tick that has bodies.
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
