class_name EOKTerrain
extends RefCounted
## Deterministic battlefield heightfield shared by simulation and rendering.
## World units are metres. Battlefield spans roughly [-85, 85] on x/z.
##
## P0.7 random terrain: configure(kind, seed) with kind in
## plain / hills / forest / river. The seed drives relief amplitude and
## frequencies, ridge position/angle, dune direction/frequency, river
## meander, ford position, road course and forest grove centres/radii.
##
## Fairness by construction: the field is 180-degree rotationally
## symmetric, height(x, z) == height(-x, -z) and likewise forest
## density, so neither army gets better ground. Every term is an even
## function under (x, z) -> (-x, -z): cos*cos / sin*sin relief, ridge
## lines in opposite pairs, |x|/|z| shoulders, cos-shaped dunes, and
## river_z / road_x are odd functions (no phase term). Fords sit at the
## road crossing (origin) plus a symmetric pair at x = +-ford_x.
## Army areas are flattened by symmetric ellipses so both deployment
## zones stay gentle; the river never enters a deployment zone
## (|river_z| <= ~7.5m, deployment starts at |z| = 12m).

const SIZE := 170.0
const KINDS := ["plain", "hills", "forest", "river"]
const DEFAULT_KIND := "river"
const DEFAULT_SEED := 20261226

static var _configured := false
static var _kind := DEFAULT_KIND
static var _seed := DEFAULT_SEED
static var _p: Dictionary = {}

## Per-kind character. relief/ridge/shoulder/dune shape the heightfield,
## river is water strength (0 = dry ditch .. 1 = full river),
## forest scales grove density, trees/rocks feed the renderer caps.
const KIND_PARAMS := {
	"plain": {"relief": 0.38, "ridge": 1.0, "shoulder": 1.6, "dune": 0.55,
		"river": 0.12, "forest": 0.35, "trees": 90, "rocks": 60, "groves": 2},
	"hills": {"relief": 1.30, "ridge": 5.6, "shoulder": 5.0, "dune": 0.75,
		"river": 0.35, "forest": 0.55, "trees": 190, "rocks": 210, "groves": 3},
	"forest": {"relief": 0.75, "ridge": 2.2, "shoulder": 2.8, "dune": 0.60,
		"river": 0.55, "forest": 1.55, "trees": 560, "rocks": 70, "groves": 5},
	"river": {"relief": 1.00, "ridge": 3.4, "shoulder": 3.8, "dune": 0.85,
		"river": 1.00, "forest": 0.90, "trees": 270, "rocks": 110, "groves": 3},
	# P0.8 siege ground: flat black-desert approach, no river, sparse
	# dead trees outside the walls, clear interior. Not in KINDS, so the
	# random-terrain picker and its symmetry tests never see it.
	"siege": {"relief": 0.30, "ridge": 0.6, "shoulder": 1.2, "dune": 0.50,
		"river": 0.0, "forest": 0.22, "trees": 80, "rocks": 70, "groves": 2},
}

