class_name GSMapPush
extends GSMapEntity

## trigger_push: the volume's direction and speed, which SetPushSpeed and SetPushDirection change.
## [GSMapVolumes] hands the push to [member GSMapIO.move_fn] as a [Vector3] (m/s) each step a
## body is inside.

## Unit direction, Godot axes.
var direction := Vector3.ZERO
## Metres a second.
var speed := 0.0


func velocity() -> Vector3:
	return direction * speed
