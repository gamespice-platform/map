class_name GSMapTouchDoors
extends RefCounted

## Opens a map's touch doors (a mover with `touch`) for the bodies that overlap them, as a body walking in
## would, when [member GSMapWorld.touch_doors] is on: gs-sim runs them with the world's step.

## The native world reads these doors once, when the first bodies arrive.
var _read := false
var _native := GSSimTouchDoors.new()
