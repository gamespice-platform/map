class_name GSMapGlass
extends StaticBody3D

# The mesh script chain's glass part, named directly: GSMapBspMesh builds these panes, so naming it here would
# keep both parsers alive.
const _MESH_GLASS := preload("res://addons/gs_map/bsp/mesh_parts/mesh_glass.gd")

## A breakable glass brush entity from a converted map: solid until its health runs out, then gone with a
## burst of shards. Built by [method GSMapBspMesh.build_breakables]. Server decides, clients follow.

## Health reached zero (or [method apply_broken] came from the host). [param at] is the hit point.
signal broken(at: Vector3, by: StringName)
## A pane took damage and survived.
signal damaged(remaining: float, by: StringName)

## The kind, a generic id of the converter's table (glass, glass_frosted).
@export var kind: StringName = &"glass"
@export var health: float = 1.0
## Whether this end decides breakage; false on a client.
@export var authoritative: bool = true
## Shards in the burst; 0 for none.
@export var shard_count: int = 16
## Played at the break point when set.
@export var break_sound: AudioStream = null

## The brush entity's model number in the map, the same on every peer.
var model: int = -1
## What is hidden when this breaks: the model's drawn node.
var visual: Node3D = null
## Material of the shards; the converter's glass look when null.
var shard_material: Material = null
var _default_shards: Material = null

## [code](amount, at, attacker) -> bool[/code], set by the map logic that owns this pane ([method GSMapWorld.bind_panes]):
## every hit goes there, and it says when the pane breaks.
var hurt_fn := Callable()

var _broken := false
## Health and layers of the whole pane, kept from the first hit on so [method mend] can bring it back.
var _whole: Array = []

## Every pane joins this group, so a game can find them all to follow their breaking.
const PANE_GROUP := &"gs_map_glass"


func _enter_tree() -> void:
	add_to_group(PANE_GROUP)
	if shard_count > 0 and shard_material == null:
		_default_shards = _MESH_GLASS.glass_material(kind)

## Group of a drawn glass model's node; a pane with no [member visual] finds its own by model number.
const VISUAL_GROUP := &"gs_map_glass_visual"


func is_broken() -> bool:
	return _broken


## Takes [param amount] off health on the authoritative end; breaks at zero. Returns whether it broke.
func hurt(amount: float, at: Vector3 = Vector3.ZERO, by: StringName = &"") -> bool:
	return GSSimMapIo.glass_hurt(self, amount, at, by, null)


## [method hurt] by a shot, whose [param attacker] the map logic hears of.
func shot(amount: float, at: Vector3, _direction: Vector3, attacker: Variant) -> bool:
	return GSSimMapIo.glass_hurt(self, amount, at, &"bullet", attacker)


## Gone without a sound or a shard: the map took it away.
func remove() -> void:
	GSSimMapIo.glass_remove(self)


## Breaks it outright without checking authority: the host's word, or a map's own trigger.
func apply_broken(at: Vector3 = Vector3.ZERO, by: StringName = &"") -> void:
	GSSimMapIo.glass_break(self, at, by)


## Whole again, as a round restart leaves it: solid, drawn and with its first health.
func mend() -> void:
	GSSimMapIo.glass_mend(self)


func describe() -> Dictionary:
	return {"model": model, "kind": kind, "health": health, "broken": _broken, "authoritative": authoritative}
