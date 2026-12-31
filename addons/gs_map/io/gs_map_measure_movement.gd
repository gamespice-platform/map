class_name GSMapMeasureMovement
extends GSMapEntity

## logic_measure_movement: copies one entity's movement onto another. The runtime holds no
## positions, so it keeps the four names (which inputs can change) and tells the game through
## the [code]measure_movement[/code] event whenever the pairing or its enabled state changes.


func on_map_spawn(io: RefCounted) -> void:
	if enabled:
		_announce(io)


func pairing() -> Dictionary:
	return {"measure": key("measuretarget"), "measure_reference": key("measurereference"),
			"target": key("target"), "target_reference": key("targetreference"),
			"scale": key_float("targetscale", 1.0), "position": flag("shouldoutputposition")}


func _announce(io: RefCounted) -> void:
	io.event("measure_movement", {"entity": index, "on": true, "pairing": pairing()})
