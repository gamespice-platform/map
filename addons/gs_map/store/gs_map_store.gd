class_name GSMapStore
extends RefCounted
## Finds the shared PBR and model stores of a converted map, shipped as a GameSpice Cloud slice (`licence.store_pack`) plus the shared slices it names.

const CHANNEL := "gs_map.store"
## The player's opt-in and the background download behind the menu row (ui/gs_map_tier_row.gd).
const TierDownloads := preload("gs_map_tier_downloads.gd")
## What the one warning tells a developer to do; the steps are in docs/content.md#without-the-slices.
const HOW_TO_GET := "run gs-map-convert/tools/stage_stores.sh, or point the game's gs-cloud at a server that publishes them (gs-map docs/content.md#without-the-slices)"

## The optional per-tier prop packs, `{id, version, group}` with `{tier}` in the id standing for the tier folder (512, 2k, 4k): a game sets
## it once (`{"id": "gamemann/common-props-{tier}", "version": "1.0.0", "group": "game-zombie-zone"}`), a map's `licence.store_pack.tiers`
## overrides it. Empty (the default) uses none.
static var tier_pack: Dictionary = {}
## Whether a map load downloads a tier pack that is not on disk, and waits for it. Off (these packs are gigabytes), only one already on disk is
## used, and one the player opted into ([constant TierDownloads]) is fetched in the background.
static var tier_download: bool = false
## Whether a headless process (a server, a solo server child) takes tier packs too. It draws nothing, so it does not by default.
static var tier_packs_headless: bool = false

## Root slice id to `{ids, why}` for every map whose slices could not be had, so [method notice] can say so.
static var _unfetched: Dictionary = {}
## Whether [method ensure] works out the download size first and puts it on the load gate (a few KB of signed manifests, one request per slice).
static var announce_download: bool = true

## Extra tries for a slice whose download failed for a reason that can pass (a dropped connection, a busy server), and the seconds before the first (times the try number). 0 retries nothing.
static var retries: int = 2
static var retry_delay: float = 1.0
## The gate meta [method ensure] sets to the bytes still to download, for a client that draws progress against the whole.
const META_DOWNLOAD_BYTES := &"download_bytes"

## The gate meta set when the art cannot fit the browser's storage: `{message, action, bytes, free}`. A load overlay shows `message` and offers [constant ACTION_CLEAR].
const META_ART_PROBLEM := &"art_problem"
## The action id of the shell's "Clear downloaded content" command, named in the problem a UI can offer.
const ACTION_CLEAR := &"clear_downloaded_content"


## Static classes cannot own signals; this is the one object that does.
class Events extends RefCounted:
	## The map's art cannot be downloaded for lack of storage even after evicting what could go. [param problem] is the [constant META_ART_PROBLEM] dictionary.
	signal art_problem(problem: Dictionary)


static var events: Events = Events.new()

## Root slice ids already warned about: one WARN per map per process.
static var _warned: Dictionary = {}


## The `{id, version}` slice a map manifest's licence block names, or {} when it ships none.
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
static func pack_of(licence: Dictionary) -> Dictionary:
	var p: Variant = licence.get("store_pack", {})
	if p is Dictionary and str(p.get("id", "")) != "" and str(p.get("version", "")) != "":
		return p
	return {}


## Where the slice is mounted on [param cloud] (a GSCloudClient), or "" when it is not mounted or the map names none.
static func mount_dir(licence: Dictionary, cloud: Object) -> String:
	var p := pack_of(licence)
	if p.is_empty() or cloud == null:
		return ""
	var prefix: String = cloud.call("dependency_prefix", StringName(str(p["id"])), str(p["version"]))
	return prefix.trim_suffix("/")


## The tier pack for the player's texture quality ([member GSMapTextureTier.current_quality]) as `{id, version, group, folder}`, or {} when there is
## none to fetch: no pack named, no quality set, or Medium, whose 1k art the map's own slice holds. Ultra takes the 4k pack (there is no 8k one).
## The best tier the player opted into comes first, else the quality's own.
static func tier_pack_of(licence: Dictionary) -> Dictionary:
	var spec: Variant = pack_of(licence).get("tiers", tier_pack)
	if not spec is Dictionary or str(spec.get("id", "")).is_empty() or str(spec.get("version", "")).is_empty():
		return {}
	var best := {}
	for folder in GSMapTextureTier.tier_folders(GSMapTextureTier.current_quality):
		if folder == "8k":
			continue
		if folder == "1k":
			break
		var found := {"id": str(spec["id"]).replace("{tier}", folder), "version": str(spec["version"]), "group": str(spec.get("group", "")), "folder": folder}
		if TierDownloads.wanted(folder):
			return found
		if best.is_empty():
			best = found
	return best


