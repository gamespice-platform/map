class_name GSMapBoxWorld
extends Node3D

## A box map, built: the boxes, displacement ground, furniture, lamps and sky a box-map game's
## normalised document describes (hide-n-seek, murder mystery, prop hunt). A server builds only
## what collides; a client also draws, boxes batched by material, tint and [constant CHUNK]-metre
## cell and props as MultiMeshes. A prop's collision is its catalogue's shapes, so bots, shots and
## players agree on the sofa.
##
## A game extends it and keeps only its own: materials ([method _box_material],
## [method _is_transparent]), what moves ([method _build_moving]: doors, toys via
## [method _make_toys]), what follows the sky ([method _after_environment]: weather, a baked
## lightmap) and its own queries. gs-map depends on gs-core alone, so gs-lighting, gs-props and
## gs-physics are reached by script path, and a map still builds (unlit) without gs-lighting.
##
## The document: `boxes` ({at, size, mat, tint, yaw or turn, solid, visible}), `terrain`
## (GSMapTerrain), `props` ({id, at, yaw, pitch, roll}), `lights` ({at, range, energy, colour}),
## `environment` (sky_top, sky_horizon, sun_pitch, sun_yaw, sun_energy, sun_colour, ambient,
## ambient_energy, fog_start/fog_end/fog_colour/fog_max, sun_shadow_distance), `spawns`
## ({side: [{at, yaw}]}), `kill_y`, `toys`. See examples/box_world_demo.tscn.

signal built()

## Metres of world one batched mesh covers.
const CHUNK := 12.0

## A shot's impact closer than this to a prop's box counts as hitting it: a bullet stops on the
## surface, and a point exactly on a face is outside a strict test half the time.
const HIT_MARGIN := 0.06

## Source units to metres, which gs-lighting's fog distances are written in.
const METRES_PER_UNIT := 0.01905

## On every batched box mesh (and the terrain's): what a drawn world pack replaces.
const META_BOX_BATCH := &"gs_box_batch"

## On every prop collision shape: the prop's index in [member props].
const META_PROP := &"gs_box_world_prop"

const CONTACT_SHADE_SCRIPT := "res://addons/gs_lighting/runtime/gs_contact_shade.gd"
const LIGHT_RIG_SCRIPT := "res://addons/gs_lighting/runtime/gs_light_rig.gd"
const LIGHT_DOCUMENT_SCRIPT := "res://addons/gs_lighting/core/gs_light_document.gd"
const LIGHT_PROFILE_SCRIPT := "res://addons/gs_lighting/core/gs_light_profile.gd"
const PROP_PIECES_SCRIPT := "res://addons/gs_props/core/gs_prop_pieces.gd"
const TOY_BOX_SCRIPT := "res://addons/gs_props/toys/gs_prop_toy_box.gd"

## The sun's shadow reach when neither the map ([code]environment.sun_shadow_distance[/code]) nor
## gs-lighting's [code]GSLightProfile.default_sun_shadow_distance[/code] (a game's cvar) says.
const SUN_SHADOW_FALLBACK := 60.0

## How soft a box map's sun shadows are: [method box_light_profile] puts it on gs-lighting's
## [code]GSLightProfile.sun_shadow_blur[/code] (gs-lighting API 11), which the rig applies. A game
## changes it on the profile its [method _light_profile] returns.
const SUN_SHADOW_BLUR := 1.5

## gs-physics' GSPhysicsLayout (`apply_to`, `layer_mask`, `collision_mask`), or null.
var physics: Object = null

## The game's prop catalogue: `has`, `size_of`, `shapes_of`, `pieces_of`, `entry`, `parts`,
## `instance` (see a game's props script). Null builds no props.
var catalogue: Object = null

## Whether this machine draws anything: a client does, a server does not.
var draw_world: bool = false

## The normalised document this was built from.
var doc: Dictionary = {}

## Every prop in the map: `{id, transform, size, shapes}` and what [method _on_prop] adds. The
## transform's origin is the middle of the prop's footprint on the floor.
var props: Array[Dictionary] = []

## Off: which prop a point is on is asked in script, as without gs-sim's [code]GSSimPropBoxes[/code].
var native_props: bool = true
var _prop_table: RefCounted = null
var _prop_table_asked: bool = false
var _prop_table_size: int = -1

