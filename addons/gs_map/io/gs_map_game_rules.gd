class_name GSMapGameRules
extends GSMapEntity

## The entities that hand an objective's outcome to the game: game_round_win, team_control_point, its master and round, and their DoD counterparts. The map asks through an input and the game hears a [code]round_win[/code], [code]point_owner[/code] or [code]point_locked[/code] event; it decides whether to follow. Teams are Source numbers, 2 and 3, 0 for nobody.
## The outputs of a capture or a win come from the game through [GSMapRound].

## The side a game_round_win names.
var team := 0


func _configure() -> void:
	team = int(key_float("teamnum", key_float("team")))


func _input(io: RefCounted, name: String, param: String, activator: Variant, _caller: Variant) -> bool:
	match name:
		"roundwin":
			fire(io, "OnRoundWin", activator)
			_won(io, team)
		"setteam":
			team = int(param)
		"setwinner", "setwinnerandforcecaps":
			_won(io, int(param))
		"setowner":
			io.event("point_owner", {"entity": index, "name": targetname, "team": int(param)})
		"setlocked":
			io.event("point_locked", {"entity": index, "name": targetname, "locked": int(param) != 0})
		_:
			return false
	return true


func _won(io: RefCounted, side: int) -> void:
	io.event("round_win", {"entity": index, "name": targetname, "team": side})
