class_name GSMapLoadSteps
extends RefCounted

## Puts gs-map's sliced builds on the busy bar with no game code: a public [code]*_async[/code] build given a
## [GSFrameSlice] with no progress stage reports under [constant GSLoadProgress.MAP] ("Building the map N of M") and
## ends the stage when it returns. A slice whose caller named a stage keeps it, and a nested build (attach_async's
## mesh build) leaves the stage to the outer one.
##
##     var claimed := GSMapLoadSteps.claim(slice)
##     var out = await _body_async(slice)
##     GSMapLoadSteps.release(slice, claimed)


## Gives [param slice] the map stage when it has none; true when this call set it (pass that to [method release]).
static func claim(slice: GSFrameSlice) -> bool:
	if slice == null or slice.stage != &"":
		return false
	slice.stage = GSLoadProgress.MAP
	return true


## Ends the map stage and clears it from [param slice] when [param claimed] (the slice may be reused for other work).
static func release(slice: GSFrameSlice, claimed: bool) -> void:
	if not claimed or slice == null:
		return
	slice.finish()
	slice.stage = &""
