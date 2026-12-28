class_name GSMapTeamBarrier
extends GSMapEntity

## func_respawnroomvisualizer, func_team_wall and func_teamblocker: a body solid to one team. It sits on the layer the game
## keeps for that team ([GSMapWorld] options [code]layers.barrier_2[/code], [code]layers.barrier_3[/code]), so nothing is asked per tick.

## The engine's number of the team it stops: 2, 3, or 0 for nobody.
var stops := 0
## [member stops] as the map has it, which a round restart goes back to.
var first_stops := 0
## Physics layer bits by the team stopped.
var layer_of: Dictionary[int, int] = {}


## Takes what the converter read of it; [param layers] is [member layer_of].
func aim_first(team: int, layers: Dictionary[int, int]) -> void:
	stops = team
	first_stops = team
	layer_of = layers


## Makes it stop [param team] from now on, for clients too.
func aim(io: RefCounted, team: int) -> void:
	var next := team if team == 2 or team == 3 else 0
	if next == stops:
		return
	stops = next
	io.report_state(self, "stops", stops)


func _input(io: RefCounted, name: String, param: String, _activator: Variant, _caller: Variant) -> bool:
	if name != "setteam" or classname.to_lower() == "func_respawnroomvisualizer":
		return false
	aim(io, param.to_int())
	return true


func _apply(_io: RefCounted, key_: String, value: Variant, _tick: int) -> bool:
	if key_ != "stops":
		return false
	stops = int(value)
	return true


func _view_changed(_key: String, _value: Variant) -> void:
	if node is StaticBody3D:
		(node as StaticBody3D).collision_layer = int(layer_of.get(stops, 0)) if enabled and alive else 0


func state() -> Dictionary:
	var s := super.state()
	s["stops"] = stops
	return s


func reset_keeps() -> PackedStringArray:
	return super.reset_keeps() + PackedStringArray(["first_stops", "layer_of"])


func reset_round(io: RefCounted) -> void:
	super.reset_round(io)
	stops = first_stops
	_view_changed("stops", stops)
