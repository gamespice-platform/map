class_name GSMapTeamSpawn
extends GSMapEntity

## info_player_teamspawn: a place one side comes back at. The map switches it with Enable and Disable, [GSMapSpawnStages] with the points a side holds; either way the game hears [code]team_spawn[/code] and asks [method side].

## Source team number, 0 for nobody.
var team := 0


func _configure() -> void:
	team = int(key_float("teamnum"))


## The team that may use it now, 0 for none.
# hot-script: rules who may use a spawn, asked when a point or stage changes
func side() -> int:
	return team if alive and enabled else 0


## Gives it to [param to] and turns it on or off. True when that changed who may use it.
# hot-script: rules once per spawn when a point or stage changes
func assign(io: RefCounted, to: int, on: bool) -> bool:
	var before := side()
	team = to
	set_enabled(io, on)
	return side() != before


func _enabled_changed(io: RefCounted, _on: bool) -> void:
	io.event("team_spawn", {"entity": index, "team": side()})
