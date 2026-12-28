class_name GSMapShotBody
extends AnimatableBody3D

## The body of a brush whose map logic listens for bullets (a button pressed by damage, a door with OnDamaged). A game's
## shot code finds [method hurt] and [method is_broken] on it as on a [GSMapGlass] pane and needs no lookup of its own.

## The [GSMapIO] the hit goes to, and the entity's index there.
var io: RefCounted = null
var index := -1


## Tells the map logic of a hit from a side that is not known; the authority only.
func hurt(amount: float, at: Vector3 = Vector3.ZERO, _by: StringName = &"") -> bool:
	return shot(amount, at, Vector3.ZERO, null)


## Tells the map logic of [param attacker]'s hit; the authority only.
func shot(amount: float, at: Vector3, _direction: Vector3, attacker: Variant) -> bool:
	return io != null and bool(io.hurt(index, amount, at, attacker))


## It never gives way, so a round stops here.
func is_broken() -> bool:
	return false
