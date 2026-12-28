class_name GSMapSpawnRoom
extends GSMapEntity

## func_respawnroom: the team its door barriers let through. [code]SetTeam[/code] turns them round.

const OTHER: Dictionary[int, int] = {2: 3, 3: 2}

## The [GSMapTeamBarrier]s over this room's doors.
var barriers: Array[GSMapTeamBarrier] = []


func _input(io: RefCounted, name: String, param: String, _activator: Variant, _caller: Variant) -> bool:
	if name != "setteam":
		return false
	for b: GSMapTeamBarrier in barriers:
		b.aim(io, int(OTHER.get(param.to_int(), 0)))
	return true


func reset_keeps() -> PackedStringArray:
	return super.reset_keeps() + PackedStringArray(["barriers"])