## Where [method tier_pack_of] is mounted on [param cloud], or "".
static func tier_dir(licence: Dictionary, cloud: Object) -> String:
	var p := tier_pack_of(licence)
	if p.is_empty() or cloud == null:
		return ""
	var prefix: String = cloud.call("dependency_prefix", StringName(p["id"]), p["version"])
	return prefix.trim_suffix("/")


## Mounts the tier pack when the player has it, downloads it first under [member tier_download], or starts the background download of one the
## player opted into. Never fails the map: without it the map's own art is drawn.
static func ensure_tier(licence: Dictionary, cloud: Object) -> void:
	var p := tier_pack_of(licence)
	if p.is_empty() or cloud == null or (not tier_packs_headless and DisplayServer.get_name() == "headless") or not tier_dir(licence, cloud).is_empty():
		return
	var id := StringName(p["id"])
	var groups := TierDownloads.groups_of(p)
	if not tier_download:
		var wanted := TierDownloads.wanted(p["folder"])
		# A map with no slice of its own asks the network for nothing until the player has opted in.
		if (not wanted and pack_of(licence).is_empty()) or not cloud.has_method("resolve_manifest") or not cloud.has_method("plan_for"):
			return
		var got: GSResult = await cloud.call("resolve_manifest", id, p["version"])
		if not got.ok or int((cloud.call("plan_for", got.value, groups) as Dictionary).get("missing_bytes", 1)) > 0:
			if wanted and got.ok:
				TierDownloads.start(cloud, p)
			return
	var res: GSResult = await cloud.call("ensure", id, p["version"], groups, "")
	if not res.ok:
		GSLog.warn(CHANNEL, "texture tier pack not mounted, the map's own art is drawn", {"pack": "%s@%s" % [id, p["version"]], "why": res.error.message})


## Every folder a map's art is mounted at: its own slice first, then each shared slice it names (`store_pack.shared`) that is mounted.
static func mount_dirs(licence: Dictionary, cloud: Object) -> PackedStringArray:
	var out := PackedStringArray()
	var own := mount_dir(licence, cloud)
	if own.is_empty():
		return out
	out.append(own)
	for s: Variant in pack_of(licence).get("shared", []):
		if s is Dictionary:
			var prefix: String = cloud.call("dependency_prefix", StringName(str(s.get("id", ""))), str(s.get("version", "")))
			if not prefix.is_empty():
				out.append(prefix.trim_suffix("/"))
	return out


