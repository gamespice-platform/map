class_name GSMapPathTrack
extends GSMapEntity

## path_track: a corner of a train's path. A disabled one (spawnflag 1, [code]DisablePath[/code]) ends the
## path there: a train stops at the corner before it, and starts on its next order once it is enabled.
## [GSMapMoverNode] asks as it reaches a corner and as it is told to move. Branch paths are not read.

const SF_DISABLED := 1


func _configure() -> void:
	if has_spawnflag(SF_DISABLED):
		enabled = false