static func configure(kind: String, seed_value: int) -> void:
	_kind = kind if kind in KINDS or kind == "siege" else DEFAULT_KIND
	_seed = seed_value
	var rng = RandomNumberGenerator.new()
	# deterministic per (kind, seed): kind folded in so the same numeric
	# seed still gives a different field per kind
	rng.seed = int(hash(_kind)) * 1000003 + seed_value * 9176 + 12345
	var base: Dictionary = KIND_PARAMS[_kind]
	_p = base.duplicate()
	# relief waves: frequencies + amplitudes from the seed
	_p["f1"] = rng.randf_range(0.016, 0.026)
	_p["g1"] = rng.randf_range(0.012, 0.022)
	_p["a1"] = rng.randf_range(3.6, 5.0)
	_p["f2"] = rng.randf_range(0.034, 0.052)
	_p["g2"] = rng.randf_range(0.028, 0.046)
	_p["a2"] = rng.randf_range(2.0, 3.2)
	_p["f3"] = rng.randf_range(0.08, 0.13)
	_p["g3"] = rng.randf_range(0.06, 0.11)
	_p["a3"] = rng.randf_range(0.6, 1.2)
	# two ridge-line pairs (offset +-d along their normal)
	_p["ridge_ang"] = rng.randf_range(0.0, PI)
	_p["ridge_off"] = rng.randf_range(38.0, 54.0)
	_p["ridge_w"] = rng.randf_range(11.0, 16.0)
	_p["ridge2_ang"] = float(_p["ridge_ang"]) + rng.randf_range(1.0, 1.9)
	_p["ridge2_off"] = rng.randf_range(44.0, 60.0)
	_p["ridge2_w"] = rng.randf_range(12.0, 18.0)
	# black-desert dunes: crest direction + frequency from the seed
	_p["dune_ang"] = rng.randf_range(0.6, 1.2)
	_p["dune_f"] = rng.randf_range(0.13, 0.19)
	# river meander (odd function) + symmetric side fords
	if _kind == "river":
		_p["river_a"] = rng.randf_range(3.4, 5.2)
	else:
		_p["river_a"] = rng.randf_range(2.0, 3.6)
	_p["river_f"] = rng.randf_range(0.024, 0.036)
	_p["river_b"] = rng.randf_range(1.0, 2.2)
	_p["river_g"] = rng.randf_range(0.008, 0.016)
	_p["ford_x"] = rng.randf_range(38.0, 48.0)
	# road course (odd function)
	_p["road_a"] = rng.randf_range(6.0, 10.0)
	_p["road_f"] = rng.randf_range(0.020, 0.032)
	_p["road_b"] = rng.randf_range(2.0, 4.5)
	_p["road_g"] = rng.randf_range(0.008, 0.015)
	_p["noise_f"] = rng.randf_range(0.12, 0.20)
	_p["noise_g"] = rng.randf_range(0.10, 0.18)
	# forest groves in opposite pairs (centre, mirrored centre)
	var groves: Array = []
	var n_groves = int(base["groves"])
	for i in n_groves:
		var cx = 0.0
		var cz = 0.0
		match i:
			0:  # east flank grove
				cx = rng.randf_range(46.0, 60.0)
				cz = rng.randf_range(-16.0, 16.0)
			1:  # south back grove (mirror: north back) - ambush ground
				cx = rng.randf_range(-28.0, 28.0)
				cz = rng.randf_range(48.0, 62.0)
			2:  # north-west grove (mirror: south-east)
				cx = rng.randf_range(-60.0, -44.0)
				cz = rng.randf_range(-40.0, -18.0)
			3:  # centre-east woods edge
				cx = rng.randf_range(40.0, 54.0)
				cz = rng.randf_range(-8.0, 14.0)
			_:  # centre-west woods edge
				cx = rng.randf_range(-54.0, -40.0)
				cz = rng.randf_range(-14.0, 8.0)
		var rad = rng.randf_range(20.0, 30.0) if _kind == "forest" \
			else rng.randf_range(17.0, 26.0)
		groves.append(Vector3(cx, cz, rad))
		groves.append(Vector3(-cx, -cz, rad))
	_p["groves"] = groves
	_configured = true

static func _ensure() -> void:
	if not _configured:
		configure(DEFAULT_KIND, DEFAULT_SEED)

static func kind() -> String:
	_ensure()
	return _kind

static func seed_value() -> int:
	_ensure()
	return _seed

static func kind_name() -> String:
	_ensure()
	return {"plain": "平原", "hills": "丘陵高地", "forest": "森林",
		"river": "河谷渡口", "siege": "攻城"}.get(_kind, _kind)

static func river_strength() -> float:
	_ensure()
	return float(_p["river"])

static func tree_cap() -> int:
	_ensure()
	return int(_p["trees"])

static func rock_count() -> int:
	_ensure()
	return int(_p["rocks"])

static func groves() -> Array:
	_ensure()
	return _p["groves"]

## Ford points on the river: road crossing at the origin plus the
## symmetric flank pair. All inside the field, all reachable.
static func ford_points() -> Array:
	_ensure()
	var fx = float(_p["ford_x"])
	return [Vector2.ZERO, Vector2(fx, river_z(fx)), Vector2(-fx, river_z(-fx))]

