class_name GSMapFilter
extends GSMapEntity

## filter_activator_name, filter_activator_class, filter_activator_team, filter_activator_tfteam, filter_damage_type and filter_multi.
## [method passes] answers for one body or hit described by an info dictionary ([code]name[/code], [code]class[/code], [code]team[/code], [code]damage_type[/code]); [code]TestActivator[/code] asks the same of an input's activator and fires [code]OnPass[/code] or [code]OnFail[/code].
## A key the host's info does not carry admits everyone and is counted in [member GSMapIO.unhandled] as [code]filter|<class>[/code], so a missing answer is visible, never a silent block.

const NativeClass := preload("../core/gs_map_native.gd")

## gs-sim's class for every filter's answer, made with the first filter.
static var _native: Object = NativeClass.make(&"GSSimMapFilter", &"passes", 385)


func _input(io: RefCounted, name: String, _param: String, activator: Variant, _caller: Variant) -> bool:
	if name != "testactivator":
		return false
	var info: Dictionary = activator if activator is Dictionary else {"name": str(activator) if activator != null else ""}
	fire(io, "OnPass" if passes(io, info) else "OnFail", activator)
	return true


## True when [param info] passes this filter; [code]negated[/code] flips the answer.
func passes(io: RefCounted, info: Dictionary, depth: int = 0) -> bool:
	return _native == null or _native.passes(self, io, info, depth)


## True when this filter's answer depends on the body's team (a team filter, or a filter_multi holding one).
func team_based(io: RefCounted, depth: int = 0) -> bool:
	return _native != null and _native.team_based(self, io, depth)


## Any filter entity against [param info]: a [GSMapFilter] answers, another class admits everyone and is counted.
static func entity_passes(io: RefCounted, f: GSMapEntity, info: Dictionary, depth: int = 0) -> bool:
	if f is GSMapFilter:
		return (f as GSMapFilter).passes(io, info, depth)
	var k := "filter|" + f.classname.to_lower()
	io.unhandled[k] = int(io.unhandled.get(k, 0)) + 1
	return true
