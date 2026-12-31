class_name GSMapSoundscape
extends GSMapEntity

## env_soundscape and its proxy/triggerable variants: a named ambience that a player within [member radius]
## hears.

## Source units; -1 covers the whole map.
var radius := 128.0:
	set(v):
		if v != radius:
			radius = v
			state_rev += 1
var scape := ""
## True for env_soundscape_triggerable, which a player must be told to hear (inputs only).
var triggerable := false
## Body ids a [GSMapTriggerSoundscape] has put inside, which hear a triggerable scape wherever they stand.
## Whoever writes it adds one to [member GSMapEntity.state_rev].
var listeners: Dictionary = {}
var _heard := false:
	set(v):
		if v != _heard:
			_heard = v
			state_rev += 1


func _configure() -> void:
	radius = key_float("radius", 128.0)
	scape = key("soundscape")
	triggerable = classname.to_lower() == "env_soundscape_triggerable"


## The soundscape name the game should play: a proxy uses the one it points at.
func resolved_name(io: RefCounted) -> String:
	return GSSimMapVolumes.sound_name(io, self)


## Named positions (metres) the soundscape's sounds are placed at.
func positions(io: RefCounted) -> Array[Vector3]:
	return GSSimMapVolumes.sound_positions(io, self)


## Whether [param at] (metres) is inside the radius, or body [param id] was put inside by a trigger_soundscape.
func covers(io: RefCounted, at: Vector3, id: Variant = null) -> bool:
	if triggerable and listeners.has(id):
		return true
	if triggerable and not _heard:
		return false
	return radius < 0.0 or at.distance_to(origin(io)) <= radius * io.unit_scale





func _input(_io: RefCounted, name: String, _param: String, _activator: Variant, _caller: Variant) -> bool:
	match name:
		"startplay", "play":
			_heard = true
			return true
		"stopplay":
			_heard = false
			return true
	return false