static func ford_distance(x: float, z: float) -> float:
	_ensure()
	var fx = float(_p["ford_x"])
	var d = Vector2(x, z).length()
	d = minf(d, Vector2(x - fx, z - river_z(fx)).length())
	d = minf(d, Vector2(x + fx, z - river_z(-fx)).length())
	return d

## The ford minimising the detour from -> ford -> to.
static func nearest_ford(from_pos: Vector2, to_pos: Vector2) -> Vector2:
	var best = Vector2.ZERO
	var best_cost = 1e18
	for f in ford_points():
		var cost = from_pos.distance_to(f) + f.distance_to(to_pos)
		if cost < best_cost:
			best_cost = cost
			best = f
	return best

## True when standing in real water away from a ford (wading penalty,
## ▼渡河 label). Dry ditch / shallow stream kinds never count.
static func in_river(x: float, z: float) -> bool:
	_ensure()
	return float(_p["river"]) > 0.6 and river_distance(x, z) < 3.4 \
		and ford_distance(x, z) > 5.0

static func height(x: float, z: float) -> float:
	_ensure()
	var relief = float(_p["relief"])
	var h = 0.0
	h += float(_p["a1"]) * cos(x * float(_p["f1"])) * cos(z * float(_p["g1"]))
	h += float(_p["a2"]) * sin(x * float(_p["f2"])) * sin(z * float(_p["g2"]))
	h += float(_p["a3"]) * cos(x * float(_p["f3"]) + z * float(_p["g3"]))
	h *= relief
	# army-area weight (symmetric ellipses over both deployment zones):
	# ridges and relief are damped there so deploy ground stays gentle
	var army_w = 0.0
	for cz in [38.0, -38.0]:
		var en = Vector2(x / 72.0, (z - cz) / 36.0).length()
		army_w = maxf(army_w, 1.0 - smoothstep(0.45, 1.15, en))
	# ridge pairs, kept out of the river band and the centre so the
	# crossing ground stays readable; flanks/back carry the high ground
	var ridge_gate = maxf(smoothstep(12.0, 30.0, absf(z)),
		smoothstep(48.0, 72.0, absf(x))) * (1.0 - 0.82 * army_w)
	for spec in [[_p["ridge_ang"], _p["ridge_off"], _p["ridge_w"], 1.0],
			[_p["ridge2_ang"], _p["ridge2_off"], _p["ridge2_w"], 0.72]]:
		var nx = cos(float(spec[0]))
		var nz = sin(float(spec[0]))
		var d = x * nx + z * nz
		var off = float(spec[1])
		var w = float(spec[2])
		var e1 = (d - off) / w
		var e2 = (d + off) / w
		h += float(_p["ridge"]) * float(spec[3]) * ridge_gate \
			* (exp(-e1 * e1) + exp(-e2 * e2))
	# raised shoulders east/west and far north/south
	var shoulder = float(_p["shoulder"])
	h += shoulder * smoothstep(40.0, 84.0, absf(x))
	h += shoulder * 0.62 * smoothstep(50.0, 85.0, absf(z))
	# black-desert dune crests (cos-shaped: even, sharp crest, soft trough)
	var dune_u = x * cos(float(_p["dune_ang"])) + z * sin(float(_p["dune_ang"]))
	var dune_c = cos(dune_u * float(_p["dune_f"]))
	h += float(_p["dune"]) * signf(dune_c) * pow(absf(dune_c), 1.6)
	h += float(_p["dune"]) * 0.3 * cos(dune_u * float(_p["dune_f"]) * 2.6)
	# gentler (not flat) central fighting ground
	var flat = smoothstep(14.0, 44.0, Vector2(x, z * 0.8).length())
	h *= lerpf(0.45, 1.0, flat)
	# army-area flattening keeps default positions and deploy core gentle;
	# soft cap stops ridge+shoulder stacks making cliffs in deploy corners
	h *= 1.0 - 0.68 * army_w
	h = lerpf(h, 5.0 * tanh(h / 5.0), army_w)
	# river valley carve, shallow at the fords; plain keeps a dry ditch
	var strength = float(_p["river"])
	var rd_river = river_distance(x, z)
	var ford = smoothstep(8.0, 3.5, ford_distance(x, z))
	h *= 1.0 - 0.68 * ford * strength  # gentle ford approaches
	h -= strength * lerpf(1.5, 0.45, ford) * smoothstep(6.5, 1.5, rd_river)
	# road corridor: cut into slopes, still follows the relief
	var rd = road_distance(x, z)
	h *= lerpf(0.55, 1.0, smoothstep(2.4, 8.0, rd))
	if _kind == "siege":
		# P0.8: the fortress sits on levelled ash. Interior, wall band
		# and plaza are flat; the approach keeps gentle black dunes.
		var flat_w = maxf(smoothstep(-14.0, -24.0, z),
			1.0 - smoothstep(5.0, 11.0, absf(z + 28.0)))
		h = lerpf(h * 0.45, 0.15, flat_w)
	return h