## The tick rate a door's seconds are counted in. Set by the game before it builds.
var tick_rate: int = 64

## Toys are simulated where authoritative, posed from snapshots elsewhere, under [member toy_rules]
## (gs-props' GSPropBodyRules). Set by the game before it builds.
var authoritative: bool = true
var toy_rules: Resource = null
var gravity: float = 20.0

## The converted map's displacement ground (the document's `terrain`), or null.
var terrain: GSMapTerrain = null

## The log channel; a game sets its own in `_init`.
var log_channel: String = "gs.box_world"

## Solid opaque batches get a lightmap UV sheet (GSMapBoxBake) when the renderer can bake.
var bake_boxes: bool = false

## How much of the map's `environment.ambient` tints the sun's shade colour (0 keeps the grey).
var ambient_mix: float = 0.25

var _solid: StaticBody3D = null
## Spreads the solid boxes over [member _solid] and part bodies (GSMapShapeChunks).
var _solid_chunks: GSMapShapeChunks = null
var _furniture: StaticBody3D = null
var _drawn: Node3D = null
## The boxes the contact shade is built from, gathered by the box and furniture builders.
var _shade_boxes: Array = []
var _environment: WorldEnvironment = null
var _sun: DirectionalLight3D = null
var _bounds: AABB = AABB()
var _missing: PackedStringArray = PackedStringArray()
## Prop index -> its stand-in node, or `[[multimesh, instance, transform], ...]`.
var _drawn_at: Dictionary = {}


func id() -> StringName:
	return StringName(str(doc.get("id", "")))


## Builds [param p_doc], already normalised by the game's document reader. Synchronous: a
## server and its clients must agree on collision the moment it returns; a drawn world pack is
## sliced afterwards (GSMapSlicedBuild.drawn).
func build(p_doc: Dictionary) -> GSResult:
	clear()
	doc = p_doc

	_solid = StaticBody3D.new()
	_solid.name = "Solid"
	add_child(_solid)
	_put_on(_solid, &"world")
	_solid_chunks = GSMapShapeChunks.new(_solid, -1, _put_on_world)

	_furniture = StaticBody3D.new()
	_furniture.name = "Furniture"
	add_child(_furniture)
	_put_on(_furniture, &"prop")

	if draw_world:
		_drawn = Node3D.new()
		_drawn.name = "Drawn"
		add_child(_drawn)

	_build_boxes()
	_build_terrain()
	_build_props()
	_add_contact_shade(_shade_boxes)
	_shade_boxes = []

	_build_moving()

	if draw_world:
		_build_lights()
		_build_environment()
		_after_environment()

	if not _missing.is_empty():
		GSLog.warn(log_channel, "a map names props this catalogue does not have; they are left out", {
			"map": String(id()), "missing": ", ".join(_missing),
		})

	GSLog.debug(log_channel, "built a map", {
		"id": String(id()), "boxes": (doc.get("boxes", []) as Array).size(), "props": props.size(),
	})
	built.emit()
	return GSResult.success(null)


func clear() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()

	props.clear()
	props_moved()
	_drawn_at.clear()
	_missing.clear()
	_bounds = AABB()
	terrain = null
	_solid = null
	_solid_chunks = null
	_furniture = null
	_drawn = null
	_environment = null
	_sun = null
	_on_clear()


# Hooks a game overrides

## The material a batch of [param mat] boxes in [param tint] is drawn with.
func _box_material(_mat: String, tint: Color) -> Material:
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	return material


## Whether [param mat] is see-through: it casts no shadow and no contact shade, and is never baked.
func _is_transparent(_mat: String) -> bool:
	return false


## Whether map furniture [param prop_id] casts a contact shade: only a furniture-kit block that
## collides as its box and stands upright, so the shade is where its foot is.
func _shades_floor(prop_id: StringName, raw: Dictionary) -> bool:
	if catalogue == null or not (catalogue.call(&"pieces_of", prop_id) as Array).is_empty():
		return false
	if str((catalogue.call(&"entry", prop_id) as Dictionary).get("kit", "")) != "furniture":
		return false
	return is_zero_approx(float(raw.get("pitch", 0.0))) and is_zero_approx(float(raw.get("roll", 0.0)))


