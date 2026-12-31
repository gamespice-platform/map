class_name GSMapCompare
extends GSMapEntity

## logic_compare: holds a value and a comparison value; Compare fires OnLessThan, OnEqualTo,
## OnNotEqualTo or OnGreaterThan.

var value := 0.0
var against := 0.0


func _configure() -> void:
	value = key_float("initialvalue")
	against = key_float("comparevalue")


func state() -> Dictionary:
	var s := super.state()
	s["value"] = value
	return s
