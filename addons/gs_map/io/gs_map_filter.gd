class_name GSMapFilter
extends GSMapEntity

## filter_activator_name, filter_activator_class, filter_activator_team, filter_activator_tfteam, filter_damage_type and filter_multi.
## [method passes] answers for one body or hit described by an info dictionary ([code]name[/code], [code]class[/code], [code]team[/code], [code]damage_type[/code]); [code]TestActivator[/code] asks the same of an input's activator and fires [code]OnPass[/code] or [code]OnFail[/code].
## A key the host's info does not carry admits everyone and is counted in [member GSMapIO.unhandled] as [code]filter|<class>[/code], so a missing answer is visible, never a silent block.

const MAX_DEPTH := 4


func _input(io: RefCounted, name: String, _param: String, activator: Variant, _caller: Variant) -> bool:
	if name != "testactivator":
		return false
	var info: Dictionary = activator if activator is Dictionary else {"name": str(activator) if activator != null else ""}
	fire(io, "OnPass" if passes(io, info) else "OnFail", activator)
	return true


## True when [param info] passes this filter; [code]negated[/code] flips the answer.
func passes(io: RefCounted, info: Dictionary, depth: int = 0) -> bool:
	var match_: bool
	match classname.to_lower():
		"filter_activator_name":
			match_ = str(info.get("name", "")).matchn(key("filtername"))
		"filter_activator_class":
			match_ = str(info.get("class", "")).matchn(key("filterclass"))
		"filter_activator_team":
			if not info.has("team"):
				return _admit_unknown(io)
			match_ = int(info["team"]) == int(key("filterteam"))
		"filter_activator_tfteam":
			if not info.has("team"):
				return _admit_unknown(io)
			match_ = int(info["team"]) == int(key("teamnum"))
		"filter_damage_type":
			if not info.has("damage_type"):
				return _admit_unknown(io)
			match_ = int(info["damage_type"]) == int(key("damagetype"))
		"filter_multi":
			var any := key("filtertype") == "1"
			match_ = not any
			if depth < MAX_DEPTH:
				for i in range(1, 21):
					var nm := key("filter%02d" % i)
					if nm.is_empty():
						continue
					var sub: Array = io.find(nm)
					if sub.is_empty():
						continue
					var ok := entity_passes(io, sub[0], info, depth + 1)
					if any and ok:
						match_ = true
						break
					if not any and not ok:
						match_ = false
						break
		_:
			return _admit_unknown(io)
	return match_ != _negated()


## The Negated key: a number (1 flips) or the choice's text ("Disallow entities that match criteria" flips,
## "Allow entities that match criteria" does not).
func _negated() -> bool:
	var v := key("negated", "0").strip_edges()
	if v.is_valid_float():
		return v.to_float() != 0.0
	return v.to_lower().begins_with("disallow")


## True when this filter's answer depends on the body's team (a team filter, or a filter_multi holding one).
func team_based(io: RefCounted, depth: int = 0) -> bool:
	match classname.to_lower():
		"filter_activator_team", "filter_activator_tfteam":
			return true
		"filter_multi":
			if depth >= MAX_DEPTH:
				return false
			for i in range(1, 21):
				var nm := key("filter%02d" % i)
				if nm.is_empty():
					continue
				var sub: Array = io.find(nm)
				if not sub.is_empty() and sub[0] is GSMapFilter and (sub[0] as GSMapFilter).team_based(io, depth + 1):
					return true
	return false


func _admit_unknown(io: RefCounted) -> bool:
	var k := "filter|" + classname.to_lower()
	io.unhandled[k] = int(io.unhandled.get(k, 0)) + 1
	return true


## Any filter entity against [param info]: a [GSMapFilter] answers, another class admits everyone and is counted.
static func entity_passes(io: RefCounted, f: GSMapEntity, info: Dictionary, depth: int = 0) -> bool:
	if f is GSMapFilter:
		return (f as GSMapFilter).passes(io, info, depth)
	var k := "filter|" + f.classname.to_lower()
	io.unhandled[k] = int(io.unhandled.get(k, 0)) + 1
	return true