## Called with each prop's entry as it joins [member props].
func _on_prop(_entry: Dictionary) -> void:
	pass


## Whether prop [param _index] can still be hit (a broken one cannot).
func _prop_live(_index: int) -> bool:
	return true


## Doors, toys: whatever the game builds after the furniture and before the lamps.
func _build_moving() -> void:
	pass


## After the sky and sun: weather, a baked lightmap.
func _after_environment() -> void:
	pass


## After [method clear]: drop what [method _build_moving] and the rest made.
func _on_clear() -> void:
	pass


## Lines [method describe_lines] adds after its box count (a doors line).
func _describe_counts() -> PackedStringArray:
	return PackedStringArray()


## The gs-lighting document (as a dictionary) a map's `environment` makes.
func _light_document(env_doc: Dictionary) -> Dictionary:
	return box_light_document(env_doc, ambient_mix)


## The GSLightProfile a map's `ambient_energy` makes, or null without gs-lighting.
func _light_profile(ambient_energy: float) -> Object:
	return box_light_profile(ambient_energy)


# Building

func _put_on(body: CollisionObject3D, layer: StringName) -> void:
	if physics == null:
		return
	var applied := physics.call(&"apply_to", body, layer) as GSResult
	if applied != null and not applied.ok:
		GSLog.warn(log_channel, "a map body could not be put on its layer", {"layer": String(layer)})


func _put_on_world(part: StaticBody3D) -> void:
	_put_on(part, &"world")


func _build_boxes() -> void:
	var batches := {}
	var any := false
	var bakeable := bake_boxes and draw_world and GSMapBoxBake.can_bake()

	for box: Dictionary in doc.get("boxes", []):
		var size := v3(box["size"])
		var at := v3(box["at"])
		var frame := Transform3D(box_basis(box), at)
		var solid := bool(box.get("solid", true))

		var corner := AABB(at - size * 0.5, size)
		_bounds = corner if not any else _bounds.merge(corner)
		any = true

		if solid:
			var shape := CollisionShape3D.new()
			var cube := BoxShape3D.new()
			cube.size = size
			shape.shape = cube
			shape.transform = frame
			# What a footstep on it sounds like (gs-audio's GSAudioFootsteps reads the hit shape's meta).
			shape.set_meta(&"surface", str(box.get("mat", "")))
			_solid_chunks.add(shape)

		if not draw_world or not bool(box.get("visible", true)):
			continue

		var mat := str(box["mat"])
		var tint := colour(box.get("tint", [1, 1, 1]))
		var cell := Vector2i(floori(at.x / CHUNK), floori(at.z / CHUNK))
		var transparent := _is_transparent(mat)
		# Solid and painted boxes are never batched together: a batch of floor paint or water is
		# opted out of the collision audit as a whole, and must not hide a solid box's mesh.
		var key := "%s|%s|%d|%d|%s" % [mat, tint.to_html(), cell.x, cell.y, solid]

		if not batches.has(key):
			var tool := SurfaceTool.new()
			tool.begin(Mesh.PRIMITIVE_TRIANGLES)
			var lit := bakeable and solid and not transparent
			batches[key] = {"tool": tool, "mat": mat, "tint": tint, "solid": solid,
				"sheet": GSMapBoxBake.new_sheet() if lit else null}

		var batch: Dictionary = batches[key]
		var sheet: RefCounted = batch["sheet"]
		if sheet != null:
			GSMapBoxBake.add_faces(sheet, frame, size)
		else:
			add_box(batch["tool"], frame, size)
		if not transparent:
			_shade_boxes.append({"transform": frame, "size": size})

	var index := 0
	for key: String in batches:
		var batch: Dictionary = batches[key]
		var tool: SurfaceTool = batch["tool"]
		var mesh := MeshInstance3D.new()
		# The same name on every build of a document: a bake finds its meshes by path.
		mesh.name = "Boxes_%d" % index
		index += 1
		mesh.set_meta(META_BOX_BATCH, true)
		if not bool(batch["solid"]):
			# Floor paint, water, a light fitting: drawn on purpose and walked through (gs-core GSCollisionAudit).
			mesh.set_meta(&"gs_no_collision", true)
		if batch["sheet"] != null:
			mesh.mesh = GSMapBoxBake.commit(tool, batch["sheet"])
			mesh.set_meta(GSMapBoxBake.META_BAKEABLE, true)
		else:
			mesh.mesh = tool.commit()
		var mat: String = batch["mat"]
		mesh.material_override = _box_material(mat, batch["tint"])
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF \
			if _is_transparent(mat) else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		_drawn.add_child(mesh)


