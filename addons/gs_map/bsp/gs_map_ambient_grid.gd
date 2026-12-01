class_name GSMapAmbientGrid
extends RefCounted

## The nearest of a map's ambient samples (21 floats each: position, then six faces of rgb) by a uniform grid, with
## exactly the full scan's answer: the same squared distance, the lower index on a tie. Built once per map; a query
## walks rings of cells outward and stops once no unvisited cell can hold a nearer sample. [GSMapBspMesh]'s
## [code]ambient_at[/code] asks it about the camera several times a second; the scan cost 3.5 ms on a large map.

## Samples a cell holds on average; at most [constant GRID_MAX] cells a side.
const PER_CELL := 4.0
const GRID_MAX := 64
## Below this many samples the scan is cheaper than the grid.
const SCAN_BELOW := 64
const STRIDE := 21

var _samples: PackedFloat32Array
var _n: int = 0
var _cell: float = 1.0
var _origin: Vector3 = Vector3.ZERO
var _dims: Vector3i = Vector3i.ONE
var _start: PackedInt32Array = PackedInt32Array()
var _items: PackedInt32Array = PackedInt32Array()
var _best_d: float = INF


func _init(samples: PackedFloat32Array) -> void:
	_samples = samples
	_n = samples.size() / STRIDE
	if _n >= SCAN_BELOW:
		_build()


## The index of the sample nearest [param point], or -1 with none.
func nearest(point: Vector3) -> int:
	if _start.is_empty():
		return nearest_scan(_samples, _n, point)
	var rel := (point - _origin) / _cell
	if not rel.is_finite():
		return nearest_scan(_samples, _n, point)
	var dx := _dims.x
	var dy := _dims.y
	var dz := _dims.z
	# a point outside the samples' box starts from the nearest edge cell
	var cx := clampi(int(floor(clampf(rel.x, -1.0, dx))), 0, dx - 1)
	var cy := clampi(int(floor(clampf(rel.y, -1.0, dy))), 0, dy - 1)
	var cz := clampi(int(floor(clampf(rel.z, -1.0, dz))), 0, dz - 1)
	var best := -1
	_best_d = INF
	for r in maxi(maxi(dx, dy), dz):
		for x in range(maxi(cx - r, 0), mini(cx + r, dx - 1) + 1):
			var ax := absi(x - cx)
			for y in range(maxi(cy - r, 0), mini(cy + r, dy - 1) + 1):
				var col := (x * dy + y) * dz
				if maxi(ax, absi(y - cy)) == r:    # on the ring's shell: the whole z column is new
					for z in range(maxi(cz - r, 0), mini(cz + r, dz - 1) + 1):
						best = _cell_best(point, col + z, best)
				else:                               # inside it: only the two z faces
					if cz - r >= 0:
						best = _cell_best(point, col + cz - r, best)
					if r > 0 and cz + r < dz:
						best = _cell_best(point, col + cz + r, best)
		# an unvisited cell lies past a face of the visited block; the nearest such face bounds its distance
		var bound := INF
		if cx - r > 0:
			bound = minf(bound, rel.x - float(cx - r))
		if cx + r + 1 < dx:
			bound = minf(bound, float(cx + r + 1) - rel.x)
		if cy - r > 0:
			bound = minf(bound, rel.y - float(cy - r))
		if cy + r + 1 < dy:
			bound = minf(bound, float(cy + r + 1) - rel.y)
		if cz - r > 0:
			bound = minf(bound, rel.z - float(cz - r))
		if cz + r + 1 < dz:
			bound = minf(bound, float(cz + r + 1) - rel.z)
		if bound == INF:
			break
		var reach := (bound - 0.001) * _cell    # the margin covers the rounding of rel
		if best >= 0 and reach > 0.0 and _best_d < reach * reach:
			break
	return best


## The nearest of the first [param n] samples by scanning them all: the specification [method nearest] equals.
static func nearest_scan(samples: PackedFloat32Array, n: int, point: Vector3) -> int:
	var best := -1 if n <= 0 else 0
	var best_d := INF
	for i in n:
		var d := point.distance_squared_to(Vector3(samples[STRIDE * i], samples[STRIDE * i + 1], samples[STRIDE * i + 2]))
		if d < best_d:
			best_d = d
			best = i
	return best


func _cell_best(point: Vector3, cell: int, best: int) -> int:
	for k in range(_start[cell], _start[cell + 1]):
		var i := _items[k]
		var d := point.distance_squared_to(Vector3(_samples[STRIDE * i], _samples[STRIDE * i + 1], _samples[STRIDE * i + 2]))
		if d < _best_d or (d == _best_d and i < best):
			_best_d = d
			best = i
	return best


func _build() -> void:
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for i in _n:
		var p := Vector3(_samples[STRIDE * i], _samples[STRIDE * i + 1], _samples[STRIDE * i + 2])
		lo = lo.min(p)
		hi = hi.max(p)
	if not (lo.is_finite() and hi.is_finite()):
		return    # a broken sample: every query scans
	var extent := (hi - lo).max(Vector3(0.001, 0.001, 0.001))
	_cell = maxf(pow(extent.x * extent.y * extent.z * PER_CELL / float(_n), 1.0 / 3.0),
			maxf(maxf(extent.x, extent.y), extent.z) / float(GRID_MAX))
	_origin = lo
	_dims = Vector3i(int(extent.x / _cell) + 1, int(extent.y / _cell) + 1, int(extent.z / _cell) + 1)
	var cells := _dims.x * _dims.y * _dims.z
	var of := PackedInt32Array()
	of.resize(_n)
	var count := PackedInt32Array()
	count.resize(cells + 1)
	count.fill(0)
	for i in _n:
		var rel := (Vector3(_samples[STRIDE * i], _samples[STRIDE * i + 1], _samples[STRIDE * i + 2]) - lo) / _cell
		var x := mini(int(rel.x), _dims.x - 1)
		var y := mini(int(rel.y), _dims.y - 1)
		var c := (x * _dims.y + y) * _dims.z + mini(int(rel.z), _dims.z - 1)
		of[i] = c
		count[c + 1] += 1
	for c in cells:
		count[c + 1] += count[c]
	_start = count.duplicate()
	_items.resize(_n)
	for i in _n:    # in index order, so each cell lists its samples lowest index first
		_items[count[of[i]]] = i
		count[of[i]] += 1
