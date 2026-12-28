class_name GSMapConstraint
extends GSMapEntity

## phys_ballsocket, phys_hinge, phys_constraint, phys_lengthconstraint, phys_slideconstraint: Break fires OnBreak once,
## sends a [code]constraint_break[/code] event and, when a [Joint3D] is bound, lets its bodies go. No other input.

var broken := false
## The joint's two bodies as built, so a round restart ties them again.
var _ends: Array[NodePath] = []


func _input(io: RefCounted, name: String, _param: String, activator: Variant, _caller: Variant) -> bool:
	match name:
		"break":
			if not broken:
				broken = true
				_release()
				io.event("constraint_break", {"entity": index, "name": targetname, "classname": classname})
				fire(io, "OnBreak", activator)
				io.report_state(self, "broken", true)
		_:
			return false
	return true


func state() -> Dictionary:
	var st := super.state()
	if broken:
		st["broken"] = true
	return st


func _apply(_io: RefCounted, key: String, value: Variant, _tick: int) -> bool:
	if key != "broken":
		return false
	broken = bool(value)
	if broken:
		_release()
	else:
		_tie()
	return true


func _release() -> void:
	if node is Joint3D:
		if _ends.is_empty():
			_ends = [(node as Joint3D).node_a, (node as Joint3D).node_b]
		(node as Joint3D).node_a = NodePath()
		(node as Joint3D).node_b = NodePath()


func _tie() -> void:
	if node is Joint3D and _ends.size() == 2:
		(node as Joint3D).node_a = _ends[0]
		(node as Joint3D).node_b = _ends[1]


func reset_keeps() -> PackedStringArray:
	return super.reset_keeps() + PackedStringArray(["_ends"])


func reset_round(io: RefCounted) -> void:
	super.reset_round(io)
	_tie()