## Surface gradient (dh/dx, dh/dz) by finite difference.
static func gradient(x: float, z: float) -> Vector2:
	var e = 1.2
	return Vector2(
		(height(x + e, z) - height(x - e, z)) / (2.0 * e),
		(height(x, z + e) - height(x, z - e)) / (2.0 * e))

## Movement speed factor from slope along a direction + river/mud.
## Uphill slower, downhill slightly faster; wading slow except at fords.
static func speed_factor(x: float, z: float, dir: Vector2) -> float:
	_ensure()
	var g = gradient(x, z)
	var slope = g.dot(dir)
	var f = clampf(1.0 - slope * 0.85, 0.55, 1.18)
	var strength = float(_p["river"])
	if strength > 0.6:
		var rd = river_distance(x, z)
		if rd < 3.4 and ford_distance(x, z) > 5.0:
			f *= 0.62  # wading: slow, not a wall (ford still far faster)
		elif rd < 6.5 and ford_distance(x, z) > 6.0:
			f *= 0.85
	elif strength > 0.3:
		if river_distance(x, z) < 3.4 and ford_distance(x, z) > 5.0:
			f *= 0.78
	return f

static func road_x(z: float) -> float:
	_ensure()
	return float(_p["road_a"]) * sin(z * float(_p["road_f"])) \
		+ float(_p["road_b"]) * sin(z * float(_p["road_g"]))

static func road_distance(x: float, z: float) -> float:
	return absf(x - road_x(z))

## River runs east-west across the middle, meandering (odd function:
## river_z(-x) == -river_z(x), so the banks mirror between armies).
static func river_z(x: float) -> float:
	_ensure()
	return float(_p["river_a"]) * sin(x * float(_p["river_f"])) \
		+ float(_p["river_b"]) * sin(x * float(_p["river_g"]))

static func river_distance(x: float, z: float) -> float:
	return absf(z - river_z(x))

## Default army positions (both sides); groves never block these.
const ARMY_POSITIONS := [Vector2(-12, 28), Vector2(12, 28), Vector2(0, 43),
	Vector2(-42, 36), Vector2(42, 38)]

static func forest_density(x: float, z: float) -> float:
	_ensure()
	if _kind == "siege" and (z < -16.0 or absf(z + 28.0) < 9.0):
		return 0.0  # P0.8: no woods inside the walls or against them
	var d = 0.0
	for g in _p["groves"]:
		var gv: Vector3 = g
		d = maxf(d, 1.0 - Vector2(x - gv.x, z - gv.y).length() / gv.z)
	d += 0.16 * sin(x * float(_p["noise_f"])) * sin(z * float(_p["noise_g"]))
	d *= float(_p["forest"])
	if road_distance(x, z) < 5.0:
		d *= 0.05
	if river_distance(x, z) < 5.0:
		d *= 0.1
	if Vector2(x, z).length() < 30.0:
		d *= 0.1
	# keep both armies' default ground clear of dense woods
	for p in ARMY_POSITIONS:
		for s in [1.0, -1.0]:
			var dd = Vector2(x - p.x * s, z - p.y * s).length()
			if dd < 16.0:
				d *= 0.08 + 0.92 * smoothstep(7.0, 16.0, dd)
	return clampf(d, 0.0, 1.0)
