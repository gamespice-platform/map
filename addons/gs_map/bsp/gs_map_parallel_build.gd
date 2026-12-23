class_name GSMapParallelBuild
extends RefCounted
## The pure-CPU stages of loading a converted world, on the worker pool when [code]map_load_threads[/code] is not 0.
##
## Every task reads frozen data and returns arrays; scenes, meshes, shapes and textures are made on the calling thread, in index order, so the result is the same for any worker count.

## Entries per worker in flight at once: the arrays of a whole map are never held together.
const PER_WORKER := 4

## Process-wide default for [member GSMapBspMesh.load_threads] and [member GSMapSurfaces.load_threads]; a game copies its cvar here once. 0 is off, -1 automatic ([method GSParallel.resolve_workers]).
static var default_workers: int = 0


## How many items one fork carries for [param workers].
static func batch_size(workers: int) -> int:
	return maxi(GSParallel.resolve_workers(workers), 1) * PER_WORKER


# "world" below is a GSMapBspMesh, typed RefCounted: the mesh scripts name this file, so naming the mesh back
# would keep both parsers alive.

## [method GSMapBspMesh.surface_arrays] merged per list of records in [param lists]; slot i is lists[i]'s.
static func merged(world: RefCounted, lists: Array, workers: int) -> Array:
	return GSParallel.run(func(i: int) -> Variant: return world._merged_arrays(lists[i]), lists.size(), &"map.mesh", workers)


## Hull points of [param recs] minus [param origin], one [PackedVector3Array] per record.
static func hull_points(world: RefCounted, recs: Array, origin: Vector3, workers: int) -> Array:
	return GSParallel.run(func(i: int) -> Variant:
		var p := int(recs[i]["point_offset"])
		var pts: PackedVector3Array = world._blob.slice(p, p + 12 * int(recs[i]["point_count"])).to_vector3_array()
		for k in pts.size():
			pts[k] -= origin
		return pts, recs.size(), &"map.hulls", workers)


## Triangle faces (three points per index) of [param recs] minus [param origin], one array per record, flat ground joined by [GSMapFlatGrid].
static func concave_faces(world: RefCounted, recs: Array, origin: Vector3, workers: int) -> Array:
	return GSParallel.run(func(i: int) -> Variant:
		var a: Array = world.surface_arrays(recs[i])
		var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var index: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		var faces := PackedVector3Array()
		faces.resize(index.size())
		for k in index.size():
			faces[k] = verts[index[k]] - origin
		return GSMapFlatGrid.merge(faces), recs.size(), &"map.faces", workers)


## Decodes and mip-maps image files on workers, a batch at a time, and returns path -> [ImageTexture] (made here, on the calling thread). A file that does not decode is left out.
static func textures(paths: PackedStringArray, workers: int, max_size: int = 0, half_masks: bool = false, half_normals: bool = false) -> Dictionary:
	var out := {}
	var step := batch_size(workers)
	for from in range(0, paths.size(), step):
		var n := mini(step, paths.size() - from)
		var images := GSParallel.run(func(i: int) -> Variant:
			var img := Image.load_from_file(paths[from + i])
			if img != null:
				GSMapImagePrep.shrink_image(img, paths[from + i], max_size, half_masks, half_normals)
			return img, n, &"map.textures", workers)
		for i in n:
			if images[i] != null:
				GSMapImagePrep.compress_image(images[i])
				out[paths[from + i]] = ImageTexture.create_from_image(images[i])
	return out


## [method textures] that yields a frame whenever [param slice_ms] has passed since the last one, so the main loop (GameSpice Cloud's fetch callbacks, the loading cover) runs between images. A coroutine: `await` it.
##
## The decode of a batch runs as a pool task the main thread polls (yielding a frame whenever the slice is used up), and the VRAM compress (main thread only, see [method GSMapImagePrep.compress_image]) checks the slice after every image: one batch of big sets compressed in a row was a multi-second frame.
static func textures_async(paths: PackedStringArray, workers: int, max_size: int = 0, half_masks: bool = false, slice_ms: int = 8, half_normals: bool = false) -> Dictionary:
	var out := {}
	var step := batch_size(workers)
	var tree := Engine.get_main_loop() as SceneTree
	var pooled := tree != null and GSParallel.resolve_workers(workers) > 0
	var slice_from := Time.get_ticks_msec()
	for from in range(0, paths.size(), step):
		var n := mini(step, paths.size() - from)
		var decode := func(i: int) -> Variant:
			var img := Image.load_from_file(paths[from + i])
			if img != null:
				GSMapImagePrep.shrink_image(img, paths[from + i], max_size, half_masks, half_normals)
			return img
		var images: Array = []
		if pooled:
			images.resize(n)    # every slot exists before the fork: workers write elements, never the size
			var group := WorkerThreadPool.add_group_task(func(i: int) -> void: images[i] = decode.call(i),
				n, mini(GSParallel.resolve_workers(workers), n), true, "map.textures")
			while not WorkerThreadPool.is_group_task_completed(group):
				if Time.get_ticks_msec() - slice_from >= slice_ms:
					await tree.process_frame
					slice_from = Time.get_ticks_msec()
				else:
					OS.delay_usec(250)    # slice time left: wait here rather than give the frame away
			WorkerThreadPool.wait_for_group_task_completion(group)
		else:
			images = GSParallel.run(decode, n, &"map.textures", workers)
		for i in n:
			if images[i] == null:
				continue
			GSMapImagePrep.compress_image(images[i])
			out[paths[from + i]] = ImageTexture.create_from_image(images[i])
			images[i] = null    # drop the decoded copy now, not at the end of the batch
			if tree != null and Time.get_ticks_msec() - slice_from >= slice_ms:
				await tree.process_frame
				slice_from = Time.get_ticks_msec()
	return out


## The mean of the sky-facing (+y) ambient cube face over [param n] samples of 21 floats.
static func sky_mean(ambient: PackedFloat32Array, n: int) -> Vector3:
	var c := Vector3.ZERO
	for i in n:
		var o := 21 * i + 3 + 3 * 2
		c += Vector3(ambient[o], ambient[o + 1], ambient[o + 2])
	return c / float(n)
