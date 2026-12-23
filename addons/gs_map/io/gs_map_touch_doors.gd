class_name GSMapTouchDoors
extends RefCounted

## Opens a map's touch doors (a mover with `touch`) for the bodies that overlap them, as a body walking in
## would: [member GSMapWorld.touch_doors] calls [method step] every tick.

## Off: every body is held against every door in script, as without gs-sim's [code]GSSimVolumes[/code].
static var native := true

var _index := PackedInt32Array()
var _box: Array[AABB] = []
var _read := false
## The step a body last touched a door, by [code]Vector2i(door, row of the body's id)[/code].
var _touched: Dictionary[Vector2i, int] = {}
var _rows: Dictionary[Variant, int] = {}
var _feet := PackedVector3Array()
var _heights := PackedFloat32Array()
var _radii := PackedFloat64Array()
## [code]GSSimVolumes[/code] holding the doors' boxes grown by [member _grown], or null; asked for once.
var _native: Object = null
var _native_asked := false
var _grown := -1.0


## Each body ({id, position (feet), radius, height, body}) overlapping a touch door's box touches it, once per
## [param interval] steps; [param now] counts them.
func step(io: GSMapIO, bodies: Array, now: int, interval: int) -> void:  # perf-lint: allow untyped_array the list GSMapWorld.step is handed, passed on
	if not _read:
		_read_doors(io)
	if _box.is_empty() or bodies.is_empty():
		return
	var widest := _pack(bodies)
	var doors := _near(widest)
	if doors.is_empty():
		return
	for i in bodies.size():
		var radius := _radii[i]
		var reach := AABB(_feet[i] - Vector3(radius, 0.0, radius), Vector3(radius * 2.0, _heights[i], radius * 2.0))
		for d in doors:
			if not _box[d].intersects(reach):
				continue
			var info: Dictionary = bodies[i]  # perf-lint: allow untyped_array a body record, read only on a touch
			var key := Vector2i(d, _row_of(info["id"]))
			if now - int(_touched.get(key, -interval)) >= interval:
				_touched[key] = now
				var _result := io.touch(_index[d], info.get("body"))


## The bodies' feet, heights and radii as columns; returns the widest radius.
func _pack(bodies: Array) -> float:  # perf-lint: allow untyped_array the list step() is handed, passed on
	var count := bodies.size()
	_feet.resize(count)
	_heights.resize(count)
	_radii.resize(count)
	var widest := 0.0
	var i := 0
	for info: Dictionary in bodies:
		_feet[i] = info["position"]
		_heights[i] = float(info.get("height", 1.8))
		_radii[i] = float(info.get("radius", 0.35))
		widest = maxf(widest, _radii[i])
		i += 1
	return widest


## The doors some body may touch, in map order: one native call against boxes grown by the widest body, or all of
## them. [method step] runs the exact test on what this names.
func _near(widest: float) -> PackedInt32Array:
	if not _native_asked:
		_native_asked = true
		if ClassDB.class_exists(&"GSSimVolumes"):
			var made: Object = ClassDB.instantiate(&"GSSimVolumes")
			if made != null and made.has_method(&"touched"):  # perf-lint: allow dynamic_call once a map, an older library lacks it
				_native = made
	if _native == null or not native:
		return _all()
	if widest > _grown:
		_grown = widest
		_native.clear()
		for box in _box:
			_native.add_box(box.grow(widest + 0.1))
	return _native.touched(_feet, _heights)


func _all() -> PackedInt32Array:
	var out := PackedInt32Array()
	for d in _box.size():
		out.append(d)
	return out


func _row_of(id: Variant) -> int:
	if not _rows.has(id):
		_rows[id] = _rows.size()
	return _rows[id]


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
		_index.append(e.index)
		_box.append(box.grow(0.1))
