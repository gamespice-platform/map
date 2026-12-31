class_name GSMapEffect
extends GSMapEntity

## The env_* effects (sprite, trail, glow, spotlight, laser, beam, spark, steam, fire, smoke stack,
## explosion, shake, fade, particle system).

const ONE_SHOT := ["env_explosion", "env_shake", "env_fade", "env_spark", "env_screenoverlay"]

var effect_kind := ""


func _configure() -> void:
	effect_kind = classname.to_lower().trim_prefix("env_")
	if effect_kind == "info_particle_system":
		effect_kind = "particles"
	# A spotlight starts lit by its "Start On" flag, not by StartDisabled (GSMapFx draws the same set).
	if classname.to_lower() == "point_spotlight":
		enabled = has_spawnflag(1)


func on_map_spawn(io: RefCounted) -> void:
	if not ONE_SHOT.has(classname.to_lower()):
		io.effect(effect_kind, self, enabled)