## The displacement ground: one triangle shape in the world body, and a mesh when drawing.
func _build_terrain() -> void:
	if not doc.has("terrain"):
		return
	var res := GSMapTerrain.from_dict(doc["terrain"])
	if not res.ok:
		GSLog.warn(log_channel, "a map's terrain would not read; it has no ground there", {"map": String(id()), "error": str(res)})
		return
	terrain = res.value
	_solid.add_child(GSMapTerrain.collider(terrain.faces(), terrain.mat))
	var box := terrain.bounds()
	_bounds = box if _bounds == AABB() else _bounds.merge(box)
	if not draw_world:
		return
	var mesh := MeshInstance3D.new()
	mesh.name = "Boxes_terrain"
	mesh.set_meta(META_BOX_BATCH, true)
	mesh.mesh = terrain.build_mesh()
	mesh.material_override = _box_material(terrain.mat if terrain.mat != "" else "grass",
		colour((doc["terrain"] as Dictionary).get("tint", [1, 1, 1])))
	_drawn.add_child(mesh)


func _build_props() -> void:
	var by_id := {}

	for raw: Dictionary in doc.get("props", []):
		var prop_id := StringName(str(raw["id"]))

		if catalogue == null or not bool(catalogue.call(&"has", prop_id)):
			if not _missing.has(String(prop_id)):
				_missing.append(String(prop_id))
			continue

		var size: Vector3 = catalogue.call(&"size_of", prop_id)
		var basis := Basis.from_euler(Vector3(
			deg_to_rad(float(raw.get("pitch", 0.0))),
			deg_to_rad(float(raw.get("yaw", 0.0))),
			deg_to_rad(float(raw.get("roll", 0.0)))
		), EULER_ORDER_YXZ)
		var frame := Transform3D(basis, v3(raw["at"]))
		var index := props.size()
		var shapes: Array = []

		# Its pieces (a tree's trunk, branches and clumps), or its box when it has none.
		for part: Array in catalogue.call(&"shapes_of", prop_id):
			var shape := CollisionShape3D.new()
			shape.shape = part[0]
			shape.transform = frame * (part[1] as Transform3D)
			shape.set_meta(META_PROP, index)
			_furniture.add_child(shape)
			shapes.append(shape)

		var entry := {"id": prop_id, "transform": frame, "size": size, "shapes": shapes}
		props.append(entry)
		_on_prop(entry)

		if not draw_world:
			continue
		if _shades_floor(prop_id, raw):
			# Its box casts and takes none: bands on a cabinet's own sides would float off its model.
			_shade_boxes.append({"transform": frame.translated_local(Vector3(0.0, size.y * 0.5, 0.0)),
				"size": size, "casts": true, "shaded": false})
		if not by_id.has(prop_id):
			by_id[prop_id] = []
		(by_id[prop_id] as Array).append([frame, index])

	for prop_id: StringName in by_id:
		var placed_all: Array = by_id[prop_id]
		var parts: Array = catalogue.call(&"parts", prop_id)

		if parts.is_empty():
			for placed: Array in placed_all:
				var stand_in := catalogue.call(&"instance", prop_id) as Node3D
				if stand_in == null:
					continue
				stand_in.transform = placed[0]
				_drawn.add_child(stand_in)
				_drawn_at[int(placed[1])] = stand_in
			continue

		for part: Array in parts:
			var multi := MultiMesh.new()
			multi.transform_format = MultiMesh.TRANSFORM_3D
			multi.mesh = part[0]
			multi.instance_count = placed_all.size()

			for i in range(placed_all.size()):
				var placed: Array = placed_all[i]
				var at := (placed[0] as Transform3D) * (part[1] as Transform3D)
				multi.set_instance_transform(i, at)
				var index := int(placed[1])
				if not _drawn_at.has(index):
					_drawn_at[index] = []
				(_drawn_at[index] as Array).append([multi, i, at])

			var drawn := MultiMeshInstance3D.new()
			drawn.name = "Props_%s" % String(prop_id)
			drawn.multimesh = multi
			_drawn.add_child(drawn)


