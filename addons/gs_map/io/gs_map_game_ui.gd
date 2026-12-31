class_name GSMapGameUi
extends GSMapEntity

## game_ui: Activate hands one player's controls to the map.

const BUTTONS := {"forward": "Forward", "back": "Back", "left": "MoveLeft", "right": "MoveRight", "attack": "Attack", "attack2": "Attack2"}
const FREEZE := 32
const HIDE_WEAPON := 64
const USE_DEACTIVATES := 128
const JUMP_DEACTIVATES := 256

## Who holds the controls: whatever the game passed as the activator, or null.
var player: Variant = null
var active := false
var _held := {}
var _axes := Vector2.ZERO


## The buttons the holder has down now (names in [constant BUTTONS], plus [code]use[/code] and [code]jump[/code]); call each tick.
func feed(io: RefCounted, held: Dictionary) -> void:
	io._clock.feed(io, self, held)


func release(io: RefCounted) -> void:
	if not active:
		return
	active = false
	io.event("ui_active", {"entity": index, "on": false, "player": player, "freeze": false, "hide_weapon": false})
	fire(io, "PlayerOff", player)
	player = null
