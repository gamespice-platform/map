class_name GSMapViewControl
extends GSMapEntity

## point_viewcontrol: Enable and Disable send a [code]view_control[/code] event for the game's camera
## ([code]enabled[/code], the camera's [code]at[/code], [code]target[/code] to look at, [code]moveto[/code] path,
## [code]fov[/code], [code]freeze[/code] from spawnflag 4, the activator). A finite [code]wait[/code] (no spawnflag 8)
## ends the view by itself after that many seconds; ending fires OnEndFollow. Nothing is drawn or moved here.

var _active := false