## gs-lighting's contact shade (API 4) where a box meets the floor, a wall or another box, since
## the Compatibility renderer has no ambient occlusion. By path, behind the level.
func _add_contact_shade(boxes: Array) -> void:
	if boxes.is_empty() or _drawn == null or GSAddonApi.build_level("gs_lighting") < 4 \
			or not ResourceLoader.exists(CONTACT_SHADE_SCRIPT):
		return
	var shade: Variant = (load(CONTACT_SHADE_SCRIPT) as GDScript).call(&"node", boxes)
	if shade is MeshInstance3D and (shade as MeshInstance3D).mesh != null:
		(shade as Node).name = "ContactShade"
		_drawn.add_child(shade)
	elif shade is Node:
		(shade as Node).free()


## gs-props' GSPropBodyBox for the document's `toys`, on their own layers: a loose one (ball) on
## `toy`, one somebody stands on (see-saw) on `prop`, their footprints on `footprint`. Added as a
## child named "Toys"; null without gs-props.
func _make_toys() -> Node:
	if not ResourceLoader.exists(TOY_BOX_SCRIPT):
		GSLog.warn(log_channel, "gs-props is missing; a map's toys are left out", {"map": String(id())})
		return null
	var toys := (load(TOY_BOX_SCRIPT) as GDScript).new() as Node
	toys.name = "Toys"
	toys.set(&"authoritative", authoritative)
	toys.set(&"draw", draw_world)
	if toy_rules != null:
		toys.set(&"rules", toy_rules)
	toys.set(&"gravity", gravity)
	toys.set(&"kill_y", kill_height())
	if physics != null:
		toys.set(&"loose_layer", physics.call(&"layer_mask", &"toy"))
		toys.set(&"loose_mask", physics.call(&"collision_mask", &"toy"))
		toys.set(&"solid_layer", physics.call(&"layer_mask", &"prop"))
		toys.set(&"solid_mask", physics.call(&"collision_mask", &"prop"))
		toys.set(&"footprint_layer", physics.call(&"layer_mask", &"footprint"))
		toys.set(&"aim_mask", int(physics.call(&"layer_mask", &"world")) | int(physics.call(&"layer_mask", &"prop")) \
			| int(physics.call(&"layer_mask", &"toy")))
	add_child(toys)
	var made := toys.call(&"build", doc.get("toys", [])) as GSResult
	if made != null and not made.ok:
		GSLog.warn(log_channel, "a map's toys would not build", {"map": String(id()), "why": made.error.message})
	return toys


func _build_lights() -> void:
	for light: Dictionary in doc.get("lights", []):
		var omni := OmniLight3D.new()
		omni.position = v3(light["at"])
		omni.omni_range = float(light["range"])
		omni.light_energy = float(light["energy"])
		omni.light_color = colour(light["colour"])
		omni.omni_attenuation = 1.2
		omni.shadow_enabled = false
		_drawn.add_child(omni)


