class_name GSMapSpawnStages
extends RefCounted

## Which info_player_teamspawn a side uses while the points change hands. A map puts spawns at the points along its line and expects only the ones of the farthest point a side holds to be used; a map in stages (team_control_point_round) names a stage for each instead.
## Runs once per round start and per capture, on the authority only. Teams are [GSMapRound]'s, points are entity indices.

const RED := 2
const BLUE := 3
## cpr_restrict_team_cap_win when neither side can win the stage by capturing.
const NOBODY_WINS := 1

var _spawns: Array[GSMapTeamSpawn] = []
var _points: Array[GSMapEntity] = []
var _by_name: Dictionary[String, GSMapEntity] = {}
var _stages: Array[GSMapEntity] = []
var _stage: GSMapEntity = null


func _init(io: GSMapIO) -> void:
	for e: GSMapEntity in io.entities:
		match e.classname.to_lower():
			"info_player_teamspawn":
				_spawns.append(e as GSMapTeamSpawn)
			"team_control_point":
				_points.append(e)
				_by_name[e.targetname.to_lower()] = e
			"team_control_point_round":
				_stages.append(e)
	_points.sort_custom(func(a: GSMapEntity, b: GSMapEntity) -> bool: return _number(a) < _number(b))
	_stages.sort_custom(_before)


## The map's team spawns, in entity order.
func spawns() -> Array[GSMapTeamSpawn]:
	return _spawns


## The name of the stage being played, "" on a map without stages.
func stage() -> String:
	return _stage.targetname if _stage != null else ""


## The entity of the stage being played, -1 on a map without stages.
func stage_index() -> int:
	return _stage.index if _stage != null else -1


## Sets every spawn for a round that starts. [param owners] is point entity -> team, a point it leaves out has its default owner.
func open(io: GSMapIO, owners: Dictionary[int, int] = {}) -> void:
	_stage = null
	if _stages.is_empty():
		# A spawn at a point is off until its point is the one in use.
		for s in _spawns:
			if _point_of(s) != null:
				s.assign(io, s.team, false)
	captured(io, owners)


## A point changed hands. In a map with stages nothing moves until the stage is won, as its own Enable and Disable wiring is in charge meanwhile; then both sides move on for good and the map hears it ([method GSMapRound.stage_won]).
func captured(io: GSMapIO, owners: Dictionary[int, int]) -> void:
	if not io.authoritative:
		return
	if _stages.is_empty():
		_follow_line(io, owners)
		return
	var now := _stage_now(owners)
	var was := _stage
	if was != null and _stages.find(now) <= _stages.find(was):
		return
	_stage = now
	_follow_stage(io, owners)
	if was != null:
		GSMapRound.stage_won(io, was, now, _owner(_stage_points(was)[0], owners) if not _stage_points(was).is_empty() else 0)


func _follow_line(io: GSMapIO, owners: Dictionary[int, int]) -> void:
	for team: int in [RED, BLUE]:
		var at := _farthest_held(team, owners)
		if at == null:
			continue
		for s in _spawns:
			var point := _point_of(s)
			if s.team == team and point != null:
				s.assign(io, team, point == at)


## From the side's own end of the line, the last point before one it does not hold that has spawns of its own; null when neither end is the side's.
func _farthest_held(team: int, owners: Dictionary[int, int]) -> GSMapEntity:
	if _points.is_empty():
		return null
	var line := _points.duplicate()
	if int(line[-1].key_float("point_default_owner")) == team:
		line.reverse()
	elif int(line[0].key_float("point_default_owner")) != team:
		return null
	var best: GSMapEntity = line[0]
	for p: GSMapEntity in line:
		if _owner(p, owners) != team:
			break
		if _spawns.any(func(s: GSMapTeamSpawn) -> bool: return s.team == team and _point_of(s) == p):
			best = p
	return best


func _follow_stage(io: GSMapIO, owners: Dictionary[int, int]) -> void:
	var here := _stage_points(_stage)
	for s in _spawns:
		var point := _point_of(s)
		if point != null and here.has(point):
			s.assign(io, _owner(point, owners), true)
		elif _names_stage(s, "round_bluespawn"):
			s.assign(io, BLUE, true)
		elif _names_stage(s, "round_redspawn"):
			s.assign(io, RED, true)
		else:
			s.assign(io, s.team, false)


## The first stage nobody has won yet, or the last one.
func _stage_now(owners: Dictionary[int, int]) -> GSMapEntity:
	for stage_ent in _stages:
		if not _won(stage_ent, owners):
			return stage_ent
	return _stages[-1]


func _won(stage_ent: GSMapEntity, owners: Dictionary[int, int]) -> bool:
	var cannot := int(stage_ent.key_float("cpr_restrict_team_cap_win"))
	var here := _stage_points(stage_ent)
	if cannot == NOBODY_WINS or here.is_empty():
		return here.is_empty()
	var holder := _owner(here[0], owners)
	return holder >= RED and holder != cannot and here.all(func(p: GSMapEntity) -> bool: return _owner(p, owners) == holder)


func _stage_points(stage_ent: GSMapEntity) -> Array[GSMapEntity]:
	var out: Array[GSMapEntity] = []
	for word in stage_ent.key("cpr_cp_names").to_lower().split(" ", false):
		if _by_name.has(word):
			out.append(_by_name[word])
	return out


func _names_stage(s: GSMapTeamSpawn, which: String) -> bool:
	return not _stage.targetname.is_empty() and s.key(which).to_lower() == _stage.targetname.to_lower()


func _point_of(s: GSMapTeamSpawn) -> GSMapEntity:
	return _by_name.get(s.key("controlpoint").to_lower())


func _owner(point: GSMapEntity, owners: Dictionary[int, int]) -> int:
	return owners.get(point.index, int(point.key_float("point_default_owner")))


func _number(point: GSMapEntity) -> float:
	return point.key_float("point_index")


## Higher priority first, then the map's order.
func _before(a: GSMapEntity, b: GSMapEntity) -> bool:
	var pa := a.key_float("cpr_priority")
	var pb := b.key_float("cpr_priority")
	return a.index < b.index if pa == pb else pa > pb
