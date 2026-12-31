[![Map - GameSpice addon](https://raw.githubusercontent.com/gamespice-platform/map/main/docs/banner.png)](https://moddingcommunity.com/a/21-gs-map)

Maps as content, not as builds. One Godot game can carry a hundred maps and switch between them under live players. GameSpice Map gives you a map catalogue, a rotation with a cooldown, a time limit with rock-the-vote, nominations and voting, a loader that turns a map into a scene, and tools for drawing converted BSP maps. Part of TMC's open source [**GameSpice**](https://gamespice.net) collection (MIT licence).

Requires Godot 4.7+.

> gs-map is a [GameSpice](https://gamespice.net) addon, MIT licensed, built with Claude Code. Test it with `examples/map_selftest.tscn`. Every map in [Zee's Games](https://zeesgames.com) goes through it on live servers, so it runs under real players.

## In game

Fatal Contact's map list and arenas go through this addon.

| ![map picker for a solo or hosted match](https://raw.githubusercontent.com/zees-games/game-fatal-contact/main/docs/screenshots/play_solo.jpg) | ![a built-in arena from above](https://raw.githubusercontent.com/zees-games/game-fatal-contact/main/docs/screenshots/map_overview.jpg) |
| --- | --- |
| Fatal Contact: map picker for a solo or hosted match | Fatal Contact: a built-in arena from above |

## Why

The obvious way to ship a hundred maps is a hundred Godot projects: a hundred export pipelines, a hundred copies of every addon, and a player who downloads a whole game to try one map. Here a map is an id, a version, a scene path and optionally a content pack. The server switches between them, the client fetches the one it needs, and a leaderboard can span all of them.

## Install / Getting started

Copy `addons/gs_map/` and [GameSpice Core](https://github.com/gamespice-platform/core)'s `addons/gs_core/` into your project and enable gs-map under **Project > Project Settings > Plugins**.

```bash
git clone https://github.com/gamespice-platform/map
cp -r map/addons/gs_map your-project/addons/   # then enable the plugin (copy gs_core too)
```

[GameSpice Cloud](https://github.com/gamespice-platform/cloud) (to fetch delivered maps) and [GameSpice Timer](https://github.com/gamespice-platform/timer) (zones) are optional and found at run time.

## What it does

| Feature | State |
| --- | --- |
| Map catalogue and changing map in one process (`GSMapSession`) | Works |
| Change the map for every connected peer (`GSMapSyncHost`, `GSMapSyncClient`) | Works |
| Rotation with cooldown, voting, time limit and rock-the-vote | Works |
| Read a converted map and build the playable world (`GSMapBspMesh`, `GSMapWorld`) | Works |
| Doors, buttons, lifts, triggers and output links (`GSMapIO`) | Works |
| Visibility culling and occluders | Works |
| Per-map settings files (`GSMapConfig`) | Works |
| Navigation data for doors and teleports (`GSMapNavLinks`) | Works |

## Quick start

```gdscript
var session := GSMapSession.new()
session.world_ref = GSNodeRef.of_path(^"../World")
add_child(session)

session.load_catalogue("res://maps/catalogue.json")

session.changing.connect(func(_from, _to): timer_manager.set_zones(null))
session.changed.connect(func(map, _world):
    if session.zones_json != "":
        var zones := GSTimerZoneSet.from_json(session.zones_json)
        if zones.ok:
            timer_manager.set_zones(zones.value)
)

await session.change_to(&"surf_beginner")
```

`catalogue.json`:

```json
{
  "format": 1,
  "maps": [
    {
      "id": "surf_beginner",
      "version": "1.0.0",
      "name": "Surf Beginner",
      "kind": "surf",
      "tier": 1,
      "scene": "res://maps/surf_beginner/map.tscn",
      "zones": "res://maps/surf_beginner/zones.json"
    },
    {
      "id": "surf_tidewater",
      "version": "2.1.0",
      "kind": "surf",
      "tier": 6,
      "content": "surf_pack_2024",
      "scene": "res://packs/surf_pack_2024/tidewater/map.tscn"
    }
  ]
}
```

The second map is delivered: its scene lives in a GameSpice Cloud pack that is fetched and mounted before the scene loads.

A game whose maps are published one pack per map lists them in its descriptor's `maps:` as pinned `<owner>/<map id>@<version>` keys, and GameSpice Server returns them as `GSGameManager.current_maps()`. `GSMapCatalogue.add_delivered(key, scene)` turns each into a delivered map, using the last part of the content id as the id a player types:

```gdscript
for key in server.games.current_maps():
    catalogue.add_delivered(key, "map.tscn")
```

## Parts

| Piece | What it does | More |
| --- | --- | --- |
| `GSMapSession`, catalogue | Loads the catalogue and changes the map in one process. | [docs/content.md](docs/content.md) |
| `GSMapSyncHost`, `GSMapSyncClient` | Change the map for every connected peer. | [docs/changing.md](docs/changing.md) |
| `GSMapRotation`, `GSMapVote`, `GSMapTimeLimit` | Next-map choice, voting, time limit and rock-the-vote. | [docs/rotation.md](docs/rotation.md) |
| `GSMapSurfaces` | A photo material per surface kind, mapped in world space so code-built boxes need no UVs. | [docs/surfaces.md](docs/surfaces.md) |
| `GSMapBrush` | Map-building solids as data. | [docs/brushes.md](docs/brushes.md) |
| `GSMapBspMesh`, `GSMapWorld` | Read a converted map and build the playable world. | below |
| `GSMapIO`, entities | Doors, buttons, lifts, triggers and their output links. | [docs/io.md](docs/io.md), [docs/brush-entities.md](docs/brush-entities.md) |
| `GSMapNavLinks` | Closed doors and teleports as data for a navigation bake or an AI. | [docs/nav-links.md](docs/nav-links.md) |
| `GSMapVisibility`, `GSOccluderBaker`, `GSAreaPortal` | Draw only what can be seen. | [docs/visibility.md](docs/visibility.md), [docs/culling.md](docs/culling.md) |
| `GSMapConfig` | Per-map settings files. | [docs/map-config.md](docs/map-config.md) |

## A converted map, from files to a drawn world

A converted map is a prefix: `<prefix>.json` (the manifest), `<prefix>.bin` (geometry, lightmaps, visibility), usually `<prefix>.doc.json` (entities and links) and `<prefix>.coverage.json`. `examples/bsp_mesh/fixture.json` and `fixture.bin` are a tiny one to start from. The converter, [GameSpice Map Convert](https://github.com/gamespice-platform/map-convert), writes real ones.

```gdscript
# `world` is a GSMapBspMesh, read from the prefix (the path without ".json").
var loaded := GSMapBspMesh.load_prefix("res://examples/bsp_mesh/fixture")
if not loaded.ok:
    push_error(str(loaded.error))
    return
var world: GSMapBspMesh = loaded.value

# 1. The playable world: geometry, props, doors, triggers, collision and the map's environment.
var surfaces := GSMapSurfaces.new()
var material_for := surfaces.world_material_for(world, "res://examples/bsp_mesh")   # folder the textures sit in
var built := GSMapWorld.build(world, {"material_for": material_for})
if not built.ok:
    return
var dw: GSMapWorld = built.value
add_child(dw)

# 2. Draw only what the camera can see. If the map has no visibility data it is drawn whole.
var vis := GSMapVisibility.new()
add_child(vis)
vis.setup(world, dw.visual)

# 3. Lightmapped maps only: baked light drives the sky and ambient. Returns null otherwise.
GSMapLitWorld.attach(dw, world, environment, lamps)
```

`examples/bsp_world_shot.gd` is this flow with a camera: `tools/screenshot.sh gs-map out.png --scene res://examples/bsp_world_shot.tscn`, with `--world=<prefix>`. `world.build_node()` alone gives just the mesh tree if you want to place everything yourself.

`tools/prop_audit.gd` checks that no converted world has a library prop that failed to load or would be invisible but solid. Run it on the path a game reaches the worlds by: `godot --headless --path . -s res://tools/prop_audit.gd -- <worlds dir>...`. It exits 1 on a problem; `--allow-proxied` accepts maps drawn with box proxies.

When a converted map is wrong, fix the converter or its rule tables and regenerate. Do not patch the output ([docs/converter-v2.md](docs/converter-v2.md)).

### Maps that share art

A converted map that names a shared art slice (`licence.store_pack`, see [docs/content.md](docs/content.md#shared-stores-as-gs-cloud-slices)) needs two lines in the game's loader between reading the world and building it. A scoreboard or map screen should show the credit line (CC-BY asks for it):

```gdscript
var cloud: Object = GSRegistry.get_service(&"gs_cloud_client")
var licence: Dictionary = world.manifest.get("licence", {})
await GSMapStore.ensure(licence, cloud)                 # download and mount the slice once
GSMapStore.apply(licence, cloud, surfaces, world)       # before world_material_for / build_node
var credits := GSMapCredits.line(world.manifest)        # "Map by X | Art: A, B"; GSMapCredits.works(manifest) is the full list
```

## Rotation and voting

```gdscript
session.rotation.mode = GSMapRotation.Mode.RANDOM
session.rotation.cooldown = 5          # recently played maps kept off the menu (default 5)

var vote := GSMapVote.new()
vote.nominate(&"surf_tidewater")
vote.begin(session.catalogue, session.rotation.pool(player_count), session.current)
vote.cast_vote(player_id, &"surf_tidewater")

var winner := vote.finish()
if winner != null:
    session.rotation.set_next(winner.id)
```

## Ending a map

```gdscript
session.map_seconds = 1800.0          # default: half an hour
session.time_limit.rtv_fraction = 0.6 # default: 60% of players end it early

session.map_over.connect(func(map, reason):
    # The session says the map is over. What happens next is yours.
    await session.change_to(session.rotation.choose(player_count).id)
)

session.advance(delta)                       # once per simulated tick
session.rock_the_vote(player_id, player_count)   # when somebody types !rtv
```

## Changing the map for everybody

`GSMapSession` changes the map in one process. `GSMapSyncHost` and `GSMapSyncClient` change it for every connected peer: announce, fetch, ready, then load, over any transport you give a `send_fn`.

```gdscript
var host := GSMapSyncHost.new()
host.session = session
host.send_fn = func(peer: int, payload: Dictionary) -> void: link.send_to(peer, payload)
add_child(host)

host.admit_peer(peer_id)                   # as each client joins; it is told the current map
await host.change_to(&"surf_tidewater")    # announce, wait for peers, swap, tell them to load
```

On the client, pass whatever arrives to `GSMapSyncClient.handle(payload)`. A host may say which map, never what the map is: a map the client does not have must be delivered content. A game whose maps are data read by one scene in its own build lists that scene in `trusted_template_scenes`. See [docs/changing.md](docs/changing.md#template-scenes) for what that allows.

## Drawing only what can be seen

A converted map keeps its precomputed visibility data (clusters, the potentially visible set, area portals) and gets occluders from its large solid brushes. `GSMapVisibility` shows only the chunks and props the camera's cluster can see, and closes area portals when their doors shut. `mode` is `OFF`, `PVS`, `OCCLUDERS` or `BOTH` (default). A map without the data is drawn whole. Details and measurements are in [docs/visibility.md](docs/visibility.md).

A hand-built level gets the same from `GSOccluderBaker` (large walls and floors become occluder quads) and `GSAreaPortal` (a doorway that hides the room behind it while the door is shut). See [docs/culling.md](docs/culling.md). Both are opt-in.

## Documentation

[docs/README.md](docs/README.md) indexes the design notes: why the catalogue is not the rotation, the order a map change must happen in, and why the loader reaches GameSpice Cloud through the registry.

- [`docs/brush-entities.md`](docs/brush-entities.md): The converter's doors, buttons, lifts, triggers and output links as manifest data, and GSMapEntities reading them.
- [`docs/brushes.md`](docs/brushes.md): GSMapBrush: map-building solids as data, convex collision, UVs in metres.
- [`docs/cfg-layout.md`](docs/cfg-layout.md): Design for task cfg-layout-split.
- [`docs/changing.md`](docs/changing.md): The order of a change, the five-message sync protocol and its rules, game vs map changes, the commands, what a host may name, template scenes,...
- [`docs/content.md`](docs/content.md): Why one game with many maps, GSMapDef, the catalogue, reaching GameSpice Cloud through the registry, zones as text.
- [`docs/converter-v2.md`](docs/converter-v2.md): The next converter: a lossless store of each source map, a replacement layer with a coverage report, the entity-class library and the I/O runtime,...
- [`docs/culling.md`](docs/culling.md): Culling for a hand-built level without BSP: what Godot 4.7 does natively, GSOccluderBaker, GSAreaPortal, measurements.
- [`docs/fidelity-audit.md`](docs/fidelity-audit.md): Every source BSP's gameplay fidelity: entity classes implemented / approximated / ignored / unknown, each loss as a finding, per-map numbers, how...
- [`docs/history.md`](docs/history.md): The bugs, and how each looked.
- [`docs/io.md`](docs/io.md): GSMapIO: the queue, the tick, delays and fire-once counts, the logic classes, the loop guard, a game's handlers and callables, recorded commands,...
- [`docs/load-threads.md`](docs/load-threads.md): map_load_threads: which load stages run on workers, why the output is identical, where the load time goes, how a game binds the cvar.
- [`docs/map-config.md`](docs/map-config.md): GSMapConfig: per-map settings files with wildcards, the whitelist, applying on load and restoring on the next map, and the converter's starter file.
- [`docs/nav-links.md`](docs/nav-links.md): GSMapNavLinks: closed doors and teleports with their openers, as data for a navigation bake or an AI.
- [`docs/rotation.md`](docs/rotation.md): The rotation's cooldown and seed, GSMapVote, GSMapTimeLimit, map_over, hibernation.
- [`docs/surfaces.md`](docs/surfaces.md): GSMapSurfaces: a material per surface kind, world-space triplanar, loaded by path for packs, sizes and credits; see-through generics and...
- [`docs/visibility.md`](docs/visibility.md): GSMapVisibility: the converter's precomputed visibility and occluders, culling by the camera's cluster, area portals and doors, the no-holes test,...

## Testing

```bash
godot --headless --path . --import
godot --headless --path . res://examples/map_selftest.tscn
```

## Used by

### Zee's Games

Zee's Games is a collection of games I made on GameSpice, for demonstration and for fun. They show what the platform can do, and they run on live servers you can join. Anybody can create games on GameSpice, and each addon is its own repository and can be used separately from the games and from the rest of GameSpice.

These games include it:

- [Fatal Contact](https://zeesgames.com/fatal-contact)
- [Airdrift](https://zeesgames.com/airdrift)
- [Playlot](https://zeesgames.com/playlot)
- [Hungario](https://zeesgames.com/hungario)
- [Buses From Hell](https://zeesgames.com/buses-from-hell)
- [Smash Copter](https://zeesgames.com/smash-copter)
- [Zombie Zone](https://zeesgames.com/zombie-zone)
- [Hide n Seek](https://zeesgames.com/hide-n-seek)
- [Prop Hunt](https://zeesgames.com/prop-hunt)
- [Murder Mystery](https://zeesgames.com/murder-mystery)
- [Deathrun](https://zeesgames.com/deathrun)
- [Wipeout](https://zeesgames.com/wipeout)
- [Dangerous Delivery](https://zeesgames.com/dangerous-delivery)
- [Look At Me](https://zeesgames.com/look-at-me)

The whole collection is at [zeesgames.com](https://zeesgames.com).

## Credits

| Asset | Author / source | Licence |
| --- | --- | --- |
| 28 photographic PBR surface materials, one per surface kind | Lennart Demes and contributors, [ambientCG](https://ambientcg.com) (asset ids and pages in [CREDITS.md](addons/gs_map/surfaces/CREDITS.md)) | CC0 1.0 |

## Status

GameSpice is still a big work in progress and in active development. A lot of it works, but it is not ready yet.

GameSpice and the games built on it are now over 1.5 million lines of code as a whole. There is a lot to it, and that is a big part of why things take time. It is developed by one person right now, [gamemann](https://github.com/gamemann).

Expect rough edges and breaking changes. No dates are promised. Report problems on the [issue tracker](https://github.com/gamespice-platform/map/issues).

## Licence

MIT. See [LICENSE](LICENSE).