## The sky and the sun: gs-lighting's rig on [method _light_document], keeping the map's own sun
## angle and sky blue, its sun shadow reach from [method sun_shadow_distance].
func _build_environment() -> void:
	var env_doc: Dictionary = doc.get("environment", {})
	if not ResourceLoader.exists(LIGHT_RIG_SCRIPT) or not ResourceLoader.exists(LIGHT_DOCUMENT_SCRIPT) \
			or not ResourceLoader.exists(LIGHT_PROFILE_SCRIPT):
		GSLog.warn(log_channel, "gs-lighting is missing; a map is drawn without its sky and sun", {"map": String(id())})
		return
	var rig := load(LIGHT_RIG_SCRIPT) as GDScript
	var light_doc := load(LIGHT_DOCUMENT_SCRIPT) as GDScript
	var ambient := float(env_doc.get("ambient_energy", 0.5))
	var profile := _light_profile(ambient)
	var reach := sun_shadow_distance(env_doc, profile)
	if profile != null and &"sun_shadow_distance" in profile:
		profile.set(&"sun_shadow_distance", reach)

	var lighting := Node3D.new()
	lighting.name = "Lighting"
	add_child(lighting)
	_sun = rig.call(&"apply", lighting, light_doc.call(&"from_dictionary", _light_document(env_doc)), profile) as DirectionalLight3D

	if _sun != null:
		# The map's own angle, in Godot's degrees as the map document writes it.
		_sun.rotation_degrees = Vector3(float(env_doc.get("sun_pitch", -50.0)), float(env_doc.get("sun_yaw", 30.0)), 0.0)
		# The rig aimed its fill opposite the sun it was given; turned with the sun here, or it
		# lights the faces the sun already does.
		var fill := lighting.get_node_or_null("Fill") as DirectionalLight3D
		if fill != null:
			var aimed := rig.call(&"fill", light_doc.call(&"from_dictionary", _light_document(env_doc)), _sun.rotation,
				_light_profile(ambient)) as DirectionalLight3D
			if aimed != null:
				fill.rotation = aimed.rotation
				aimed.free()
		# The rig applied the profile's blur (gs-lighting API 11); set again for an older gs-lighting.
		_sun.shadow_blur = sun_shadow_blur(profile)
		_sun.directional_shadow_max_distance = reach

	for node in lighting.get_children():
		if node is WorldEnvironment:
			_environment = node as WorldEnvironment
			var sky := _environment.environment.sky
			if sky != null and sky.sky_material is ProceduralSkyMaterial and env_doc.has("sky_top"):
				# The map's blue at the zenith (the rig draws it in the shade's grey) and again under
				# the horizon, where an overview would otherwise see a dark void round the map.
				var material := sky.sky_material as ProceduralSkyMaterial
				material.sky_top_color = colour(env_doc["sky_top"])
				material.ground_bottom_color = material.sky_top_color


## How far the sun's shadows reach on this map, in metres: the document's
## `environment.sun_shadow_distance`, else [param profile]'s `sun_shadow_distance` (gs-lighting
## API 10: the game's cvar via `GSLightProfile.bind_cvars`), else [constant SUN_SHADOW_FALLBACK].
static func sun_shadow_distance(env_doc: Dictionary, profile: Object = null) -> float:
	var own := float(env_doc.get("sun_shadow_distance", 0.0))
	if own > 0.0:
		return own
	if profile != null and &"sun_shadow_distance" in profile:
		var bound := float(profile.get(&"sun_shadow_distance"))
		if bound > 0.0:
			return bound
	return SUN_SHADOW_FALLBACK


## How soft the sun's shadow edges are: [param profile]'s `sun_shadow_blur` (gs-lighting API 11,
## which a game's [method _light_profile] may have changed), else [constant SUN_SHADOW_BLUR].
static func sun_shadow_blur(profile: Object = null) -> float:
	if profile != null and &"sun_shadow_blur" in profile:
		return maxf(float(profile.get(&"sun_shadow_blur")), 0.0)
	return SUN_SHADOW_BLUR


## The gs-lighting document a map's `environment` describes: brightness 380 times the square of
## `sun_energy`, a near-neutral shade tinted [param mix] towards `ambient`, and the map's own fog
## when it has `fog_end`, else a haze from 120 m out that never reaches a room.
static func box_light_document(env_doc: Dictionary, mix: float = 0.25) -> Dictionary:
	var grey := Color(0.86, 0.86, 0.90)
	var sun := colour(env_doc.get("sun_colour", [1, 1, 1]))
	var horizon := colour(env_doc.get("sky_horizon", [1, 1, 1]))
	var energy := float(env_doc.get("sun_energy", 1.0))
	var shade := grey.lerp(colour(env_doc.get("ambient"), grey), mix)
	var fog := {
		"enabled": true,
		"colour": [horizon.r, horizon.g, horizon.b],
		"start": 6300.0,
		"end": 40000.0,
		"max_density": 0.25,
	}

	if env_doc.has("fog_end"):
		var fog_colour := colour(env_doc.get("fog_colour"), horizon)
		fog = {
			"enabled": true,
			"colour": [fog_colour.r, fog_colour.g, fog_colour.b],
			"start": float(env_doc.get("fog_start", 0.0)) / METRES_PER_UNIT,
			"end": float(env_doc["fog_end"]) / METRES_PER_UNIT,
			"max_density": float(env_doc.get("fog_max", 1.0)),
		}

	return {
		"sun": {
			"colour": [sun.r, sun.g, sun.b],
			"brightness": 380.0 * energy * energy,
			"spread_degrees": 1.0,
			"ambient_colour": [shade.r, shade.g, shade.b],
		},
		"fog": fog,
	}


