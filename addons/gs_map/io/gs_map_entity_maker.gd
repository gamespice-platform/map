class_name GSMapEntityMaker
extends GSMapEntity

## env_entity_maker: ForceSpawn (and the ForceSpawnAt* inputs) asks the point_template its EntityTemplate key names for a
## copy of its set, with this entity as the maker, so the game's [code]template_spawn[/code] events carry [code]maker[/code]
## and the copies go where the maker stands; then fires OnEntitySpawned, or OnEntityFailedSpawn when no template has the name.
## ForceSpawnAtEntityOrigin also sends a [code]maker_at[/code] event with the entity named by its parameter, for a game
## that places the set there instead.
