extends RefCounted

## GameSpice Map's API level. The rule for bumping it is on [GSAddonApi]. LEVEL rises by one for anything a game
## could call that did not exist before. OLDEST is raised to LEVEL when something a game could have called is
## removed or changes meaning, because every pack built before that no longer compiles against this addon.

# 1: everything before this file existed (absent means 1). 2: GSMapDef.from_content_key and GSMapCatalogue.add_delivered. 3: a relative scene given to either is resolved onto the pack's mount. 4: GSMapSurfaces, the surface-kind material library (and its textures in surfaces/).

# 22: GSMapDef.profile, GSMapRotationFile.profile_changed, GSMapConfig.apply_values (per-map mode/cfg profiles). 23: GSMapLocalMaps (raw convert folders under res://addons/maps and user://maps, offered as "(local)").
# 24: GSMapLocalMaps zips (entry_in_zip, zip_cache) and drag-and-drop (accept_dropped, watch_drops, DROP_ROOT); GSMapDrawnWorld option original_textures.
# 25: GSMapSurfaces.shrink_textures_headless (default on): headless, a kind's textures load as 4x4 downsamples.

# 26: GSMapDropIntake (window, exe and --map-path drops, game acceptors, loud refusal); GSMapLocalMaps.zip_max_files, entry_within, zip_problem.
# 27: decal surface records ("decal": kind) drawn alpha-blended and depth-biased: GSMapBspMesh.DECAL_LOOKS, decal_material, decal_texture, is_decal_material, decal_depth_bias.
# 28: GSMapVpk (VPK v1/v2 directory-tree reader, CRC-checked), GSMapVtf (VTF to Image, VMT keys, material names) and GSMapVpkWriter (test fixtures) in source/: a player's own Source install read locally, never shipped.

# 29: GSMapDocDrop (the document-pack drop acceptor for games whose maps are JSON documents: a file, folder or zip; write_doc, lines).
# 30: GSMapDropIntake.config_prefixes, option_takes_value, paths_in, strip_config_args, config_takes_value (a game's own config options are never dropped paths).
# 31: GSMapBoxBatch (opaque static boxes of one material per cell drawn as one ArrayMesh; skip callable; skipped headless).

