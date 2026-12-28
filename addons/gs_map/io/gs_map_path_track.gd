class_name GSMapPathTrack
extends GSMapEntity

## path_track: a corner of a train's path. A disabled one (spawnflag 1, [code]DisablePath[/code]) ends the
## path there: a train stops at the corner before it, and starts on its next order once it is enabled.
## [GSMapMoverNode] asks as it reaches a corner and as it is told to move. Branch paths are not read.

const SF_DISABLED := 1


func _configure() -> void:
	if has_spawnflag(SF_DISABLED):
		enabled = false


func _input(io: RefCounted, name: String, _param: String, _activator: Variant, _caller: Variant) -> bool:
	match name:
		"enablepath":
			set_enabled(io, true)
		"disablepath":
			set_enabled(io, false)
		"togglepath":
			set_enabled(io, not enabled)
		_:
			return false
	return true


## True when the corner after number [param k] in direction [param dir] is a disabled path_track.
# hot-script: rules asked once as a train reaches a corner or is told to move
static func shut_after(io: RefCounted, mover: GSMapMover, k: int, dir: float) -> bool:
	var path := mover.path()
	var n := path.size() - (1 if not path.is_empty() and (path.back() as Dictionary).has("loop") else 0)
	if n < 2 or dir == 0.0:
		return false
	var next: Dictionary = path[posmod(k + int(signf(dir)), n)]
	var hits: Array = io.find(str(next.get("name", "")))
	return not hits.is_empty() and hits[0] is GSMapPathTrack and not (hits[0] as GSMapPathTrack).enabled


## The same for a train that stands [param at] metres along its path; false when it is between two corners.
# hot-script: rules asked once as a train is told to move
static func shut_from(io: RefCounted, mover: GSMapMover, corners: PackedFloat64Array, at: float, dir: float) -> bool:
	var k := corners.bsearch(at - 1.0e-4)
	return k < corners.size() and absf(corners[k] - at) <= 1.0e-4 and shut_after(io, mover, k, dir)