## Every slice a map names as `id@version`, its own first; empty when it names none.
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
static func slice_ids(licence: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	var p := pack_of(licence)
	if p.is_empty():
		return out
	out.append("%s@%s" % [p["id"], p["version"]])
	for s: Variant in p.get("shared", []):
		if s is Dictionary:
			out.append("%s@%s" % [s.get("id", ""), s.get("version", "")])
	return out


## The slices of [param licence] that are not mounted on [param cloud] (all of them without a cloud).
static func missing(licence: Dictionary, cloud: Object) -> PackedStringArray:
	var out := PackedStringArray()
	var ids := slice_ids(licence)
	if ids.is_empty() or cloud == null or mount_dir(licence, cloud).is_empty():
		return ids
	for id in ids.slice(1):
		if str(cloud.call("dependency_prefix", StringName(id.get_slice("@", 0)), id.get_slice("@", 1))).is_empty():
			out.append(id)
	return out


## A short line for a load screen or credits when the map's art slices could not be had, else "".
static func notice(licence: Dictionary) -> String:
	var p := pack_of(licence)
	if p.is_empty() or not _unfetched.has(str(p["id"])):
		return ""
	if str(_unfetched[str(p["id"])].get("why", "")) == "quota":
		return "Map art is not downloaded: the browser has no room for it. Use \"Clear downloaded content\" and reload."
	var n := (_unfetched[str(p["id"])]["ids"] as PackedStringArray).size()
	return "Some map art is missing (%d art packs not downloaded), so surfaces look plainer. Reconnect to a server that provides them, or update the game." % n


## Forgets what [method ensure] recorded (a test, or slices staged since).
static func reset() -> void:
	_unfetched.clear()
	_warned.clear()


## Downloads and mounts the slice when it is not, once per client (GameSpice Cloud skips what it holds; an empty [param manifest_url] lets it resolve one). Ok with "" when
## the map ships none. A pack acquired with `--depends` has it already, so this is for a map loaded from a folder.
## With no [param cloud], a [param folder] (the pack's own) whose `licence.pbr_store` holds the art counts as installed: a checkout with the raw stores staged beside it.
static func ensure(licence: Dictionary, cloud: Object, manifest_url: String = "", folder: String = "") -> GSResult:
	var res: GSResult = await _ensure_slice(licence, cloud, manifest_url, folder)
	# Also when the slice cannot be had: the tier pack then stands in for its common props and surfaces.
	await ensure_tier(licence, cloud)
	return res


static func _ensure_slice(licence: Dictionary, cloud: Object, manifest_url: String, folder: String) -> GSResult:
	var p := pack_of(licence)
	if p.is_empty():
		return GSResult.success("")
	if cloud == null:
		if _folder_has_art(licence, folder):
			_unfetched.erase(str(p["id"]))
			return GSResult.success("")
		_unfetched[str(p["id"])] = {"ids": slice_ids(licence), "why": "no gs-cloud client"}
		_show(licence)
		return GSResult.success("")
	var dir := mount_dir(licence, cloud)
	if not dir.is_empty():
		_unfetched.erase(str(p["id"]))
		return GSResult.success(dir)
	if announce_download:
		var planned: GSResult = await plan(licence, cloud, manifest_url)
		if planned.ok and int(planned.value["bytes"]) > 0:
			var need := int(planned.value["bytes"])
			_announce(planned.value)
			var cache: Variant = cloud.get(&"store")
			if cache is Object and (cache as Object).has_method(&"make_room"):
				var room: Dictionary = await (cache as Object).call(&"make_room", need)
				if not bool(room.get("fits", true)):
					return _refuse(licence, cloud, need, int(room.get("free", 0)))
	var res: GSResult = await cloud.call("ensure", StringName(str(p["id"])), str(p["version"]), PackedStringArray(), manifest_url)
	var attempt := 0
	while not res.ok and attempt < retries and _retryable(res):
		attempt += 1
		GSLog.info(CHANNEL, "map art download failed, retrying", {"slice": "%s@%s" % [p["id"], p["version"]], "attempt": attempt, "why": res.error.message})
		await _pause(retry_delay * attempt)
		res = await cloud.call("ensure", StringName(str(p["id"])), str(p["version"]), PackedStringArray(), manifest_url)
	if not res.ok:
		var quota: bool = res.error.code == GSError.CODE_QUOTA
		_unfetched[str(p["id"])] = {"ids": missing(licence, cloud), "why": "quota" if quota else res.error.message}
		_show(licence)
		if quota:
			_announce_problem(_art_problem(0, 0, "The browser ran out of storage while downloading this map's art. Clear downloaded content to make room."), cloud)
		else:
			_announce_failure(res.error.message)
		return res.wrap("store slice %s@%s" % [p["id"], p["version"]])
	_unfetched.erase(str(p["id"]))
	return GSResult.success(mount_dir(licence, cloud))


## Records the art as not fetched for lack of storage, tells the gate and [member events], and fails without downloading (a partial download only wastes the quota).
static func _refuse(licence: Dictionary, cloud: Object, need: int, free: int) -> GSResult:
	var p := pack_of(licence)
	var message := "Not enough browser storage for this map's art (needs %s, %s free). Clear downloaded content to make room." % [GSPaths.format_bytes(need), GSPaths.format_bytes(free)]
	_unfetched[str(p["id"])] = {"ids": slice_ids(licence), "why": "quota"}
	_announce_problem(_art_problem(need, free, message), cloud)
	return GSResult.fail(GSError.CODE_QUOTA, message)


static func _art_problem(need: int, free: int, message: String) -> Dictionary:
	return {"message": message, "action": ACTION_CLEAR, "bytes": need, "free": free}


## Tells the player (gate meta and message under the cover, the busy indicator's bar in play) and [member events] that art could not be stored.
static func _announce_problem(problem: Dictionary, cloud: Object) -> void:
	var message: String = problem["message"]
	var need: int = problem["bytes"]
	var free: int = problem["free"]
	GSLog.warn(CHANNEL, "map art does not fit the browser storage", {"need": GSPaths.format_bytes(need), "free": GSPaths.format_bytes(free)})
	var gate := GSRegistry.get_service(GSLoadGate.SERVICE) as GSLoadGate
	if gate != null and not gate.is_open():
		gate.set_meta(META_ART_PROBLEM, problem)
		gate.set_progress(gate.progress(), message)
	var indicator: Object = GSBusyIndicator.current()
	if indicator != null and indicator.has_method(&"show_art_problem"):
		indicator.call(&"show_art_problem", problem, cloud)
	events.art_problem.emit(problem)


## A slice that could not be had after the retries (not published, the network down) is a log line and the load screen's quiet [method notice], never a banner in play: the map is
## still drawn, each missing set with its own small albedo or the addon's stand-in material ([method GSMapSurfaces.world_material_for]).
static func _announce_failure(why: String) -> void:
	GSLog.warn(CHANNEL, "map art could not be downloaded, surfaces are drawn with plain materials", {"why": why})


## Whether another try could help: a dropped connection, a timeout, a busy or failing server ([method GSError.is_retryable]). A slice that is not published (a 404 is CODE_INVALID) or a refused document would answer the same again.
static func _retryable(res: GSResult) -> bool:
	return res.error != null and res.error.is_retryable()


static func _pause(seconds: float) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and seconds > 0.0:
		await tree.create_timer(seconds).timeout


## What fetching [param licence]'s slices would cost, without downloading: `{bytes, slices, ids}` summed over the root and every dependency not mounted or cached ([method GSCloudClient.plan_for]). Fails when a manifest cannot be had.
static func plan(licence: Dictionary, cloud: Object, manifest_url: String = "") -> GSResult:
	var p := pack_of(licence)
	var total := {"bytes": 0, "slices": 0, "ids": PackedStringArray()}
	if p.is_empty() or cloud == null or not cloud.has_method("resolve_manifest") or not cloud.has_method("plan_for") or not cloud.has_method("is_mounted"):
		return GSResult.success(total)
	var walked := await _plan_slice(cloud, str(p["id"]), str(p["version"]), manifest_url, {}, total, 0)
	if not walked.ok:
		return walked
	return GSResult.success(total)


static func _plan_slice(cloud: Object, id: String, version: String, url: String, seen: Dictionary, total: Dictionary, depth: int) -> GSResult:
	var key := "%s@%s" % [id, version]
	if seen.has(key) or depth > 5 or bool(cloud.call("is_mounted", StringName(id), version)):
		return GSResult.success(true)
	seen[key] = true
	var got: GSResult = await cloud.call("resolve_manifest", StringName(id), version, url)
	if not got.ok:
		return got.wrap("manifest of %s" % key)
	var manifest: Object = got.value
	var cost: Dictionary = cloud.call("plan_for", manifest)
	if int(cost.get("missing_bytes", 0)) > 0:
		total["bytes"] = int(total["bytes"]) + int(cost["missing_bytes"])
		total["slices"] = int(total["slices"]) + 1
		(total["ids"] as PackedStringArray).append(key)
	for dep: Variant in manifest.get("dependencies"):
		var below := await _plan_slice(cloud, str(dep["id"]), str(dep["version"]), "", seen, total, depth + 1)
		if not below.ok:
			return below
	return GSResult.success(true)


## Says what is about to be downloaded: on the load gate (its text and [constant META_DOWNLOAD_BYTES]) and in the log.
static func _announce(cost: Dictionary) -> void:
	GSLog.info(CHANNEL, "map art to download", {"bytes": GSPaths.format_bytes(int(cost["bytes"])), "slices": cost["slices"]})
	var gate := GSRegistry.get_service(GSLoadGate.SERVICE) as GSLoadGate
	if gate != null and not gate.is_open():
		gate.set_meta(META_DOWNLOAD_BYTES, int(cost["bytes"]))
		gate.set_progress(gate.progress(), "Downloading map art: %s" % GSPaths.format_bytes(int(cost["bytes"])))


## Puts [method notice] on the load screen of the game in progress, if it has a [GSLoadGate].
static func _show(licence: Dictionary) -> void:
	var gate := GSRegistry.get_service(GSLoadGate.SERVICE) as GSLoadGate
	if gate != null and not gate.is_open():
		gate.set_progress(gate.progress(), notice(licence))


static func _use_tier(tier: String, surfaces: Object, world: Object) -> void:
	if surfaces != null:
		surfaces.set("pbr_libraries", PackedStringArray([tier.path_join("pbr")]))
	if world != null:
		world.set("model_libraries", PackedStringArray([tier.path_join("models")]))


## The tier pack for a map with no slice that nothing else prepared ([method GSMapWorld.build] on its own): starts
## [method ensure_tier] (await it first to have the pack on this load) and draws from the pack once it is mounted.
static func attach_tier(licence: Dictionary, cloud: Object, surfaces: Object, world: Object) -> void:
	if cloud == null or not pack_of(licence).is_empty() or not (world.get("model_libraries") as PackedStringArray).is_empty():
		return
	ensure_tier(licence, cloud)
	var tier := tier_dir(licence, cloud)
	if not tier.is_empty():
		_use_tier(tier, surfaces, world)


## Points [param surfaces] (GSMapSurfaces) and [param world] (GSMapBspMesh) at a mounted slice. Returns whether it was.
static func apply(licence: Dictionary, cloud: Object, surfaces: Object, world: Object) -> bool:
	var dirs := mount_dirs(licence, cloud) if cloud != null else PackedStringArray()
	var tier := tier_dir(licence, cloud)
	if dirs.is_empty():
		_report(licence, world)
		# A map with no mounted slice (none named, or one that could not be had) still takes the tier pack.
		if not tier.is_empty():
			_use_tier(tier, surfaces, world)
		return false
	var pbr := PackedStringArray()
	var models := PackedStringArray()
	for d in dirs:
		pbr.append(d.path_join("pbr"))
		models.append(d.path_join("models"))
	var own_pbr := pbr[0]
	var own_models := models[0]
	# First, so its copy of a model (with the tier siblings beside it) is the one found.
	if not tier.is_empty():
		pbr.insert(0, tier.path_join("pbr"))
		models.insert(0, tier.path_join("models"))
	if surfaces != null:
		surfaces.set("pbr_library", own_pbr)
		surfaces.set("pbr_libraries", pbr)
	if world != null:
		world.set("model_library", own_models)
		world.set("model_libraries", models)
	return true


## The one WARN for a map drawn without its slices, unless its folder holds the art (`licence.pbr_store` beside the pack, a converter's own tree).
# hot-script: rules runs on a stored record: load, save or query. Per-tick work here: WRITE IT IN RUST.
static func _report(licence: Dictionary, world: Object) -> void:
	var p := pack_of(licence)
	if p.is_empty() or _warned.has(str(p["id"])):
		return
	if world != null and _folder_has_art(licence, str(world.get("source_path")).get_base_dir()):
		_unfetched.erase(str(p["id"]))
		return
	_warned[str(p["id"])] = true
	var got: Dictionary = _unfetched.get(str(p["id"]), {"ids": slice_ids(licence), "why": "never fetched"})
	_unfetched[str(p["id"])] = got
	GSLog.warn(CHANNEL, "a map's art slices are not installed; it is drawn with low-detail stand-ins (each face's own colour) and without library models. To get them: %s" % HOW_TO_GET,
			{"slices": ", ".join(got["ids"]), "why": got["why"]})


# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
static func _folder_has_art(licence: Dictionary, dir: String) -> bool:
	var store := str(licence.get("pbr_store", ""))
	if store.is_empty() or dir.is_empty():
		return false
	for t: Variant in licence.get("textures", []):
		if t is Dictionary and str(t.get("kind", "")) == "pbr":
			var set_dir := dir.path_join(store).simplify_path().path_join(str(t.get("file", "")).get_file()).path_join(str(t.get("tier", "1k")))
			return DirAccess.dir_exists_absolute(set_dir)
	return false
