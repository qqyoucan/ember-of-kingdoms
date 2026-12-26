class_name EOKFormation
extends RefCounted
## Formation slot layouts. Local space: x = right, y = forward (front rank first).
## Slot 0..n-1 are ordered front-to-back so casualties are refilled from behind.

static func default_cols(kind: String, count: int) -> int:
	# columns scale with squad size so 60-man blocks stay battle-line shaped
	match kind:
		"line": return mini(count, maxi(10, int(round(sqrt(float(count)) * 2.6))))
		"column": return maxi(3, int(round(sqrt(float(count)) * 0.6)))
		"shieldwall": return mini(count, maxi(8, int(round(sqrt(float(count)) * 2.0))))
		"spearwall": return mini(count, maxi(7, int(round(sqrt(float(count)) * 1.7))))
		"skirmish": return mini(count, maxi(7, int(round(sqrt(float(count)) * 1.6))))
		"square": return 9
		"wedge": return 9
		_: return maxi(5, int(round(sqrt(float(count)) * 1.45)))  # block

static func spacing_mul(kind: String) -> float:
	match kind:
		"shieldwall": return 0.82
		"spearwall": return 0.92
		"skirmish": return 1.9
		"column": return 1.0
		_: return 1.0

## Returns Array[Vector2] of local offsets for `count` soldiers.
static func slots(kind: String, count: int, cols: int, spacing: float) -> Array:
	var out: Array = []
	if count <= 0:
		return out
	cols = clampi(cols, 1, count)
	var sp = spacing * spacing_mul(kind)
	match kind:
		"wedge":
			# Triangle: rows widen backwards, apex at front centre.
			var placed = 0
			var row = 0
			while placed < count:
				var in_row = mini(1 + row * 2, count - placed)
				for i in in_row:
					var x = (float(i) - float(in_row - 1) * 0.5) * sp
					out.append(Vector2(x, -float(row) * sp))
					placed += 1
				row += 1
			_center(out)
		"square":
			# Hollow square perimeter, front side first.
			var side = maxi(3, int(ceil(float(count) / 4.0)) + 1)
			var ring: Array = []
			for i in side: ring.append(Vector2(i, 0))                    # front
			for i in range(1, side): ring.append(Vector2(side - 1, i))  # right
			for i in range(side - 2, -1, -1): ring.append(Vector2(i, side - 1))  # back
			for i in range(side - 2, 0, -1): ring.append(Vector2(0, i))  # left
			for i in mini(count, ring.size()):
				var g: Vector2 = ring[i]
				out.append(Vector2((g.x - float(side - 1) * 0.5) * sp, (float(side - 1) * 0.5 - g.y) * sp))
			while out.size() < count:  # overflow inside
				out.append(Vector2.ZERO)
		_:
			var rows = int(ceil(float(count) / float(cols)))
			for i in count:
				var r = i / cols
				var c = i % cols
				var in_row = mini(cols, count - r * cols)
				var x = (float(c) - float(in_row - 1) * 0.5) * sp
				var y = (float(rows - 1) * 0.5 - float(r)) * sp
				out.append(Vector2(x, y))
	return out

static func _center(arr: Array) -> void:
	if arr.is_empty():
		return
	var c = Vector2.ZERO
	for v in arr:
		c += v
	c /= float(arr.size())
	for i in arr.size():
		arr[i] = arr[i] - c

static func width_of(kind: String, count: int, cols: int, spacing: float) -> float:
	var s = slots(kind, count, cols, spacing)
	var mn = 1e9
	var mx = -1e9
	for v in s:
		mn = minf(mn, v.x)
		mx = maxf(mx, v.x)
	return maxf(1.0, mx - mn + spacing)

## P0.8.1 engine crew stations: ram crew pushes from both sides and
## the rear (never inside the hull); catapult crew stands clear behind.
static func engine_crew_slots(engine: String, count: int) -> Array:
	var out: Array = []
	if engine == "ram":
		for i in count:
			if i < count - 4:
				var side = -1.0 if i % 2 == 0 else 1.0
				var rank = i / 2
				out.append(Vector2(side * 3.65, 2.6 - float(rank) * 0.95))
			else:
				out.append(Vector2((float(i - (count - 4)) - 1.5) * 1.15, -4.75))
	elif engine == "catapult":
		for i in count:
			var side2 = -1.0 if i % 2 == 0 else 1.0
			out.append(Vector2(side2 * (2.2 + float(i / 4) * 0.9),
				-1.5 - float(i % 4) * 0.95))
	return out