# 32: GSMapBoxBatch.build `coarse` (a second pass folds boxes alone in their cell into a coarser cell; default off).
# 33: GSMapStore.events.art_problem, META_ART_PROBLEM, ACTION_CLEAR: art that cannot fit the browser storage is refused before download (needs gs-cloud 34 make_room) and shown to the player.
# 34: GSMapBspMesh.build_props_async reads the library models (imported scenes and glTF parses) on loader threads across frames; it no longer blocks on them.
# 35: GSMapDocCache (a process-wide cache of what a game made of each unchanged map document file: a catalogue listing, a refusal).
# 36: GSMapShapeChunks (a static body's many shapes split across part bodies of per_body_default, 256: freeing one body of n shapes is O(n^2) in Godot); GSMapWorld's world-model static hulls use it.
# 37: GSMapDocCache.load_doc (the shared catalogue loader: read, parse, make, cache, warn on a refusal, copy out).
# 38: GSMapLoadSteps; the sliced builds (GSMapWorld.build_async, GSMapDrawnWorld.attach_async, build_node_async, build_props_async) report GSLoadProgress.MAP steps on a slice with no stage (needs gs-core 57).
# 39: GSMapSlicedBuild (world, drawn, slices, slice_ms, --map_slice_ms): a game's build sliced behind its closed load gate, one frame otherwise.
# 40: GSMapWorld option defer_draw, draw_pending, draw_deferred, draw_deferred_async, deferred_drawn; GSMapSlicedBuild.defers, world_draw; GSMapBspMesh.attach_model_meshes: only a world's meshes sliced, its logic and collision built at once.
# 41: GSMapFilter handles filter_activator_tfteam (TeamNum, Negated as a number or its choice text); a hurt volume behind a team filter never hurts a body with no team.
# 42: GSMapBoxWorld, the box map every box-map game builds (boxes batched by material, tint and cell, props, terrain, contact shade, lamps, sky and sun), with game hooks; sun_shadow_distance() reads the map, then gs-lighting's GSLightProfile cvar (API 10), then 60 m.
# 43: GSMapBoxWorld.SUN_SHADOW_BLUR and sun_shadow_blur(profile): the box sun's 1.5 shadow blur moves onto gs-lighting's GSLightProfile.sun_shadow_blur (API 11), set by box_light_profile; a game overrides it on the profile its _light_profile returns. Unchanged by default.
# 44: GSMapPropQuery.from_hit / containing: the prop-from-hit and prop-at-point queries a box map answers, static so a game's own map calls them (GSMapBoxWorld delegates; same answers).
# 45: GSMapLocalMaps.spawns(mesh, mode): the world document's per-spawn `disabled` and `modes` tags choose the start points (gs-spawn's GSSpawnWorldDoc.in_mode, found by path); every spawn tagged out keeps them all with a warning. No mode: only `disabled` applies.
# 46: GSMapStaticMerge.merge(root): a built scene's small static meshes (also on StaticBody3D, collision untouched) baked into a few chunks per material. Meshes with an object-space material (triplanar without world, a VERTEX shader without MODEL_MATRIX) are left alone (object_space(mi), skipped_object_space).
# 47: GSMapObjectSpace: GSMapStaticMerge now also bakes object-space triplanar meshes, redrawn by a ShaderMaterial from per-vertex mesh-space CUSTOM0/CUSTOM1 so the texture stays put (rebaked_object_space).
# 48: a hand-renamed json/bin pair opens: when the manifest names a bin that is not there, the .bin beside the .json by name is read (GSMapLocalMaps lists that one).
# 49: converted-map footage fixes: surfaces marked hidden are not drawn (still collide); a licence pbr row's metres sets its texture repeat (GSMapSurfaces.set_metres, default 2 m); build_environment(max_probes, sun_shadows, sky_root) draws the manifest sky's panorama (empty sky_root keeps the procedural sky); lightmapped.gdshader highlight_knee (0.8, 0 = off) rolls off blown-out highlights.
# 50: GSMapBspMesh.floor_lift (FLOOR_LIFT 0.35, set_floor_lift): the light floor is a lift that fades as the bake rises, not a hard max, so baked shadows keep their shape (1 = the old hard floor); lightmapped.gdshader and the decal shader take floor_lift.
# 51: GSMapBspMesh.light_floor_max (MAX_FLOOR 0.5, set_light_floor_max): the light floor's luminance is capped, so a map whose sun ambient is white at brightness 380 is no longer fullbright; 0 = no ceiling.
# 52: GSMapImport (install(parent): a GSMapDropIntake plus a status line; pick(): the native file/folder picker; add_menu_row(menu, importer): an "Import a map" row on a GSMenu page): one shared way for a game to take a map from this computer.
# 53: GSMapSuggested (KEY suggested_maps_shown, mark/is_suggested/is_listed/shown/filter): a game's curated suggested maps and the player's switch for them in the map chooser.
# 54: GSMapPropFit.fit(..., limit): a prop record's `stretch` lets a stand-in grow toward the original's sides, and a long stand-in is stood up or laid down to the original's axis.
# 55: decal kind decal_arrow: a painted direction plate (yellow, black arrow toward +u) drawn in code.
# 56: GSMapTouchDoors (GSMapWorld.touch_doors as a class of its own, native off for the script walk); it asks gs-sim's GSSimVolumes, and GSMapVolumes asks GSSimCovering for the soundscape each player hears.
# 57: GSMapBoxWorld.prop_table / props_moved: which prop a shot landed on is asked of gs-sim's GSSimPropBoxes.
# 58: GSMapVolumes.step, GSMapVolumeNode, the soundscapes and GSMapTouchDoors run whole in gs-sim (needs its API 209): their `native` switches and script walks are gone.
# 59: movers push, carry and show their models whole in gs-sim (GSSimMapMovers, API 210); GSMapMoverSet, GSMapMoverSweep and GSMapMoverNode.push_bodies are gone; GSMapIO.show_mover(m), GSMapEntity.moves_rev.
# 60: GSMapStore.tier_pack (tier_download, tier_packs_headless, tier_pack_of, tier_dir, ensure_tier): an optional per-tier prop pack for the player's texture quality, drawn over the map's slice; tiered_model_path takes a glb's siblings too.
# 61: props with physics: GSMapBspMesh.skip_props(rows) leaves them out of the drawn world and the static bodies (GSMapDrawnWorld and GSMapWorld option phys_props does it), prop_stand_ins / prop_stand_ins_async return each one's stand-in and boxes for a body of the game's own, phys_props() lists the manifest's.
# 62: the player's tier pack opt-in (store/gs_map_tier_downloads.gd, the ui/gs_map_tier_row.gd menu row, background download); maps with no store_pack take the tier pack too.
# 63: props parented to a mover (a record's `follows`) ride it: GSMapWorld.followers, option `followers` of GSMapWorld and GSMapDrawnWorld, GSMapBspMesh.follower_rows() / mover_models() / followers_carried.
# 64: rounds: GSMapRound.restart / setup_seconds / begin / point_captured / capture_started / capture_broken / round_won / flag_event, GSMapRoundTimer (team_round_timer), GSMapGameRules, GSMapEntity.reset_round, GSMapGlass.mend.
# 65: team barriers (the manifest's `barriers`): GSMapWorld.barriers, options layers.barrier_2 / barrier_3, GSMapTeamBarrier (func_respawnroomvisualizer, func_team_wall, func_teamblocker), GSMapSpawnRoom.
# 66: which team spawns are in use as points change hands: GSMapSpawnStages (open, captured, spawns, stage), GSMapTeamSpawn (info_player_teamspawn: side, the event team_spawn).
# 67: GSMapBombTarget (dod_bomb_target: events bomb_planted / bomb_defused / bomb_exploded), GSMapIO.user_team, GSMapEntity.use_state / use_state_for, the team of GSMapUse.aim / press / press_entity and GSMapUse.use_layer, GSMapWorld.bind_panes and option `glass`, GSMapGlass.hurt_fn / shot / remove, GSMapShotBody, GSMapMoverNode.hears_shots.
# 68: a brush entity parented to a mover rides it, mesh and body (io/gs_map_hung.gd): its node is under the mover's, not a child of GSMapWorld.visual, so look models up with find_children.
# 69: a map in stages runs its timers again for each stage (GSMapRound.stage_won, open): the setup gates of the next stage
# 70: a touch opens a door and never shuts it (GSMapWorld.touch_doors)
# 71: a disabled path_track ends a train's path (GSMapPathTrack)
# 72: a charge is set and taken off by holding the use key: GSMapUse.release / hold_time / hold_fn / plant_time / defuse_time, GSMapBombTarget.hold / let_go
# 73: needs GameSpice Sim API 379: ambient samples, GSMapLitWorld and GSMapVisibility frames are native; the internal GSMapAmbientGrid and ambient_nearest_scan are gone
# 74: needs GameSpice Sim API 385: GSMapWorld.step, GSMapVolumes.step and GSMapFilter.passes are native; GSMapVolumeNode.step and its TRIGGER_KINDS and KIND_FLAG are gone
# 75: needs GameSpice Sim API 405: GSMapSession.advance and GSMapTimeLimit.advance count down natively
# 76: needs GameSpice Sim API 409: GSMapLitWorld and GSMapVisibility have no _process; a GameSpice Sim child node runs their frames
# 77: GSMapLocalMaps.zip_max_bytes and zip_max_file_bytes; a re-drop replaces the earlier copy only once the new one is whole, and removes links without following them
# 78: Gone with the move into GameSpice Sim (needs 1129): GSMapPropQuery.fill, GSMapBeats.interval, GSMapIO.stream_for,
#     record_command, run_script and record_client_command, GSMapMoverNode.turns_with_path, GSMapPathTrack.shut_after and
#     shut_from, GSMapTrigger.end_touch, GSMapVolumeNode.active and cull_box, GSMapVolumes.BoxKind,
#     GSMapBoxWorld.native_props.
const LEVEL := 78
const OLDEST := 78
