class_name GSMapRelay
extends GSMapEntity

## logic_relay: Trigger fires OnTrigger (once only with spawnflag 1); CancelPending drops the
## delayed outputs it queued, which a timed sequence uses to restart.

var _spent := false


func on_map_spawn(io: RefCounted) -> void:
	fire(io, "OnSpawn", null)


func state() -> Dictionary:
	var s := super.state()
	s["spent"] = _spent
	return s
