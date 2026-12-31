class_name GSMapTemplate
extends GSMapEntity

## point_template: ForceSpawn makes a copy of each named template entity (Template01..16) and fires
## OnEntitySpawned for the set. The copies keep their names (preserve-names, spawnflag 2) or take a
## numbered suffix, and their outputs and parent that name another entity of the set follow the suffix; the game places geometry from the [code]template_spawn[/code] event ([code]maker[/code] is the entity that asked, -1 when an output did: a maker puts the copies at itself).

var _copies := 0
