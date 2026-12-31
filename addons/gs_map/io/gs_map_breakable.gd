class_name GSMapBreakable
extends GSMapEntity

## func_breakable, func_breakable_surf and a breakable prop_physics: health, damage from the game ([method
## GSMapIO.hurt]), and a break that fires OnBreak, hides the model and lets it go.

const MATERIALS: PackedStringArray = ["glass", "wood", "metal", "flesh", "concrete", "tile", "computer",
		"unbreakable_glass", "rock", "web"]

var health := 0.0
var max_health := 0.0
var broken := false
## Source's material number as a name; [code]unbreakable_glass[/code] takes no damage.
var material := "glass"
## Damage under this is ignored (minhealthdmg).
var min_damage := 0.0
## Set by the game when the break is its own to render ([code]effect(kind, entity, on)[/code] still fires).
var glass: GSMapGlass = null

var _damage_blocked := false
## Where the hit that broke it landed; the shards start there.
var _hit_at := Vector3.ZERO


func _configure() -> void:
	var mi := int(key_float("material"))
	material = MATERIALS[mi] if mi >= 0 and mi < MATERIALS.size() else "glass"
	health = key_float("health")
	if classname.to_lower() == "func_breakable_surf" and health <= 0.0:
		health = 1.0
	max_health = health
	min_damage = key_float("minhealthdmg")
	_damage_blocked = has_spawnflag(1) or material == "unbreakable_glass"


## Takes a manifest [code]breakables[/code] record: its health (the map's, else 1) and material.
func set_record(rec: Dictionary) -> void:
	if key("health").is_empty() or key_float("health") <= 0.0:
		health = float(rec.get("health", health))
		max_health = health
	if rec.get("material") != null and key("material").is_empty():
		var mi := int(rec["material"])
		material = MATERIALS[mi] if mi >= 0 and mi < MATERIALS.size() else material
	_damage_blocked = has_spawnflag(1) or material == "unbreakable_glass"


## Reads health and material for a prop from the game's model table ([code]{health, material}[/code]).
func set_propdata(data: Dictionary) -> void:
	if key_float("health") <= 0.0 and float(data.get("health", 0.0)) > 0.0:
		health = float(data["health"])
		max_health = health
	if data.has("material"):
		material = str(data["material"])


func on_map_spawn(io: RefCounted) -> void:
	if io.propdata_fn.is_valid() and classname.to_lower().begins_with("prop_physics") and not key("model").is_empty():
		var d: Variant = io.propdata_fn.call(key("model"))
		if d is Dictionary:
			set_propdata(d)


func reset_keeps() -> PackedStringArray:
	return super.reset_keeps() + PackedStringArray(["glass", "material", "max_health", "min_damage", "_damage_blocked"])


func reset_round(io: RefCounted) -> void:
	super.reset_round(io)
	health = max_health
	if glass != null:
		glass.mend()


## Whether damage can break it at all.
func is_breakable() -> bool:
	return alive and not broken and health > 0.0 and not _damage_blocked


## Damage from the game; the authority only. Returns true when it broke.
func hurt(io: RefCounted, amount: float, at: Vector3 = Vector3.ZERO, by: Variant = null) -> bool:
	return io._clock.breakable_hurt(io, self, amount, at, by)


func _input(io: RefCounted, name: String, param: String, activator: Variant, _caller: Variant) -> bool:
	return io._clock.breakable_input(io, self, name, param, activator)


func _apply(_io: RefCounted, key_: String, value: Variant, _tick: int) -> bool:
	match key_:
		"health":
			health = float(value)
		"broken":
			if broken and not bool(value) and glass != null:
				glass.mend()
			broken = bool(value)
		_:
			return false
	return true


func _bound() -> void:
	if glass != null:
		glass.authoritative = false


func _view_changed(key_: String, value: Variant) -> void:
	GSSimMapIo.breakable_view(self, key_, value)


func state() -> Dictionary:
	var s := super.state()
	s["health"] = health
	s["broken"] = broken
	return s
