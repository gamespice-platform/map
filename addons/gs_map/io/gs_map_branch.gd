class_name GSMapBranch
extends GSMapEntity

## logic_branch: a boolean; Test fires OnTrue or OnFalse.

var value := false


func _configure() -> void:
	value = flag("initialvalue")


func state() -> Dictionary:
	var s := super.state()
	s["value"] = value
	return s
