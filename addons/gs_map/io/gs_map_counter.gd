class_name GSMapCounter
extends GSMapEntity

## math_counter: a number with optional bounds; OutValue fires on every change, OnHitMax and
## OnHitMin when a bound is reached.

var value := 0.0
var _min := 0.0
var _max := 0.0
var _hit_max := false
var _hit_min := false


func _configure() -> void:
	_min = key_float("min")
	_max = key_float("max")
	value = key_float("startvalue")


func state() -> Dictionary:
	var s := super.state()
	s["value"] = value
	return s
