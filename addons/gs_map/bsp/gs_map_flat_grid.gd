class_name GSMapFlatGrid
extends RefCounted
## Joins the flat cells of a displacement patch's collision triangles into larger ones; bumps keep every triangle.
##
## The converter writes a displacement as a grid of 4, 8 or 16 cells a side, two triangles each. A player's box on such ground touches many of
## them, and every motor cast tests each one, so a level floor cost several times what a brush floor does. Only the collision shape uses this: the
## drawn mesh keeps its vertices.

## Points per cell: [code]a b c, c b d[/code] with a = (row, column), b = (row + 1, column), c = (row, column + 1), d = (row + 1, column + 1).
const CELL := 6
const MIN_SIDE := 4
const MAX_SIDE := 16
## Metres a point may stand off the flat block that replaces it, per doubling of the block.
const TOLERANCE := 1.0e-4


## [param faces] (three points per triangle) with the flat cells of every whole patch joined. Triangles that form no patch are kept as they are.
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
static func merge(faces: PackedVector3Array) -> PackedVector3Array:
	@warning_ignore("integer_division")
	var cells := faces.size() / CELL
	if cells * CELL != faces.size() or cells < MIN_SIDE * MIN_SIDE:
		return faces
	var out := PackedVector3Array()
	var i := 0
	while i < cells:
		var n := _patch_side(faces, i, cells)
		if n == 0:
			out.append_array(faces.slice(i * CELL, (i + 1) * CELL))
			i += 1
		else:
			_merge_patch(faces, i * CELL, n, out)
			i += n * n
	return out


## Cells a side of the patch starting at cell [param first], 0 when none starts there. Positions are compared, not indices: a seam doubles vertices.
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
static func _patch_side(faces: PackedVector3Array, first: int, cells: int) -> int:
	var n := 1
	while n < MAX_SIDE and first + n < cells and _follows(faces, (first + n - 1) * CELL, (first + n) * CELL):
		n += 1
	if (n != 4 and n != 8 and n != 16) or first + n * n > cells:
		return 0
	for k in n * n:
		var p := (first + k) * CELL
		if faces[p + 2] != faces[p + 3] or faces[p + 1] != faces[p + 4]:
			return 0
		if k % n != 0 and not _follows(faces, p - CELL, p):
			return 0
		if k >= n:
			var above := p - n * CELL
			if faces[p] != faces[above + 1] or faces[p + 2] != faces[above + 5]:
				return 0
	return n


## Whether the cell at point [param q] continues the row of the cell at point [param p].
# hot-script: rules runs once at load or setup: terrain faces joined in gs_map_parallel_build during a map load. Per-tick work here: WRITE IT IN RUST.
static func _follows(faces: PackedVector3Array, p: int, q: int) -> bool:
	return faces[q] == faces[p + 2] and faces[q + 1] == faces[p + 5]


# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
static func _merge_patch(faces: PackedVector3Array, start: int, n: int, out: PackedVector3Array) -> void:
	var w := n + 1
	var grid := PackedVector3Array()
	grid.resize(w * w)
	for r in n:
		for q in n:
			var p := start + (r * n + q) * CELL
			grid[r * w + q] = faces[p]
			grid[(r + 1) * w + q] = faces[p + 1]
			grid[r * w + q + 1] = faces[p + 2]
			grid[(r + 1) * w + q + 1] = faces[p + 5]
	# The side of the largest flat block that starts at each grid point, 0 for none.
	var flat := PackedInt32Array()
	flat.resize(w * w)
	var side := 1
	while side <= n:
		@warning_ignore("integer_division")
		var half := side / 2
		for r in range(0, n, side):
			for q in range(0, n, side):
				var at := r * w + q
				if half > 0 and (flat[at] != half or flat[at + half] != half or flat[at + half * w] != half or flat[at + half * w + half] != half):
					continue
				if _is_flat(grid, at, w, side):
					flat[at] = side
		side *= 2
	_emit(grid, flat, 0, w, n, out)


## Whether the block of [param side] cells at [param at] is one plane whose inner points lie halfway between its corners: then the joined block
## meets its neighbours without a gap.
# hot-script: rules runs once at load or setup: terrain faces joined in gs_map_parallel_build during a map load. Per-tick work here: WRITE IT IN RUST.
static func _is_flat(grid: PackedVector3Array, at: int, w: int, side: int) -> bool:
	var a := grid[at]
	var b := grid[at + side * w]
	var c := grid[at + side]
	var d := grid[at + side * w + side]
	var normal := (b - a).cross(c - a)
	if normal.dot((b - c).cross(d - c)) <= 0.0 or absf(normal.normalized().dot(d - a)) > TOLERANCE:
		return false
	if side == 1:
		return true
	@warning_ignore("integer_division")
	var half := side / 2
	return (_halfway(grid[at + half * w], a, b) and _halfway(grid[at + half], a, c) and _halfway(grid[at + half * w + side], c, d)
			and _halfway(grid[at + side * w + half], b, d) and _halfway(grid[at + half * w + half], b, c))


# hot-script: rules runs once at load or setup: terrain faces joined in gs_map_parallel_build during a map load. Per-tick work here: WRITE IT IN RUST.
static func _halfway(point: Vector3, from: Vector3, to: Vector3) -> bool:
	return point.distance_squared_to((from + to) * 0.5) <= TOLERANCE * TOLERANCE


## Appends the block at [param at]: two triangles when it is flat (or one cell), else its four quarters.
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
static func _emit(grid: PackedVector3Array, flat: PackedInt32Array, at: int, w: int, side: int, out: PackedVector3Array) -> void:
	if side > 1 and flat[at] != side:
		@warning_ignore("integer_division")
		var half := side / 2
		_emit(grid, flat, at, w, half, out)
		_emit(grid, flat, at + half, w, half, out)
		_emit(grid, flat, at + half * w, w, half, out)
		_emit(grid, flat, at + half * w + half, w, half, out)
		return
	var b := grid[at + side * w]
	var c := grid[at + side]
	for point: Vector3 in [grid[at], b, c, c, b, grid[at + side * w + side]]:
		var _full := out.append(point)