## What this machine draws of a map's light: gs-lighting's `painted()` with the map's fill.
## Shadows stay on in the browser, since the boxes are batched into few meshes. The ambient is 4
## times the map's `ambient_energy` and the fill 2.8, keeping rooms light and the ground dim;
## contrast 1.04 (dark trunks went black at painted()'s 1.12); glow only above white (the lamps).
## Null without gs-lighting.
static func box_light_profile(ambient_energy: float = 0.5) -> Object:
	if not ResourceLoader.exists(LIGHT_PROFILE_SCRIPT):
		return null
	var p: Object = (load(LIGHT_PROFILE_SCRIPT) as GDScript).call(&"painted")
	if p == null:
		return null
	p.set(&"sun_shadows", true)
	p.set(&"sky_below_horizon", true)
	if &"sun_shadow_blur" in p:
		p.set(&"sun_shadow_blur", SUN_SHADOW_BLUR)
	p.set(&"ambient_energy", float(p.get(&"ambient_energy")) * ambient_energy * 4.0)
	p.set(&"fill_energy", float(p.get(&"fill_energy")) * ambient_energy * 2.8)
	p.set(&"contrast", 1.04)
	p.set(&"glow_threshold", 1.0)
	return p


## Six faces of a box, outward normals, into [param tool]. No UVs: every surface material is
## mapped in world space.
static func add_box(tool: SurfaceTool, frame: Transform3D, size: Vector3) -> void:
	var h := size * 0.5
	var faces := [
		[Vector3.RIGHT, Vector3(h.x, -h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z), Vector3(h.x, -h.y, h.z)],
		[Vector3.LEFT, Vector3(-h.x, -h.y, h.z), Vector3(-h.x, h.y, h.z), Vector3(-h.x, h.y, -h.z), Vector3(-h.x, -h.y, -h.z)],
		[Vector3.UP, Vector3(-h.x, h.y, -h.z), Vector3(-h.x, h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(h.x, h.y, -h.z)],
		[Vector3.DOWN, Vector3(-h.x, -h.y, h.z), Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z)],
		[Vector3.BACK, Vector3(h.x, -h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z), Vector3(-h.x, -h.y, h.z)],
		[Vector3.FORWARD, Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, -h.y, -h.z)],
	]

	for face: Array in faces:
		var normal: Vector3 = frame.basis * (face[0] as Vector3)
		var a: Vector3 = frame * (face[1] as Vector3)
		var b: Vector3 = frame * (face[2] as Vector3)
		var c: Vector3 = frame * (face[3] as Vector3)
		var d: Vector3 = frame * (face[4] as Vector3)

		# Godot's front face winds so that (b - a) x (c - a) points AGAINST the normal (measured
		# against BoxMesh's own arrays). The corners above go round the other way, so each triangle
		# is emitted reversed; the other order is a map drawn inside out.
		for v: Vector3 in [a, c, b, a, d, c]:
			tool.set_normal(normal)
			tool.add_vertex(v)


## A box's rotation: its yaw, or a `turn` [ax, ay, az, degrees] about any axis (a ramp).
static func box_basis(box: Dictionary) -> Basis:
	var turn: Variant = box.get("turn")
	if turn is Array and (turn as Array).size() == 4:
		var axis := Vector3(float(turn[0]), float(turn[1]), float(turn[2]))
		if axis.length() > 0.0001:
			return Basis(axis.normalized(), deg_to_rad(float(turn[3])))
	return Basis(Vector3.UP, deg_to_rad(float(box.get("yaw", 0.0))))


