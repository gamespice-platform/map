class_name GSMapGameRules
extends GSMapEntity

## The entities that hand an objective's outcome to the game: game_round_win, team_control_point, its master and round, and their DoD counterparts. The map asks through an input and the game hears a [code]round_win[/code], [code]point_owner[/code] or [code]point_locked[/code] event; it decides whether to follow. Teams are Source numbers, 2 and 3, 0 for nobody.
## The outputs of a capture or a win come from the game through [GSMapRound].

## The side a game_round_win names.
var team := 0


func _configure() -> void:
	team = int(key_float("teamnum", key_float("team")))
