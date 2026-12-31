class_name GSMapTonemap
extends GSMapEntity

## env_tonemap_controller: SetAutoExposureMin/Max and SetBloomScale keep the value and send a [code]tonemap[/code] event
## ([code]{entity, name, setting, value}[/code]) for a game that has an environment to adjust. Its other inputs stay
## unlisted. [member values] is read back by [code]setting[/code].

var values: Dictionary = {}