static func v3(value: Variant) -> Vector3:
	if value is Vector3:
		return value
	if typeof(value) == TYPE_ARRAY and (value as Array).size() >= 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return Vector3.ZERO


static func colour(value: Variant, fallback: Color = Color.WHITE) -> Color:
	if typeof(value) == TYPE_ARRAY and (value as Array).size() >= 3:
		return Color(float(value[0]), float(value[1]), float(value[2]))
	return fallback


# Asking

## Where seat [param seat] in spawn group [param side] starts: `[position, yaw]`. More people
## than spawns stand in rings round them, a metre and a bit apart.
func spawn(side: String, seat: int) -> Array:
	var list: Array = (doc.get("spawns", {}) as Dictionary).get(side, [])

	if list.is_empty():
		return [Vector3(0.0, 1.0, 0.0), 0.0]

	var base: Dictionary = list[seat % list.size()]
	var lap := seat / list.size()
	var at := v3(base["at"])

	if lap > 0:
		var angle := float(lap) * 2.39996
		at += Vector3(cos(angle), 0.0, sin(angle)) * (1.1 * ceilf(float(lap) / 6.0))

	return [at, float(base.get("yaw", 0.0))]


func kill_height() -> float:
	return float(doc.get("kill_y", -30.0))


func bounds() -> AABB:
	return _bounds


## Which prop a physics query hit, from the collider and the shape index it reported; -1 for
## anything that is not a prop.
func prop_from_hit(collider: Object, shape_index: int) -> int:
	return GSMapPropQuery.from_hit(_furniture, META_PROP, collider, shape_index)


## Which live prop [param point] is on, within [constant HIT_MARGIN]; its catalogue pieces when
## it has some (gs-props' GSPropPieces), else its box. -1 for none.
func prop_containing(point: Vector3) -> int:
	var table := prop_table()
	if table == null:
		return GSMapPropQuery.containing(props, catalogue, point, HIT_MARGIN, _prop_live)
	var index := int(table.call(&"containing", point, HIT_MARGIN, 0))  # perf-lint: allow dynamic_call one call a shot
	while index >= 0 and not _prop_live(index):
		index = int(table.call(&"containing", point, HIT_MARGIN, index + 1))  # perf-lint: allow dynamic_call broken props only
	return index


## gs-sim's [code]GSSimPropBoxes[/code] holding every one of [member props] in order (broken ones too: ask
## [method _prop_live]), built on the first question after a build; null when the library lacks it or
## [member native_props] is off. A game that moves a placed prop calls [method props_moved].
func prop_table() -> RefCounted:
	if not native_props:
		return null
	if not _prop_table_asked:
		_prop_table_asked = true
		if ClassDB.class_exists(&"GSSimPropBoxes"):
			_prop_table = ClassDB.instantiate(&"GSSimPropBoxes") as RefCounted
	if _prop_table != null and _prop_table_size != props.size():
		GSMapPropQuery.fill(_prop_table, props, catalogue)
		_prop_table_size = props.size()
	return _prop_table


## Forgets the native table, so the next question reads [member props] again.
func props_moved() -> void:
	_prop_table_size = -1


func prop_id(index: int) -> StringName:
	return (props[index] as Dictionary)["id"] if index >= 0 and index < props.size() else &""


## A camera for watching the whole map from above, for somebody with nobody left to watch.
func overview() -> Transform3D:
	var centre := _bounds.get_center()
	var reach := maxf(_bounds.size.length() * 0.45, 12.0)
	var eye := centre + Vector3(reach * 0.5, reach * 0.55, reach * 0.5)
	return Transform3D(Basis.IDENTITY, eye).looking_at(centre, Vector3.UP)


func describe_lines() -> PackedStringArray:
	var lines := PackedStringArray([
		"map        %s (%s)" % [str(doc.get("name", "")), String(id())],
		"boxes      %d" % (doc.get("boxes", []) as Array).size(),
	])
	lines.append_array(_describe_counts())
	lines.append("props      %d" % props.size())
	lines.append("lights     %d" % (doc.get("lights", []) as Array).size())
	return lines
