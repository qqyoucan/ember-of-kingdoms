class_name EOKBattlefieldRenderer
extends Node3D
## Rendering only: terrain, trees, instanced pixel soldiers, flags, arrows, fx.
## Reads simulation state; never writes back into it.

var sim: EOKBattleSim
var soldier_mm: MultiMesh
var shadow_mm: MultiMesh
var flag_mm: MultiMesh
var pole_mm: MultiMesh
var ring_mm: MultiMesh
var arrow_mm: MultiMesh
var fx_mm: MultiMesh
var fx_pool: Array = []
const FX_MAX := 900
const ARROW_MAX := 360
var rng = RandomNumberGenerator.new()
var preview_line: MeshInstance3D
var order_lines: MeshInstance3D
var deploy_zone: MeshInstance3D
var hp_bg_mm: MultiMesh
var hp_fg_mm: MultiMesh
var cam_size_ref: float = 62.0
var preview_dots: MultiMesh
var blood_mm: MultiMesh
var face_shaft_mm: MultiMesh
var face_head_mm: MultiMesh
var adv_mm: MultiMesh  # P0.6 position-advantage triangle by the banner
var crossbar_mm: MultiMesh  # P0.6 Roman vexillum crossbar (humans)
# P0.8 siege visuals
var siege_root: Node3D
var gate_doors: Array = []
var wall_groups: Array = []
var rubble_groups: Array = []
var tower_tops: Array = []
var ballistae: Array = []
var engine_nodes: Dictionary = {}
var ladder_nodes: Array = []
var plaza_flag: MeshInstance3D
var capture_ring: MeshInstance3D
var struct_hp_bg: MultiMesh
var struct_hp_fg: MultiMesh
var stone_mm: MultiMesh
var bolt_mm: MultiMesh          # P0.8.3 thick ballista bolts
var crack_mm: MultiMesh         # P0.8.3 masonry crack/scorch decals
var ballista_arms: Array = []   # animated arm groups per tower
var ballista_bolts: Array = []  # loaded bolt meshes per tower
var brazier_t: float = 0.0
var fx_time: float = 0.0
const CORPSE_CAP := 340

const TYPE_IDX := {"sword": 0, "spear": 1, "archer": 2, "crossbow": 3, "light_cav": 4, "heavy_cav": 5, "ram": 0, "catapult": 0}
const ICON_IDX := {"sword": 0, "spear": 1, "archer": 2, "crossbow": 3, "light_cav": 4, "heavy_cav": 5, "ram": 6, "catapult": 7}
## Sun direction (direction light travels): from the north-west side-above
## toward the south-east. Directional light, Tyndall beams, ground light
## pools, long shadows and soldier side-light all share this one vector.
const SUN_DIR := Vector3(0.52, -0.68, 0.44)

func build(p_sim: EOKBattleSim) -> void:
	sim = p_sim
	rng.seed = EOKTerrain.seed_value() * 2654435761 % 2147483647 + 777  # P0.7 terrain seed
	_build_environment()
	_build_terrain()
	_build_vegetation()
	_build_soldiers()
	_build_flags_rings()
	_build_arrows_fx()
	_build_preview()
	_build_deploy_zone()
	_build_hp_bars()
	_build_blood_and_facing()
	_build_field_boundary()
	if sim.siege:
		_build_siege()

func _build_environment() -> void:
	# Desperate continent, high contrast: deep cold shadow, hard pale-gold
	# sun slanting from the north-west side-above through ash haze.
	# Contrast comes from light/shadow separation, not saturation.
	var sun = DirectionalLight3D.new()
	add_child(sun)
	sun.global_transform = Transform3D(
		Basis.looking_at(SUN_DIR.normalized(), Vector3.UP), Vector3.ZERO)
	sun.light_color = Color(1.0, 0.94, 0.86)  # pale gold through ash
	sun.light_energy = 1.78
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.88  # deep, solid shadows
	sun.shadow_bias = 0.08
	sun.shadow_normal_bias = 2.6  # low sun: kill striped shadow acne on ash
	sun.directional_shadow_max_distance = 260.0
	var we = WorldEnvironment.new()
	var env = Environment.new()
	# sky gradient: dark slate zenith, warm ash glow at the horizon
	var sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.16, 0.19, 0.24)
	sky_mat.sky_horizon_color = Color(0.42, 0.44, 0.47)
	sky_mat.sky_curve = 0.09
	sky_mat.sky_energy_multiplier = 1.15
	sky_mat.ground_bottom_color = Color(0.10, 0.09, 0.08)
	sky_mat.ground_horizon_color = Color(0.24, 0.25, 0.27)
	sky_mat.sun_angle_max = 28.0
	sky_mat.sun_curve = 0.06
	var sky = Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.30, 0.35, 0.43)  # cold blue-grey shadow fill
	env.ambient_light_energy = 0.52
	env.fog_enabled = true
	env.fog_light_color = Color(0.36, 0.38, 0.42)  # warm toward the sun
	env.fog_sun_scatter = 0.42
	env.fog_density = 0.00082  # far field sinks into haze but stays readable
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.58
	env.adjustment_brightness = 1.02
	env.adjustment_contrast = 1.30
	we.environment = env
	add_child(we)
	_build_god_rays()
	_build_ashfall()

## Tyndall beams: [ground point, width, length, intensity]. A few main
## shafts over the forest edges and fighting ground, fixed in world space
## along SUN_DIR; camera rotation does not move them.
const BEAMS := [
	[Vector2(-40, -34), 13.0, 78.0, 0.85],
	[Vector2(-16, -12), 9.0, 72.0, 0.70],
	[Vector2(8, -38), 15.0, 84.0, 0.95],
	[Vector2(34, -20), 10.0, 74.0, 0.75],
	[Vector2(-34, 16), 11.0, 76.0, 0.80],
	[Vector2(16, 6), 8.0, 68.0, 0.62],
	[Vector2(44, 28), 13.0, 80.0, 0.85],
	[Vector2(-56, 38), 10.0, 74.0, 0.70],
]

## Fake-volumetric light shafts: crossed soft quads per beam plus a warm
## light pool where each shaft lands. Approximation, not true volumetrics.
func _build_god_rays() -> void:
	var axis = SUN_DIR.normalized()
	var w1 = Vector3.UP.cross(axis).normalized()
	var w2 = axis.cross(w1).normalized()
	var verts = PackedVector3Array()
	var normals = PackedVector3Array()
	var colors = PackedColorArray()
	var uvs = PackedVector2Array()
	var pool_verts = PackedVector3Array()
	var pool_colors = PackedColorArray()
	var pool_uvs = PackedVector2Array()
	var hd = Vector2(SUN_DIR.x, SUN_DIR.z).normalized()  # sun azimuth on ground
	var hp = Vector2(-hd.y, hd.x)
	for beam in BEAMS:
		var gp: Vector2 = beam[0]
		var width: float = beam[1]
		var length: float = beam[2]
		var inten: float = beam[3]
		var ground = Vector3(gp.x, EOKTerrain.height(gp.x, gp.y), gp.y)
		var top = ground - axis * length
		var bottom = ground + axis * 5.0
		var tint = Color(1.0, 0.92, 0.80, inten * 0.13)
		for wdir in [w1, w2]:
			var nrm = axis.cross(wdir).normalized()
			var quad = [
				[top - wdir * width * 0.5, Vector2(0, 0)],
				[top + wdir * width * 0.5, Vector2(1, 0)],
				[bottom + wdir * width * 0.62, Vector2(1, 1)],
				[bottom - wdir * width * 0.62, Vector2(0, 1)],
			]
			for idx in [0, 1, 2, 0, 2, 3]:
				verts.append(quad[idx][0])
				normals.append(nrm)
				colors.append(tint)
				uvs.append(quad[idx][1])
		# light pool: terrain-conforming ellipse stretched along sun azimuth
		var centre = gp + hd * width * 0.35
		var r_along = width * 0.95
		var r_across = width * 0.58
		var seg = 10
		var grid: Array = []
		for j in seg + 1:
			var row: Array = []
			for i in seg + 1:
				var u = float(i) / float(seg)
				var v = float(j) / float(seg)
				var p = centre + hd * (u - 0.5) * 2.0 * r_along \
					+ hp * (v - 0.5) * 2.0 * r_across
				row.append([Vector3(p.x, EOKTerrain.height(p.x, p.y) + 0.14, p.y),
					Vector2(u, v)])
			grid.append(row)
		for j in seg:
			for i in seg:
				for cell in [grid[j][i], grid[j][i + 1], grid[j + 1][i + 1],
						grid[j][i], grid[j + 1][i + 1], grid[j + 1][i]]:
					pool_verts.append(cell[0])
					pool_uvs.append(cell[1])
					pool_colors.append(Color(0.92, 0.90, 0.84, inten * 0.15))
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var beam_mesh = ArrayMesh.new()
	beam_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var beam_mat = ShaderMaterial.new()
	beam_mat.shader = load("res://assets/shaders/god_ray.gdshader")
	beam_mat.render_priority = 6
	beam_mesh.surface_set_material(0, beam_mat)
	var beams_mi = MeshInstance3D.new()
	beams_mi.mesh = beam_mesh
	beams_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beams_mi.custom_aabb = AABB(Vector3(-140, -20, -140), Vector3(280, 140, 280))
	add_child(beams_mi)
	var parrays = []
	parrays.resize(Mesh.ARRAY_MAX)
	parrays[Mesh.ARRAY_VERTEX] = pool_verts
	parrays[Mesh.ARRAY_COLOR] = pool_colors
	parrays[Mesh.ARRAY_TEX_UV] = pool_uvs
	var pool_mesh = ArrayMesh.new()
	pool_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, parrays)
	var pool_mat = ShaderMaterial.new()
	pool_mat.shader = load("res://assets/shaders/light_pool.gdshader")
	pool_mat.render_priority = 2
	pool_mesh.surface_set_material(0, pool_mat)
	var pools_mi = MeshInstance3D.new()
	pools_mi.mesh = pool_mesh
	pools_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pools_mi.custom_aabb = AABB(Vector3(-140, -20, -140), Vector3(280, 80, 280))
	add_child(pools_mi)

## Slow drifting volcanic ash. CPU particles, capped, covers the field.
func _build_ashfall() -> void:
	var ash = CPUParticles3D.new()
	ash.amount = 420
	ash.lifetime = 14.0
	ash.preprocess = 14.0
	ash.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	ash.emission_box_extents = Vector3(85.0, 2.0, 85.0)
	ash.direction = Vector3(0.35, -1.0, 0.12)
	ash.spread = 14.0
	ash.initial_velocity_min = 0.55
	ash.initial_velocity_max = 1.15
	ash.gravity = Vector3(0.22, -0.32, 0.05)
	ash.damping_min = 0.05
	ash.damping_max = 0.2
	ash.scale_amount_min = 0.3
	ash.scale_amount_max = 0.7
	ash.position = Vector3(0, 17.0, 0)
	var quad = QuadMesh.new()
	quad.size = Vector2(0.14, 0.14)
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.55, 0.55, 0.54, 0.16)  # dim in shadowed air
	quad.material = mat
	ash.mesh = quad
	ash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ash)
	# ash motes inside the light shafts catch the sun and glow warm
	var axis = SUN_DIR.normalized()
	for beam in BEAMS:
		var gp: Vector2 = beam[0]
		var lit = CPUParticles3D.new()
		lit.amount = 42
		lit.lifetime = 11.0
		lit.preprocess = 11.0
		lit.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		lit.emission_box_extents = Vector3(beam[1] * 0.42, 10.0, beam[1] * 0.42)
		lit.direction = Vector3(0.35, -1.0, 0.12)
		lit.spread = 12.0
		lit.initial_velocity_min = 0.4
		lit.initial_velocity_max = 0.9
		lit.gravity = Vector3(0.18, -0.26, 0.04)
		lit.scale_amount_min = 0.6
		lit.scale_amount_max = 1.5
		var ground = Vector3(gp.x, EOKTerrain.height(gp.x, gp.y), gp.y)
		lit.position = ground - axis * (beam[2] * 0.42)
		var lquad = QuadMesh.new()
		lquad.size = Vector2(0.12, 0.12)
		var lmat = StandardMaterial3D.new()
		lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		lmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		lmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		lmat.albedo_color = Color(1.0, 0.88, 0.66, 0.34)
		lmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		lquad.material = lmat
		lit.mesh = lquad
		lit.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(lit)

func _terrain_color(x: float, z: float, h: float) -> Color:
	# Volcanic ash wasteland: grey-brown ash, scorched black patches,
	# dead olive / straw remnants, pale ash drifts. No living green.
	var n = 0.5 + 0.5 * sin(x * 0.16 + sin(z * 0.13) * 2.4) * cos(z * 0.15 + sin(x * 0.11) * 2.4)
	var n2 = 0.5 + 0.5 * sin(x * 0.52 + z * 0.37 + sin(z * 0.29 + x * 0.13) * 2.2) * cos(z * 0.44 - x * 0.31 + sin(x * 0.23) * 2.0)  # non-separable: no diagonal lattice
	var n3 = 0.5 + 0.5 * sin(x * 0.045 - 1.7) * cos(z * 0.05 + 0.9)  # large scorch regions
	# widened value range for contrast: bright pale ash vs near-black scorch
	var ash = Color(0.20, 0.20, 0.21).lerp(Color(0.38, 0.38, 0.39), n)  # black sand base
	ash = ash.lerp(Color(0.11, 0.11, 0.12), n2 * 0.5)                   # charcoal mottle
	var c = ash.lerp(Color(0.47, 0.47, 0.48), smoothstep(0.52, 0.85, n) * 0.42)  # grey ash drift
	c = c.lerp(Color(0.035, 0.035, 0.04), smoothstep(0.52, 0.92, n3) * 0.9)      # scorched black
	c = c.lerp(Color(0.62, 0.62, 0.63), smoothstep(0.68, 0.95, n2) * 0.34)        # pale ash drifts
	c = c.lerp(Color(0.16, 0.16, 0.17), clampf((h - 2.4) / 4.5, 0.0, 0.7))       # dark rocky heights
	var forest = EOKTerrain.forest_density(x, z)
	c = c.lerp(Color(0.05, 0.055, 0.05), clampf(forest * 1.1, 0.0, 0.85))        # near-black forest floor
	var rd = absf(x) if EOKTerrain.kind() == "siege" else EOKTerrain.road_distance(x, z)
	var road = Color(0.07, 0.07, 0.075).lerp(Color(0.17, 0.17, 0.18), n2)        # compacted black road
	c = c.lerp(road, smoothstep(3.4, 1.8, rd))
	# churned ash and mud on the central fighting ground
	var centre = Vector2(x, z).length()
	c = c.lerp(Color(0.16, 0.16, 0.165), smoothstep(34.0, 8.0, centre) * 0.55 * (0.4 + 0.6 * n))
	# slope shading: NW-facing slopes catch the sun, SE slopes fall dark;
	# steep ground turns to grey rock/scree; faint contour terracing.
	var grad = EOKTerrain.gradient(x, z)
	var slope = grad.length()
	var aspect = clampf(-grad.dot(Vector2(0.52, 0.44).normalized()), -0.6, 0.6)
	c = c * (1.0 + aspect * 1.05)  # dune slope light/shade split
	c = c.lerp(Color(0.30, 0.30, 0.31), smoothstep(0.28, 0.62, slope) * 0.7)   # rock outcrop
	c = c.lerp(Color(0.40, 0.40, 0.41), smoothstep(0.16, 0.3, slope) * 0.32)   # scree
	var contour = absf(fposmod(h / 1.6, 1.0) - 0.5)
	c = c * (0.94 + 0.06 * smoothstep(0.0, 0.16, contour))
	# river: dark wet bed, muddy banks, pale gravel at the ford
	var rdist = EOKTerrain.river_distance(x, z)
	var wet = EOKTerrain.river_strength()  # P0.7: plain = dry ditch
	c = c.lerp(Color(0.10, 0.105, 0.11), smoothstep(7.0, 3.5, rdist) * 0.75 * wet)
	c = c.lerp(Color(0.04, 0.06, 0.07), smoothstep(3.6, 1.6, rdist) * 0.9 * wet)
	var ford = smoothstep(8.0, 3.5, EOKTerrain.ford_distance(x, z)) \
		* smoothstep(5.0, 2.0, rdist)
	c = c.lerp(Color(0.36, 0.36, 0.37), ford * 0.8 * clampf(wet + 0.25, 0.0, 1.0))
	if EOKTerrain.kind() == "siege" and z < EOKBattleSim.WALL_Z:
		c = c.lerp(Color(0.21, 0.19, 0.17), 0.55)  # packed fortress earth
	# per-vertex ash grain breaks the noise contour banding into speckle
	var grain = fposmod(sin(x * 12.9898 + z * 78.233) * 43758.5453, 1.0)
	c = c * (0.93 + 0.14 * grain)
	return c.srgb_to_linear()

func _build_terrain() -> void:
	var size = 190.0
	var seg = 150
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step = size / float(seg)
	for iz in seg:
		for ix in seg:
			var x0 = -size * 0.5 + ix * step
			var z0 = -size * 0.5 + iz * step
			var pts = [Vector2(x0, z0), Vector2(x0 + step, z0),
				Vector2(x0 + step, z0 + step), Vector2(x0, z0 + step)]
			var idx = [0, 2, 1, 0, 3, 2]
			for i in idx:
				var p: Vector2 = pts[i]
				var h = EOKTerrain.height(p.x, p.y)
				st.set_color(_terrain_color(p.x, p.y, h))
				st.add_vertex(Vector3(p.x, h, p.y))
	st.generate_normals()
	var mesh = st.commit()
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	var mat = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 1.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mi.material_override = mat
	add_child(mi)
	_build_river()

## Shallow river ribbon following the meander, broken at the ford.
func _build_river() -> void:
	if EOKTerrain.river_strength() < 0.2:
		return  # P0.7 plain: dry ditch, no water ribbon
	var verts = PackedVector3Array()
	var cols = PackedColorArray()
	var seg = 90
	for i in seg:
		var x0 = -90.0 + float(i) * 2.0
		var x1 = x0 + 2.0
		var quad: Array = []
		var half_w = lerpf(2.2, 3.4, EOKTerrain.river_strength())
		for xx in [x0, x1]:
			var zc = EOKTerrain.river_z(xx)
			for side in [-half_w, half_w]:
				var zz = zc + side
				quad.append(Vector3(xx, EOKTerrain.height(xx, zz) + 0.16, zz))
		# quad: [x0-, x0+, x1-, x1+]
		for idx in [0, 2, 3, 0, 3, 1]:
			verts.append(quad[idx])
			var ford = smoothstep(8.0, 3.5,
				EOKTerrain.ford_distance(quad[idx].x, quad[idx].z))
			# P0.7 river kind: pale steel water reads at far zoom on black sand
			var water = Color(0.16, 0.22, 0.23).lerp(Color(0.38, 0.52, 0.56),
				EOKTerrain.river_strength())
			water.a = lerpf(0.88, 0.30, ford) \
				* clampf(EOKTerrain.river_strength() + 0.15, 0.0, 1.0)
			cols.append(water)
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.18
	mat.metallic = 0.25
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, mat)
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-100, -20, -30), Vector3(200, 40, 60))
	add_child(mi)

func _multimesh(mesh: Mesh, count: int, use_color: bool, use_custom: bool, shadow: bool) -> MultiMeshInstance3D:
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = use_color
	mm.use_custom_data = use_custom
	mm.mesh = mesh
	mm.instance_count = count
	var mmi = MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# generous bounds so instancing is never culled incorrectly
	mmi.custom_aabb = AABB(Vector3(-120, -20, -120), Vector3(240, 80, 240))
	add_child(mmi)
	return mmi

# ---------------------------------------------------------- procedural flora
## Low-poly but layered/irregular trees, merged into a few instanced meshes.
## Three kinds: dark layered pines, charred twisted dead trees, sparse
## dark broadleaf/shrubs. No single-cone trees.

func _tri(tris: Array, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	tris.append([a, b, c, col])

func _mesh_from(tris: Array) -> ArrayMesh:
	var verts = PackedVector3Array()
	var normals = PackedVector3Array()
	var colors = PackedColorArray()
	for t in tris:
		var a: Vector3 = t[0]
		var b: Vector3 = t[1]
		var c: Vector3 = t[2]
		var nrm = (b - a).cross(c - a)
		nrm = nrm.normalized() if nrm.length() > 0.0001 else Vector3.UP
		for v in [a, b, c]:
			verts.append(v)
			normals.append(nrm)
			colors.append(t[3])
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mesh.surface_set_material(0, mat)
	return mesh

## Tapered tube between two points (trunks, branches, stakes).
func _tube(tris: Array, a: Vector3, b: Vector3, r0: float, r1: float,
		seg: int, col: Color, col_top: Color) -> void:
	var axis = (b - a).normalized()
	var side = axis.cross(Vector3.UP)
	if side.length() < 0.1:
		side = axis.cross(Vector3.RIGHT)
	side = side.normalized()
	var side2 = axis.cross(side).normalized()
	for i in seg:
		var t0 = TAU * float(i) / float(seg)
		var t1 = TAU * float(i + 1) / float(seg)
		var d0 = side * cos(t0) + side2 * sin(t0)
		var d1 = side * cos(t1) + side2 * sin(t1)
		var a0 = a + d0 * r0
		var a1 = a + d1 * r0
		var b0 = b + d0 * r1
		var b1 = b + d1 * r1
		_tri(tris, a0, b0, b1, col)
		_tri(tris, a0, b1, a1, col_top)

## One drooping, jagged-rimmed needle layer of a pine.
func _needle_layer(tris: Array, centre: Vector3, radius: float, height: float,
		col: Color, r: RandomNumberGenerator) -> void:
	var seg = 9
	var apex = centre + Vector3(r.randf_range(-0.12, 0.12), height, r.randf_range(-0.12, 0.12))
	var rim: Array = []
	for i in seg:
		var t = TAU * float(i) / float(seg)
		var rr = radius * r.randf_range(0.78, 1.12)
		rim.append(centre + Vector3(cos(t) * rr, r.randf_range(-0.22, 0.05), sin(t) * rr))
	for i in seg:
		var a: Vector3 = rim[i]
		var b: Vector3 = rim[(i + 1) % seg]
		_tri(tris, a, apex, b, col)
		_tri(tris, a, b, centre + Vector3(0, -0.28, 0), col.darkened(0.35))

func _pine_mesh(seed_v: int) -> ArrayMesh:
	var r = RandomNumberGenerator.new()
	r.seed = seed_v
	var tris: Array = []
	var lean = Vector3(r.randf_range(-0.25, 0.25), 0, r.randf_range(-0.25, 0.25))
	_tube(tris, Vector3(0, -0.2, 0), lean + Vector3(0, 2.3, 0), 0.24, 0.12, 6,
		Color(0.20, 0.16, 0.12), Color(0.16, 0.13, 0.10))
	var layers = 5
	for i in layers:
		var f = float(i) / float(layers - 1)
		var y = 1.45 + float(i) * 0.92
		var radius = lerpf(1.95, 0.55, f) * r.randf_range(0.9, 1.08)
		var col = Color(0.08, 0.12, 0.09).lerp(Color(0.19, 0.26, 0.17), f)  # dark base, lit crown
		col = col.lerp(Color(0.42, 0.42, 0.36), r.randf() * 0.3)  # ash dusting
		_needle_layer(tris, lean * (y / 2.3) + Vector3(0, y, 0), radius, 1.05, col, r)
	_tube(tris, lean + Vector3(0, 5.6, 0), lean + Vector3(0, 6.5, 0), 0.10, 0.01, 5,
		Color(0.14, 0.19, 0.13), Color(0.14, 0.19, 0.13))
	return _mesh_from(tris)

func _branch(tris: Array, from: Vector3, dir: Vector3, length: float,
		radius: float, depth: int, r: RandomNumberGenerator) -> void:
	var end = from + dir * length
	var col = Color(0.08, 0.07, 0.06).lerp(Color(0.44, 0.41, 0.36), float(3 - depth) * 0.3)  # charred trunk, pale ash tips
	_tube(tris, from, end, radius, radius * 0.55, 5, col, col.lightened(0.12))
	if depth <= 0:
		return
	var kids = 2 if depth > 1 else r.randi_range(1, 2)
	for k in kids:
		var nd = (dir + Vector3(r.randf_range(-0.85, 0.85), r.randf_range(-0.05, 0.55),
			r.randf_range(-0.85, 0.85))).normalized()
		_branch(tris, end, nd, length * r.randf_range(0.55, 0.78), radius * 0.58, depth - 1, r)

func _dead_tree_mesh(seed_v: int) -> ArrayMesh:
	var r = RandomNumberGenerator.new()
	r.seed = seed_v
	var tris: Array = []
	var lean = Vector3(r.randf_range(-0.5, 0.5), 1.0, r.randf_range(-0.5, 0.5)).normalized()
	_branch(tris, Vector3(0, -0.2, 0), lean, r.randf_range(2.2, 3.0), 0.30, 3, r)
	# a couple of low snapped limbs
	for k in 2:
		var d = Vector3(r.randf_range(-1, 1), r.randf_range(0.1, 0.5), r.randf_range(-1, 1)).normalized()
		_branch(tris, Vector3(0, r.randf_range(0.8, 1.6), 0), d, r.randf_range(0.8, 1.3), 0.11, 1, r)
	return _mesh_from(tris)

func _blob(tris: Array, centre: Vector3, radii: Vector3, col: Color,
		r: RandomNumberGenerator) -> void:
	var lat = 4
	var lon = 7
	var pts: Array = []
	for j in lat + 1:
		var phi = PI * float(j) / float(lat)
		var row: Array = []
		for i in lon:
			var th = TAU * float(i) / float(lon)
			var jit = r.randf_range(0.82, 1.15)
			row.append(centre + Vector3(sin(phi) * cos(th) * radii.x,
				cos(phi) * radii.y, sin(phi) * sin(th) * radii.z) * jit)
		pts.append(row)
	for j in lat:
		for i in lon:
			var a: Vector3 = pts[j][i]
			var b: Vector3 = pts[j][(i + 1) % lon]
			var c: Vector3 = pts[j + 1][(i + 1) % lon]
			var d: Vector3 = pts[j + 1][i]
			var cc = col.lerp(col.lightened(0.18), r.randf() * 0.6)
			_tri(tris, a, c, b, cc)
			_tri(tris, a, d, c, cc.darkened(0.15))

func _broadleaf_mesh(seed_v: int) -> ArrayMesh:
	var r = RandomNumberGenerator.new()
	r.seed = seed_v
	var tris: Array = []
	_tube(tris, Vector3(0, -0.2, 0), Vector3(0.15, 1.9, 0), 0.26, 0.14, 6,
		Color(0.22, 0.18, 0.13), Color(0.18, 0.15, 0.11))
	var crowns = [Vector3(0, 3.1, 0), Vector3(1.0, 2.6, 0.4), Vector3(-0.95, 2.7, -0.3),
		Vector3(0.25, 2.5, -0.9), Vector3(-0.3, 3.6, 0.55)]
	for i in crowns.size():
		var c: Vector3 = crowns[i]
		_tube(tris, Vector3(0.15, 1.8, 0), c + Vector3(0, -0.5, 0), 0.09, 0.05, 5,
			Color(0.20, 0.16, 0.12), Color(0.20, 0.16, 0.12))
		var col = Color(0.11, 0.14, 0.08).lerp(Color(0.34, 0.36, 0.20), r.randf())
		col = col.lerp(Color(0.36, 0.29, 0.17), r.randf() * 0.3)  # dying, ash-sick leaves
		_blob(tris, c, Vector3(1.15, 0.8, 1.15) * r.randf_range(0.85, 1.1), col, r)
	return _mesh_from(tris)

func _build_vegetation() -> void:
	# Placement: groves at the flanks, charred dead trees toward the
	# scorched centre and road, open ash plain kept fightable.
	var kinds = {
		"pine": [_pine_mesh(11), _pine_mesh(23), _pine_mesh(37)],
		"dead": [_dead_tree_mesh(51), _dead_tree_mesh(67), _dead_tree_mesh(83)],
		"broad": [_broadleaf_mesh(97), _broadleaf_mesh(113)],
	}
	var placed = {"pine": [[], [], []], "dead": [[], [], []], "broad": [[], [], []]}
	var attempts = 0
	var total = 0
	var tree_cap = EOKTerrain.tree_cap()  # P0.7 plain sparse / forest dense
	while total < tree_cap and attempts < 24000:
		attempts += 1
		var x = rng.randf_range(-88.0, 88.0)
		var z = rng.randf_range(-88.0, 88.0)
		var density = EOKTerrain.forest_density(x, z)
		if rng.randf() > density * 1.05:
			continue
		var centre_d = Vector2(x, z).length()
		var scorch = clampf(1.15 - centre_d / 62.0, 0.0, 1.0)
		var roll = rng.randf()
		var kind = "pine"
		if roll < 0.16 + scorch * 0.42:
			kind = "dead"
		elif roll > 0.86:
			kind = "broad"
		var variant = rng.randi_range(0, kinds[kind].size() - 1)
		placed[kind][variant].append(Vector2(x, z))
		total += 1
	# lone charred sentinels on the open ash plain (sparse, off the road)
	for i in (20 if EOKTerrain.kind() == "plain" else 34):
		var x = rng.randf_range(-80.0, 80.0)
		var z = rng.randf_range(-80.0, 80.0)
		if EOKTerrain.road_distance(x, z) < 6.0 or Vector2(x, z).length() < 26.0:
			continue
		placed["dead"][rng.randi_range(0, 2)].append(Vector2(x, z))
	for kind in kinds:
		for v in kinds[kind].size():
			var pos: Array = placed[kind][v]
			if pos.is_empty():
				continue
			var mmi = _multimesh(kinds[kind][v], pos.size(), true, false, true)
			for i in pos.size():
				var p: Vector2 = pos[i]
				var h = EOKTerrain.height(p.x, p.y)
				var s = rng.randf_range(0.62, 1.05)
				var tilt = Basis(Vector3.RIGHT, rng.randf_range(-0.045, 0.045)) \
					* Basis(Vector3.FORWARD, rng.randf_range(-0.045, 0.045))
				var basis = Basis(Vector3.UP, rng.randf_range(0.0, TAU)) * tilt
				mmi.multimesh.set_instance_transform(i, Transform3D(
					basis.scaled(Vector3(s, s * rng.randf_range(0.9, 1.2), s)),
					Vector3(p.x, h - 0.05, p.y)))
				var tint = rng.randf_range(0.82, 1.08)
				mmi.multimesh.set_instance_color(i, Color(tint, tint, tint * rng.randf_range(0.94, 1.0)))
	_build_battlefield_props()

## War detritus: stumps, chevaux-de-frise, dark rocks, ember glows.
func _build_battlefield_props() -> void:
	# charred stumps
	var stump_tris: Array = []
	_tube(stump_tris, Vector3(0, -0.1, 0), Vector3(0.06, 0.75, 0), 0.34, 0.26, 7,
		Color(0.16, 0.13, 0.10), Color(0.34, 0.30, 0.24))
	_branch(stump_tris, Vector3(0, 0.5, 0), Vector3(0.8, 0.35, 0.2).normalized(), 0.7, 0.08, 1, rng)
	var stumps = _multimesh(_mesh_from(stump_tris), 46, true, false, true)
	for i in 46:
		var x = rng.randf_range(-82.0, 82.0)
		var z = rng.randf_range(-82.0, 82.0)
		if sim.siege and z < -14.0:
			z = -z
		var s = rng.randf_range(0.7, 1.5)
		stumps.multimesh.set_instance_transform(i, Transform3D(
			Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(Vector3(s, s, s)),
			Vector3(x, EOKTerrain.height(x, z), z)))
		stumps.multimesh.set_instance_color(i, Color.WHITE)
	# broken chevaux-de-frise: crossed sharpened stakes, a few clusters
	var stake_tris: Array = []
	for k in 5:
		var bx = -1.6 + float(k) * 0.8
		_tube(stake_tris, Vector3(bx, 0, -0.55), Vector3(bx + 0.15, 1.25, 0.55), 0.07, 0.015, 5,
			Color(0.24, 0.19, 0.13), Color(0.38, 0.32, 0.22))
		_tube(stake_tris, Vector3(bx, 0, 0.55), Vector3(bx - 0.1, 1.1, -0.5), 0.07, 0.015, 5,
			Color(0.21, 0.17, 0.12), Color(0.35, 0.29, 0.20))
	_tube(stake_tris, Vector3(-2.0, 0.62, 0), Vector3(2.0, 0.58, 0), 0.09, 0.09, 5,
		Color(0.20, 0.16, 0.11), Color(0.20, 0.16, 0.11))
	var stakes = _multimesh(_mesh_from(stake_tris), 14, true, false, true)
	var stake_spots: Array = []
	for k in 7:  # P0.7 seeded, mirrored pairs
		var sp = Vector2(rng.randf_range(-52.0, 52.0), rng.randf_range(-44.0, 44.0))
		if EOKTerrain.road_distance(sp.x, sp.y) < 7.0 \
				or EOKTerrain.river_distance(sp.x, sp.y) < 7.0:
			sp.x += 16.0
		stake_spots.append(sp)
		stake_spots.append(-sp)
	for i in stake_spots.size():
		var p: Vector2 = stake_spots[i]
		stakes.multimesh.set_instance_transform(i, Transform3D(
			Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(Vector3.ONE * rng.randf_range(0.9, 1.25)),
			Vector3(p.x, EOKTerrain.height(p.x, p.y), p.y)))
		stakes.multimesh.set_instance_color(i, Color.WHITE)
	# dark ash rocks
	var rock_tris: Array = []
	_blob(rock_tris, Vector3(0, 0.18, 0), Vector3(0.75, 0.5, 0.65),
		Color(0.26, 0.25, 0.23), rng)
	var rock_n = EOKTerrain.rock_count()  # P0.7 hills rocky / plain open
	var rocks = _multimesh(_mesh_from(rock_tris), rock_n, true, false, true)
	for i in rock_n:
		var x = rng.randf_range(-86.0, 86.0)
		var z = rng.randf_range(-86.0, 86.0)
		if sim.siege and z < -14.0:
			z = -z
		var s = rng.randf_range(0.4, 1.9)
		rocks.multimesh.set_instance_transform(i, Transform3D(
			Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(
				Vector3(s, s * rng.randf_range(0.55, 0.9), s)),
			Vector3(x, EOKTerrain.height(x, z) - 0.05, z)))
		var tint = rng.randf_range(0.75, 1.15)
		rocks.multimesh.set_instance_color(i, Color(tint, tint, tint))
	# smouldering ember points in the scorched ground (small, capped)
	var ember_mesh = SphereMesh.new()
	ember_mesh.radius = 0.09
	ember_mesh.height = 0.14
	ember_mesh.radial_segments = 6
	ember_mesh.rings = 3
	var ember_mat = StandardMaterial3D.new()
	ember_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ember_mat.albedo_color = Color(0.78, 0.30, 0.08)
	ember_mesh.material = ember_mat
	var embers = _multimesh(ember_mesh, 44, true, false, false)
	for i in 44:
		var ang = rng.randf_range(0, TAU)
		var rad = rng.randf_range(6.0, 58.0)
		var x = cos(ang) * rad
		var z = sin(ang) * rad
		if sim.siege and z < -14.0:
			z = -z
		var s = rng.randf_range(0.35, 0.95)
		embers.multimesh.set_instance_transform(i, Transform3D(
			Basis.IDENTITY.scaled(Vector3(s, s * 0.6, s)),
			Vector3(x, EOKTerrain.height(x, z) + 0.06, z)))
		embers.multimesh.set_instance_color(i,
			Color(1.0, rng.randf_range(0.3, 0.55), 0.12))

func _build_soldiers() -> void:
	var quad = QuadMesh.new()
	quad.size = Vector2(1, 1)
	var mat = ShaderMaterial.new()
	mat.shader = load("res://assets/shaders/soldier.gdshader")
	var tex: Texture2D = load("res://assets/atlases/soldiers.png")
	mat.set_shader_parameter("atlas", tex)
	quad.material = mat
	var count = sim.soldiers.size()
	var mmi = _multimesh(quad, count, false, true, false)
	soldier_mm = mmi.multimesh
	# blob shadows
	var sh_quad = QuadMesh.new()
	sh_quad.size = Vector2(0.95, 0.72)
	sh_quad.orientation = PlaneMesh.FACE_Y
	var sh_mat = ShaderMaterial.new()
	sh_mat.shader = load("res://assets/shaders/blob_shadow.gdshader")
	sh_quad.material = sh_mat
	var smmi = _multimesh(sh_quad, count, true, false, false)
	sh_mat.render_priority = 1
	shadow_mm = smmi.multimesh

func _build_flags_rings() -> void:
	var flag_quad = QuadMesh.new()
	flag_quad.size = Vector2(2.05, 1.22)
	var fmat = ShaderMaterial.new()
	fmat.shader = load("res://assets/shaders/flag.gdshader")
	fmat.set_shader_parameter("icon_atlas", load("res://assets/icons/final/icon_atlas.png"))
	flag_quad.material = fmat
	flag_mm = _multimesh(flag_quad, sim.squads.size(), true, true, false).multimesh
	var pole_mesh = CylinderMesh.new()
	pole_mesh.top_radius = 0.045
	pole_mesh.bottom_radius = 0.045
	pole_mesh.height = 3.1
	pole_mesh.radial_segments = 5
	var pmat = StandardMaterial3D.new()
	pmat.albedo_color = Color(0.30, 0.23, 0.16)
	pmat.roughness = 1.0
	pole_mesh.material = pmat
	pole_mm = _multimesh(pole_mesh, sim.squads.size(), false, false, false).multimesh
	# vexillum crossbar + finial bar the square cloth hangs from
	var bar_mesh = BoxMesh.new()
	bar_mesh.size = Vector3(1.95, 0.09, 0.09)
	var bmat2 = StandardMaterial3D.new()
	bmat2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat2.albedo_color = Color(0.62, 0.48, 0.24)
	bar_mesh.material = bmat2
	crossbar_mm = _multimesh(bar_mesh, sim.squads.size(), false, false, false).multimesh
	# selection / target / destination rings (20 squads + 10 dest markers)
	var ring_quad = QuadMesh.new()
	ring_quad.size = Vector2(1, 1)
	ring_quad.orientation = PlaneMesh.FACE_Y
	var rmat = ShaderMaterial.new()
	rmat.shader = load("res://assets/shaders/selection_ring.gdshader")
	ring_quad.material = rmat
	var rmmi = _multimesh(ring_quad, 34, true, true, false)
	rmat.render_priority = 2
	ring_mm = rmmi.multimesh

func _build_arrows_fx() -> void:
	var arrow_mesh = BoxMesh.new()
	arrow_mesh.size = Vector3(0.035, 0.035, 0.8)
	var amat = StandardMaterial3D.new()
	amat.albedo_color = Color(0.42, 0.33, 0.22)
	amat.roughness = 0.9
	arrow_mesh.material = amat
	arrow_mm = _multimesh(arrow_mesh, ARROW_MAX, false, false, false).multimesh
	var fx_quad = QuadMesh.new()
	fx_quad.size = Vector2(0.16, 0.16)
	var fx_mat = ShaderMaterial.new()
	fx_mat.shader = load("res://assets/shaders/blob_shadow.gdshader")
	fx_quad.material = fx_mat
	var fmmi = _multimesh(fx_quad, FX_MAX, true, false, false)
	fx_mat.render_priority = 3
	fx_mm = fmmi.multimesh
	for i in FX_MAX:
		fx_pool.append({"life": 0.0, "max_life": 1.0, "pos": Vector3.ZERO,
			"vel": Vector3.ZERO, "color": Color.WHITE, "size": 1.0, "grav": 5.5})

func _build_preview() -> void:
	preview_line = MeshInstance3D.new()
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.95, 0.85, 0.45)
	preview_line.material_override = mat
	preview_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	preview_line.custom_aabb = AABB(Vector3(-120, -20, -120), Vector3(240, 80, 240))
	add_child(preview_line)
	var dot = QuadMesh.new()
	dot.size = Vector2(0.5, 0.5)
	dot.orientation = PlaneMesh.FACE_Y
	var dmat = ShaderMaterial.new()
	dmat.shader = load("res://assets/shaders/blob_shadow.gdshader")
	dot.material = dmat
	preview_dots = _multimesh(dot, 200, true, false, false).multimesh
	order_lines = MeshInstance3D.new()
	var ol_mat = StandardMaterial3D.new()
	ol_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ol_mat.vertex_color_use_as_albedo = true
	ol_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	order_lines.material_override = ol_mat
	order_lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	order_lines.custom_aabb = AABB(Vector3(-120, -20, -120), Vector3(240, 80, 240))
	add_child(order_lines)


## P0.3 deploy zone: terrain-hugging translucent fill + boundary ribbon,
## muted steel-gold so it reads without breaking the gloomy palette.
func _build_deploy_zone() -> void:
	var bounds = sim.deploy_bounds()
	var x0 = bounds.position.x
	var x1 = bounds.end.x
	var z0 = bounds.position.y
	var z1 = bounds.end.y
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step = 4.0
	var x = x0
	while x < x1:
		var z = z0
		while z < z1:
			var a = Vector3(x, EOKTerrain.height(x, z) + 0.14, z)
			var b = Vector3(x + step, EOKTerrain.height(x + step, z) + 0.14, z)
			var c = Vector3(x, EOKTerrain.height(x, z + step) + 0.14, z + step)
			var d = Vector3(x + step, EOKTerrain.height(x + step, z + step) + 0.14, z + step)
			st.add_vertex(a); st.add_vertex(b); st.add_vertex(c)
			st.add_vertex(b); st.add_vertex(d); st.add_vertex(c)
			z += step
		x += step
	# boundary ribbon (0.55m wide, follows terrain)
	var edges = [[Vector2(x0, z0), Vector2(x1, z0)], [Vector2(x1, z0), Vector2(x1, z1)],
		[Vector2(x1, z1), Vector2(x0, z1)], [Vector2(x0, z1), Vector2(x0, z0)]]
	for e in edges:
		var p0: Vector2 = e[0]
		var p1: Vector2 = e[1]
		var dir = (p1 - p0).normalized()
		var side = Vector2(-dir.y, dir.x) * 0.28
		var n = int(p0.distance_to(p1) / 4.0)
		for i in n:
			var q0 = p0 + dir * (4.0 * i)
			var q1 = p0 + dir * (4.0 * (i + 1))
			var v = []
			for q in [q0 - side, q0 + side, q1 - side, q1 + side]:
				v.append(Vector3(q.x, EOKTerrain.height(q.x, q.y) + 0.22, q.y))
			st.add_vertex(v[0]); st.add_vertex(v[1]); st.add_vertex(v[2])
			st.add_vertex(v[1]); st.add_vertex(v[3]); st.add_vertex(v[2])
	deploy_zone = MeshInstance3D.new()
	deploy_zone.mesh = st.commit()
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.70, 0.74, 0.50, 0.20)
	mat.no_depth_test = false
	deploy_zone.material_override = mat
	# P0.8.1: highlight the wall walk itself as deployable in defence
	if sim.siege and sim.defend_mode:
		var wz2 = EOKBattleSim.WALL_Z
		var gy2 = EOKTerrain.height(0, wz2) + EOKBattleSim.WALL_H + 0.22
		var wq = QuadMesh.new()
		wq.size = Vector2(128.0, 3.4)
		wq.orientation = PlaneMesh.FACE_Y
		var wmat = StandardMaterial3D.new()
		wmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		wmat.albedo_color = Color(0.95, 0.80, 0.40, 0.34)
		wq.material = wmat
		var wmi = MeshInstance3D.new()
		wmi.mesh = wq
		wmi.position = Vector3(0, gy2, wz2 - 0.3)
		wmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wmi.custom_aabb = AABB(Vector3(-120, -20, -120), Vector3(240, 80, 240))
		deploy_zone.add_child(wmi)
	deploy_zone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	deploy_zone.custom_aabb = AABB(Vector3(-120, -20, -120), Vector3(240, 80, 240))
	add_child(deploy_zone)

## P0.6 visible battlefield boundary: bone-pale ribbon hugging terrain
## at +-82m, so the edge reads before a unit ever reaches it.
func _build_field_boundary() -> void:
	var lim = EOKBattleSim.FIELD_HALF
	var corners = [Vector2(-lim, -lim), Vector2(lim, -lim),
		Vector2(lim, lim), Vector2(-lim, lim)]
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for e in 4:
		var p0: Vector2 = corners[e]
		var p1: Vector2 = corners[(e + 1) % 4]
		var dir = (p1 - p0).normalized()
		var side = Vector2(-dir.y, dir.x) * 0.45
		var n = int(p0.distance_to(p1) / 4.0)
		for i in n:
			if i % 2 == 1:
				continue  # dashed: restrained, not a sports-field line
			var q0 = p0 + dir * (4.0 * i)
			var q1 = p0 + dir * (4.0 * (i + 1))
			var v = []
			for q in [q0 - side, q0 + side, q1 - side, q1 + side]:
				v.append(Vector3(q.x, EOKTerrain.height(q.x, q.y) + 0.18, q.y))
			st.add_vertex(v[0]); st.add_vertex(v[1]); st.add_vertex(v[2])
			st.add_vertex(v[1]); st.add_vertex(v[3]); st.add_vertex(v[2])
	var mi = MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.78, 0.70, 0.52, 0.42)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-120, -20, -120), Vector3(240, 80, 240))
	add_child(mi)
	# advantage triangles (gold up / red down) beside each banner
	var prism = PrismMesh.new()
	prism.size = Vector3(0.85, 0.95, 0.18)
	var amat = StandardMaterial3D.new()
	amat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	amat.vertex_color_use_as_albedo = true
	amat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	prism.material = amat
	adv_mm = _multimesh(prism, sim.squads.size(), true, false, false).multimesh

## P0.3 squad HP bars beside the flag: small, screen-size stable
## (scaled by orthographic size), green -> yellow -> red.
func _build_hp_bars() -> void:
	var quad = QuadMesh.new()
	quad.size = Vector2(1, 1)
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	quad.material = mat
	hp_bg_mm = _multimesh(quad, sim.squads.size(), true, false, false).multimesh
	hp_fg_mm = _multimesh(quad, sim.squads.size(), true, false, false).multimesh

func _update_hp_bars(cam_forward: Vector2, selected: Array = []) -> void:
	var rgt = Vector2(cam_forward.y, -cam_forward.x)
	var yaw = atan2(-cam_forward.x, -cam_forward.y)
	var w = cam_size_ref * 0.072
	var h = cam_size_ref * 0.0085
	for i in sim.squads.size():
		var sq = sim.squads[i]
		var show = sq.alive > 0 and not sq.routed and not sq.withdrawn
		if not show:
			hp_bg_mm.set_instance_transform(i,
				Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0, -50, 0)))
			hp_fg_mm.set_instance_transform(i,
				Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0, -50, 0)))
			continue
		var base: Vector2 = sq.center
		for id in sq.soldier_ids:
			if sim.soldiers[id].captain and sim.soldiers[id].alive:
				base = sim.soldiers[id].pos
				break
		var bscale = clampf(cam_size_ref / 42.0, 0.9, 2.2) * (1.3 if i in selected else 1.0)
		var y = EOKTerrain.height(base.x, base.y) + sq.elev + 4.05 * bscale
		var frac = sim.squad_hp_fraction(sq)
		hp_bg_mm.set_instance_transform(i, Transform3D(
			Basis(Vector3.UP, yaw).scaled(Vector3(w, h, 1)), Vector3(base.x, y, base.y)))
		hp_bg_mm.set_instance_color(i, Color(0.05, 0.05, 0.05, 0.72))
		var fg_center = Vector2(base.x, base.y) - rgt * (w * (1.0 - frac) * 0.5)
		hp_fg_mm.set_instance_transform(i, Transform3D(
			Basis(Vector3.UP, yaw).scaled(Vector3(maxf(w * frac, 0.001), h * 0.72, 1)),
			Vector3(fg_center.x, y, fg_center.y)))
		# P0.4: fixed faction colour above the banner, green us / red enemy
		hp_fg_mm.set_instance_color(i, EOKBattleSim.hp_bar_color(sq.faction))

## P0.5 blood decals under corpses + facing arrows for selected squads.
func _build_blood_and_facing() -> void:
	var bq = QuadMesh.new()
	bq.size = Vector2(1.25, 0.95)
	bq.orientation = PlaneMesh.FACE_Y
	var bmat = ShaderMaterial.new()
	bmat.shader = load("res://assets/shaders/blob_shadow.gdshader")
	bq.material = bmat
	var bmmi = _multimesh(bq, sim.soldiers.size(), true, false, false)
	bmat.render_priority = 1
	blood_mm = bmmi.multimesh
	var shaft = BoxMesh.new()
	shaft.size = Vector3(0.58, 0.10, 1.0)
	var smat = StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.albedo_color = Color(0.95, 0.78, 0.34, 0.92)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shaft.material = smat
	face_shaft_mm = _multimesh(shaft, sim.squads.size(), false, false, false).multimesh
	var head = PrismMesh.new()
	head.size = Vector3(1.7, 0.10, 1.9)
	head.material = smat
	face_head_mm = _multimesh(head, sim.squads.size(), false, false, false).multimesh

func spawn_fx(pos: Vector3, kind: String) -> void:
	# P0.5 readable melee: sparks on steel, dust on ground, hit flash.
	var count = 3
	var color = Color(0.62, 0.20, 0.13, 0.95)  # hit
	var speed = 1.7
	var size = 1.5
	var life_lo = 0.22
	var life_hi = 0.45
	var grav = 5.5
	var up = 1.2
	match kind:
		"spark", "block":
			count = 9
			color = Color(1.0, 0.82, 0.38, 1.0)
			speed = 3.6
			size = 1.7
			life_lo = 0.14
			life_hi = 0.34
			grav = 7.0
		"dust":
			count = 3
			color = Color(0.66, 0.58, 0.44, 0.30)
			speed = 0.55
			size = 3.6
			life_lo = 0.9
			life_hi = 1.8
			grav = -0.25  # dust hangs and spreads
			up = 0.35
		"impact":  # P0.6 cavalry crash: dust burst + sparks, big and brief
			count = 26
			color = Color(0.72, 0.62, 0.46, 0.55)
			speed = 2.6
			size = 4.6
			life_lo = 0.7
			life_hi = 1.6
			grav = -0.15
			up = 0.9
		"splinter":  # P0.8 gate wood bursting
			count = 14
			color = Color(0.55, 0.40, 0.24, 0.95)
			speed = 3.2
			size = 2.0
			life_lo = 0.35
			life_hi = 0.8
			grav = 8.0
			up = 1.4
		"rock":  # P0.8 masonry chunks
			count = 12
			color = Color(0.52, 0.50, 0.46, 0.95)
			speed = 2.8
			size = 2.4
			life_lo = 0.4
			life_hi = 0.9
			grav = 9.0
			up = 1.2
		"smoke":  # P0.8 burning tower
			count = 5
			color = Color(0.16, 0.15, 0.14, 0.42)
			speed = 0.35
			size = 5.2
			life_lo = 1.6
			life_hi = 2.8
			grav = -0.55
			up = 1.6
		"flame":  # P0.8 braziers
			count = 4
			color = Color(0.98, 0.52, 0.16, 0.85)
			speed = 0.30
			size = 2.2
			life_lo = 0.35
			life_hi = 0.7
			grav = -0.8
			up = 1.8
		"wall_dust":  # P0.8.3 stone-on-masonry dust burst, hangs in the air
			count = 30
			color = Color(0.64, 0.59, 0.50, 0.52)
			speed = 1.65
			size = 5.6
			life_lo = 1.1
			life_hi = 2.6
			grav = -0.32
			up = 0.55
		"bolt_trail":  # P0.8.3 visible bolt flight streak
			count = 2
			color = Color(0.85, 0.80, 0.68, 0.55)
			speed = 0.15
			size = 1.15
			life_lo = 0.16
			life_hi = 0.30
			grav = 0.0
			up = 0.05
		"arrow_land":
			count = 3
			color = Color(0.62, 0.56, 0.44, 0.55)
			speed = 0.8
			size = 1.5
			life_lo = 0.4
			life_hi = 0.8
			grav = 2.0
	for n in count:
		for p in fx_pool:
			if p.life <= 0.0:
				p.life = rng.randf_range(life_lo, life_hi)
				p.max_life = p.life
				p.pos = pos + Vector3(rng.randf_range(-0.25, 0.25), 0,
					rng.randf_range(-0.25, 0.25))
				p.vel = Vector3(rng.randf_range(-1, 1),
					rng.randf_range(0.2, 1.0) * up,
					rng.randf_range(-1, 1)) * speed
				p.color = color
				p.size = size * rng.randf_range(0.75, 1.35)
				p.grav = grav
				break

## alpha: interpolation between previous and current sim tick.
## cam_forward: normalised xz direction the camera looks toward.
func update(alpha: float, cam_forward: Vector2, selected: Array,
		drag_preview: Dictionary, delta: float) -> void:
	fx_time += delta
	var toward_cam = atan2(-cam_forward.x, -cam_forward.y)
	# P0.5 corpse cap: oldest corpses fade out beyond CORPSE_CAP
	var dead_sorted: Array = []
	for s0 in sim.soldiers:
		if not s0.alive and s0.death_time >= 0.0 and not s0.escaped and not s0.captured:
			dead_sorted.append(s0)
	dead_sorted.sort_custom(func(a, b) -> bool: return a.death_time < b.death_time)
	var corpse_alpha = {}
	for di in dead_sorted.size():
		var over = dead_sorted.size() - CORPSE_CAP
		corpse_alpha[dead_sorted[di].id] = 1.0 if di >= over else \
			clampf(1.0 - float(over - di) / 40.0, 0.0, 1.0)
	# P0.8.3 selection outline / attack-target outline per squad
	var hl_by_squad: Dictionary = {}
	for sid in selected:
		hl_by_squad[sid] = 1.0
		var osq = sim.squads[sid]
		if osq.order.kind == "attack":
			hl_by_squad[int(osq.order.target_squad)] = 2.0
	for i in sim.soldiers.size():
		var s = sim.soldiers[i]
		var p: Vector2 = s.prev.lerp(s.pos, alpha)
		var y = EOKTerrain.height(p.x, p.y) + s.elev
		# P0.6 corpses always use the lying frame at a random angle,
		# whatever pose the sim last wrote (standing corpses bug)
		var draw_facing = s.corpse_facing if (not s.alive and s.death_time >= 0.0 \
			and not s.escaped and not s.captured) else s.facing
		var draw_pose = 11 if (not s.alive and s.death_time >= 0.0 \
			and not s.escaped and not s.captured and s.state != EOKBattleSim.ST_FALL) else s.pose
		var rel = wrapf(draw_facing - toward_cam, -PI, PI)
		var dir8 = int(round(rel / (PI * 0.25))) % 8
		if dir8 < 0:
			dir8 += 8
		var frame = ((((s.faction * 6 + TYPE_IDX[s.type]) * 3 + s.variant) * 8 + dir8) * 12 + draw_pose)
		var h = 1.84 if s.captain else 1.74
		var corpse_a = 1.0
		if s.escaped or s.captured:
			h = 0.0  # routed off / surrendered: gone, not a corpse
			corpse_a = 0.0
		elif not s.alive:
			# corpse: lying sprite drawn wider so bodies read on the field
			h = 3.55 if s.mounted else 2.35
			corpse_a = float(corpse_alpha.get(s.id, 1.0))
		elif s.mounted:
			h = 3.80 if s.type == "heavy_cav" else 3.50  # P0.6 mounts enlarged
		soldier_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(p.x, y, p.y)))
		var hl = float(hl_by_squad.get(s.squad, 0.0)) if s.alive else 0.0
		soldier_mm.set_instance_custom_data(i, Color(float(frame), h, corpse_a, hl))
		# restrained blood pool under each corpse
		if not s.alive and s.death_time >= 0.0 and not s.escaped and not s.captured:
			blood_mm.set_instance_transform(i, Transform3D(
				Basis(Vector3.UP, -s.facing).scaled(Vector3.ONE * (2.3 if s.mounted else 1.55)),
				Vector3(p.x, y + 0.045, p.y)))
			blood_mm.set_instance_color(i, Color(0.30, 0.06, 0.04, 0.58 * corpse_a))
		else:
			blood_mm.set_instance_transform(i,
				Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0, -50, 0)))
		var sh_a = 0.0 if s.escaped else (0.34 if s.alive else 0.18)
		# blob shadow thrown south-east, away from the NW sun, like tree shadows
		var sh_scale = 1.9 if s.mounted else 1.0
		shadow_mm.set_instance_transform(i, Transform3D(
			Basis(Vector3.UP, -s.facing).scaled(Vector3(sh_scale, 1, sh_scale * 0.8)),
			Vector3(p.x + 0.30, y + 0.05, p.y + 0.25)))
		shadow_mm.set_instance_color(i, Color(0.05, 0.05, 0.05, sh_a))
	# flags at captain (or squad centre)
	for i in sim.squads.size():
		var sq = sim.squads[i]
		var base: Vector2 = sq.center
		var base_elev = sq.elev
		for id in sq.soldier_ids:
			if sim.soldiers[id].captain and sim.soldiers[id].alive:
				base = sim.soldiers[id].pos
				base_elev = sim.soldiers[id].elev
				break
		var y = EOKTerrain.height(base.x, base.y) + base_elev
		# P0.4 war banner: screen-readable at any zoom, selected = bigger
		# and brighter; it is the tap target, so it must read at a glance.
		var is_sel = i in selected
		var hl_f = float(hl_by_squad.get(i, 0.0))
		var bscale = clampf(cam_size_ref / 42.0, 0.9, 2.2) \
			* (1.42 if hl_f == 1.0 else (1.24 if hl_f == 2.0 else 1.0))
		var vis = bscale if sq.alive > 0 and not sq.routed else 0.0
		pole_mm.set_instance_transform(i, Transform3D(
			Basis.IDENTITY.scaled(Vector3(vis, vis, vis)),
			Vector3(base.x, y + 1.55 * bscale, base.y)))
		# banner billboards toward camera so the unit glyph always reads
		var scr_rgt = Vector2(-cam_forward.y, cam_forward.x)
		var flag_pos = Vector3(base.x + scr_rgt.x * 0.62 * bscale,
			y + 2.92 * bscale, base.y + scr_rgt.y * 0.62 * bscale)
		var yaw = atan2(-cam_forward.x, -cam_forward.y)
		var wave = 1.0 + 0.10 * sin(fx_time * 5.2 + float(i) * 1.7) \
			* clampf(0.4 + sq.speed_now * 0.16, 0.4, 1.3)
		# humans: square vexillum cloth; orcs: torn war banner as before
		var fsx = vis * (0.86 if sq.faction == 0 else wave)
		var fsy = vis * (1.28 if sq.faction == 0 else 1.0)
		flag_mm.set_instance_transform(i, Transform3D(
			Basis(Vector3.UP, yaw).scaled(Vector3(fsx, fsy, vis)),
			flag_pos + Vector3(0, (0.05 * sin(fx_time * 6.0 + float(i)) if sq.faction == 1 else 0.0), 0)))
		if sq.faction == 0 and vis > 0.0:
			crossbar_mm.set_instance_transform(i, Transform3D(
				Basis(Vector3.UP, yaw).scaled(Vector3.ONE * vis),
				flag_pos + Vector3(0, 0.82 * vis, 0)))
		else:
			crossbar_mm.set_instance_transform(i, Transform3D(
				Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0, -50, 0)))
		# P0.6 position advantage triangle beside the banner
		var adv = sim.position_advantage(sq)
		var adv_score = float(adv.get("score", 0.0))
		if adv_score != 0.0 and vis > 0.0:
			var apos = flag_pos + Vector3(scr_rgt.x * 1.55 * bscale,
				0.55 * bscale, scr_rgt.y * 1.55 * bscale)
			var abasis = Basis(Vector3.UP, yaw)
			if adv_score < 0.0:
				abasis = abasis * Basis(Vector3.RIGHT, PI)
			adv_mm.set_instance_transform(i, Transform3D(
				abasis.scaled(Vector3.ONE * bscale * 0.9), apos))
			adv_mm.set_instance_color(i, Color(0.95, 0.78, 0.30, 0.95) \
				if adv_score > 0.0 else Color(0.88, 0.32, 0.24, 0.95))
		else:
			adv_mm.set_instance_transform(i, Transform3D(
				Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0, -50, 0)))
		var fcol = Color(0.30, 0.44, 0.68) if sq.faction == 0 else Color(0.62, 0.20, 0.14)
		if hl_f == 1.0:
			fcol = fcol.lerp(Color(1.0, 0.84, 0.42), 0.55)
		elif hl_f == 2.0:
			fcol = fcol.lerp(Color(0.95, 0.25, 0.16), 0.55)
		flag_mm.set_instance_color(i, fcol.srgb_to_linear())
		# custom: x=faction, y=unit type idx (icon), z=status trim
		# 0 idle/marching gold, 1 wavering amber, 2 routed red flash,
		# 3 in combat orange (same truthful status as cards/panel)
		var st = sim.squad_status(sq)
		var mstate = 2.0 if st == "溃逃" else (3.0 if st in ["战斗", "冲锋", "射击"]
			else (1.0 if sq.morale < 42.0 else 0.0))
		flag_mm.set_instance_custom_data(i,
			Color(float(sq.faction), float(ICON_IDX[sq.type]), mstate, hl_f))
	# P0.6.1 corner-bracket markers: selected friendly (gold), attack
	# targets (red), move destinations (gold, same style). Brackets hug
	# the formation's real width/depth; interior fully transparent.
	var ring_i = 0
	for sid in selected:
		if ring_i >= 20:
			break
		var sq = sim.squads[sid]
		ring_i = _footprint(ring_i, sq, Color(0.92, 0.76, 0.36, 0.98))
		if sq.order.kind == "move" and ring_i < 34:
			var d: Vector2 = sq.order.pos
			ring_mm.set_instance_transform(ring_i, Transform3D(
				Basis(Vector3.UP, -sq.facing).scaled(Vector3(3.2, 1, 3.2)),
				Vector3(d.x, EOKTerrain.height(d.x, d.y) + 0.09, d.y)))
			ring_mm.set_instance_color(ring_i, Color(0.92, 0.76, 0.36, 0.92))
			ring_mm.set_instance_custom_data(ring_i,
				Color(3.2, 3.2, clampf(cam_size_ref / 62.0, 0.55, 2.4), 0))
			ring_i += 1
		elif sq.order.kind == "attack" and ring_i < 34:
			var tsq = sim.squads[int(sq.order.target_squad)]
			ring_i = _footprint(ring_i, tsq, Color(0.82, 0.36, 0.27, 0.9))
	for i in range(ring_i, 34):
		ring_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0, -50, 0)))
	# arrows
	for i in ARROW_MAX:
		if i < sim.arrows.size():
			var a: Dictionary = sim.arrows[i]
			var p: Vector3 = a.prev.lerp(a.pos, alpha)
			var vel: Vector3 = a.vel
			var basis = Basis.IDENTITY
			if vel.length() > 0.5:
				basis = Basis.looking_at(vel.normalized(), Vector3.UP)
			arrow_mm.set_instance_transform(i, Transform3D(basis, p))
		else:
			arrow_mm.set_instance_transform(i,
				Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0, -50, 0)))
	# fx
	for i in FX_MAX:
		var p: Dictionary = fx_pool[i]
		if p.life > 0.0:
			p.life -= delta
			p.vel.y -= float(p.get("grav", 5.5)) * delta
			p.vel *= maxf(0.0, 1.0 - delta * (0.9 if p.grav < 0.0 else 0.25))
			p.pos += p.vel * delta
			var c: Color = p.color
			var frac = clampf(p.life / maxf(0.01, float(p.get("max_life", 1.0))), 0.0, 1.0)
			c.a *= clampf(frac * 1.8, 0.0, 1.0)
			var grow = 1.0 + (1.0 - frac) * (1.6 if p.grav < 0.0 else 0.0)
			fx_mm.set_instance_transform(i, Transform3D(
				Basis(Vector3.UP, toward_cam).scaled(Vector3.ONE * p.size * grow), p.pos))
			fx_mm.set_instance_color(i, c)
		else:
			fx_mm.set_instance_transform(i,
				Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0, -50, 0)))
	# P0.5 facing arrows on selected squads: direction is a resource
	for i in sim.squads.size():
		if i < selected.size():
			var sq = sim.squads[selected[i]]
			var cen = _squad_centroid(sq)
			var fwd = EOKBattleSim.forward_of(sq.facing)
			var alen = clampf(sim.squad_width(sq) * 0.72, 7.0, 13.0)
			var mid = cen + fwd * (alen * 0.5 + 1.2)
			var tip = cen + fwd * (alen + 1.9)
			var yaw2 = atan2(fwd.x, fwd.y)
			face_shaft_mm.set_instance_transform(i, Transform3D(
				Basis(Vector3.UP, yaw2).scaled(Vector3(1, 1, alen)),
				Vector3(mid.x, EOKTerrain.height(mid.x, mid.y) + 0.38, mid.y)))
			face_head_mm.set_instance_transform(i, Transform3D(
				Basis(Vector3.UP, yaw2 + PI),
				Vector3(tip.x, EOKTerrain.height(tip.x, tip.y) + 0.38, tip.y)))
		else:
			face_shaft_mm.set_instance_transform(i,
				Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0, -50, 0)))
			face_head_mm.set_instance_transform(i,
				Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0, -50, 0)))
	if sim.siege:
		_update_siege_visuals(cam_forward, delta, alpha)
	deploy_zone.visible = sim.phase == "deploy"
	_update_hp_bars(cam_forward, selected)
	_update_preview(drag_preview)
	_update_order_lines(selected)

func _update_preview(drag: Dictionary) -> void:
	if drag.is_empty():
		preview_line.mesh = null
		for i in 200:
			preview_dots.set_instance_transform(i,
				Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0, -50, 0)))
		return
	var a: Vector2 = drag.a
	var b: Vector2 = drag.b
	var im = ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	im.surface_add_vertex(Vector3(a.x, EOKTerrain.height(a.x, a.y) + 0.25, a.y))
	im.surface_add_vertex(Vector3(b.x, EOKTerrain.height(b.x, b.y) + 0.25, b.y))
	# P0.8.3 big facing arrow from the formation centre: shaft + head,
	# readable at iPad zoom while dragging the direction
	var mid: Vector2 = drag.get("mid", (a + b) * 0.5)
	var fwd: Vector2 = drag.facing_vec
	var tip = mid + fwd * 7.5
	var side = Vector2(-fwd.y, fwd.x)
	for off in [-0.34, -0.17, 0.0, 0.17, 0.34]:
		var o = side * off
		im.surface_add_vertex(Vector3(mid.x + o.x,
			EOKTerrain.height(mid.x, mid.y) + 0.3, mid.y + o.y))
		im.surface_add_vertex(Vector3(tip.x + o.x,
			EOKTerrain.height(tip.x, tip.y) + 0.3, tip.y + o.y))
	for sgn in [-1.0, 1.0]:
		var wing = tip - fwd * 2.6 + side * sgn * 1.7
		im.surface_add_vertex(Vector3(tip.x,
			EOKTerrain.height(tip.x, tip.y) + 0.3, tip.y))
		im.surface_add_vertex(Vector3(wing.x,
			EOKTerrain.height(wing.x, wing.y) + 0.3, wing.y))
	im.surface_end()
	preview_line.mesh = im
	var slots: Array = drag.get("slots", [])
	for i in 200:
		if i < slots.size():
			var p: Vector2 = slots[i]
			preview_dots.set_instance_transform(i, Transform3D(Basis.IDENTITY,
				Vector3(p.x, EOKTerrain.height(p.x, p.y) + 0.07, p.y)))
			preview_dots.set_instance_color(i, Color(0.95, 0.85, 0.45, 0.55))
		else:
			preview_dots.set_instance_transform(i,
				Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0, -50, 0)))

## One footprint marker instance for a squad; returns next free ring index.
func _footprint(idx: int, sq, color: Color) -> int:
	# brackets sit just outside the outermost soldiers, not through them
	var w = sim.squad_width(sq) + 1.5
	var depth = sq.spacing + 1.6
	var slots: Array = sq.slots_cache
	if not slots.is_empty():
		var mn = 1e9
		var mx = -1e9
		for v in slots:
			mn = minf(mn, v.y)
			mx = maxf(mx, v.y)
		depth = (mx - mn) + sq.spacing + 1.5
	var cen = _squad_centroid(sq)
	ring_mm.set_instance_transform(idx, Transform3D(
		Basis(Vector3.UP, -sq.facing).scaled(Vector3(w, 1, depth)),
		Vector3(cen.x, EOKTerrain.height(cen.x, cen.y) + 0.09, cen.y)))
	ring_mm.set_instance_color(idx, color)
	ring_mm.set_instance_custom_data(idx,
		Color(w, depth, clampf(cam_size_ref / 62.0, 0.55, 2.4), 0))
	return idx + 1

func _squad_centroid(sq) -> Vector2:
	var c = Vector2.ZERO
	var n = 0
	for id in sq.soldier_ids:
		if sim.soldiers[id].alive:
			c += sim.soldiers[id].pos
			n += 1
	return c / float(maxi(1, n)) if n > 0 else sq.center

## Command feedback: a ground line from each selected squad to its move
## destination (pale gold) or attack target (red), so the player can see
## who is going where at a glance.
func _update_order_lines(selected: Array) -> void:
	if selected.is_empty():
		order_lines.mesh = null
		return
	var im = ImmediateMesh.new()
	var any = false
	for sid in selected:
		if sim.squads[sid].order.kind in ["move", "attack"]:
			any = true
	if not any:
		order_lines.mesh = null
		return
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	any = false
	for sid in selected:
		var sq = sim.squads[sid]
		var dest = Vector2.ZERO
		var col = Color(0.92, 0.80, 0.45, 0.75)
		if sq.order.kind == "move":
			dest = sq.order.pos
		elif sq.order.kind == "attack":
			dest = sim.squads[int(sq.order.target_squad)].center
			col = Color(0.88, 0.36, 0.26, 0.8)
		else:
			continue
		any = true
		var from = sq.center
		var segs = 14
		for i in segs:
			if i % 2 == 1:
				continue  # dashed
			var a = from.lerp(dest, float(i) / float(segs))
			var b = from.lerp(dest, float(i + 1) / float(segs))
			im.surface_set_color(col)
			im.surface_add_vertex(Vector3(a.x, EOKTerrain.height(a.x, a.y) + 0.32, a.y))
			im.surface_set_color(col)
			im.surface_add_vertex(Vector3(b.x, EOKTerrain.height(b.x, b.y) + 0.32, b.y))
	im.surface_end()
	order_lines.mesh = im if any else null

# ---------------------------------------------------------- P0.8 siege
## Fortress + engines built from merged vertex-coloured geometry
## (stone courses, merlons, buttresses, gatehouse, towers, houses),
## dynamic parts (doors, ballistae, ram log, catapult arm, ladders,
## plaza flag, capture ring, structure HP) updated per frame.
func _box(tris: Array, c: Vector3, size: Vector3, col: Color,
		jitter: float = 0.0) -> void:
	var h = size * 0.5
	var v: Array = []
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				v.append(c + Vector3(sx * h.x, sy * h.y, sz * h.z))
	# v index: x-major, then y, then z
	var faces = [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1],
		[2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]
	var fi = 0
	for f in faces:
		var cc = col
		if jitter > 0.0:
			var j = 1.0 + jitter * sin(c.x * 3.1 + c.y * 5.7 + float(fi) * 2.3)
			cc = Color(col.r * j, col.g * j, col.b * j)
		if fi == 3:
			cc = cc.lightened(0.05)  # top face catches the sun
		_tri(tris, v[f[0]], v[f[1]], v[f[2]], cc)
		_tri(tris, v[f[0]], v[f[2]], v[f[3]], cc)
		fi += 1

func _stone_col(x: float, y: float) -> Color:
	var n = 0.5 + 0.5 * sin(x * 1.7 + y * 2.9) * cos(x * 0.6 - y * 1.3)
	var c = Color(0.33, 0.32, 0.30).lerp(Color(0.42, 0.40, 0.37), n)
	if sin(x * 0.23 + 1.0) > 0.55:
		c = c.lerp(Color(0.20, 0.19, 0.18), 0.45)  # scorched staining
	return c

func _mi(mesh: Mesh, parent: Node) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	mi.custom_aabb = AABB(Vector3(-120, -20, -120), Vector3(240, 90, 240))
	parent.add_child(mi)
	return mi

func _build_siege() -> void:
	siege_root = Node3D.new()
	add_child(siege_root)
	var wz = EOKBattleSim.WALL_Z
	var wh = EOKBattleSim.WALL_H
	var gy = EOKTerrain.height(0, wz)
	var def_cloth = Color(0.16, 0.26, 0.42) if sim.defender_faction() == 0 \
		else Color(0.34, 0.10, 0.08)
	# wall in 12 segment groups matching sim wall_segs (breach hides one)
	for si in sim.wall_segs.size():
		var seg: Dictionary = sim.wall_segs[si]
		var cx = float(seg.x)
		var tris: Array = []
		# main curtain in stone courses, skipping the gate opening
		var x = cx - 6.0
		while x < cx + 6.0:
			if absf(x + 1.5) > EOKBattleSim.GATE_HALF + 0.4:
				var course = 0
				while course < 4:
					var cy = gy + 0.85 + float(course) * 1.62
					# P0.8.3 thick curtain: 4.8m of masonry, collision band
					# in the sim matches this depth exactly
					_box(tris, Vector3(x + 1.5, cy, wz),
						Vector3(3.04, 1.66, 4.8), _stone_col(x, cy), 0.10)
					course += 1
				# parapet + merlons on the south edge of the walk
				_box(tris, Vector3(x + 1.5, gy + wh + 0.45, wz + 2.0),
					Vector3(3.04, 0.95, 0.8), _stone_col(x, wh), 0.08)
				_box(tris, Vector3(x + 0.75, gy + wh + 1.25, wz + 2.0),
					Vector3(1.15, 0.75, 0.8), _stone_col(x + 2.0, wh), 0.08)
				_box(tris, Vector3(x + 2.35, gy + wh + 1.25, wz + 2.0),
					Vector3(1.15, 0.75, 0.8), _stone_col(x + 4.0, wh), 0.08)
				# wide wall walk slab + low inner curb on the north edge
				_box(tris, Vector3(x + 1.5, gy + wh - 0.12, wz - 0.2),
					Vector3(3.04, 0.28, 4.6), Color(0.27, 0.26, 0.24), 0.04)
				_box(tris, Vector3(x + 1.5, gy + wh + 0.28, wz - 2.15),
					Vector3(3.04, 0.6, 0.5), _stone_col(x, wh - 1.0), 0.08)
			x += 3.0
		# massive buttress every segment, stepped back into the curtain
		if absf(cx) > 9.0:
			_box(tris, Vector3(cx, gy + 2.2, wz + 3.5), Vector3(2.6, 4.6, 2.6),
				_stone_col(cx, 2.0), 0.08)
			_box(tris, Vector3(cx, gy + 5.0, wz + 3.1), Vector3(2.1, 1.7, 1.8),
				_stone_col(cx, 5.0), 0.08)
			_box(tris, Vector3(cx, gy + 6.15, wz + 2.75), Vector3(1.7, 0.7, 1.1),
				_stone_col(cx, 6.0), 0.08)
		var grp = Node3D.new()
		siege_root.add_child(grp)
		_mi(_mesh_from(tris), grp)
		wall_groups.append(grp)
		# rubble pile shown when breached
		var rtris: Array = []
		for k in 16:
			var rx = cx + rng.randf_range(-5.2, 5.2)
			var rz = wz + rng.randf_range(-2.6, 3.2)
			var rs = rng.randf_range(0.7, 2.1)
			_blob(rtris, Vector3(rx, EOKTerrain.height(rx, rz) + rs * 0.32, rz),
				Vector3(rs, rs * 0.62, rs), _stone_col(rx, 1.0), rng)
		var rgrp = Node3D.new()
		rgrp.visible = false
		siege_root.add_child(rgrp)
		_mi(_mesh_from(rtris), rgrp)
		rubble_groups.append(rgrp)
	# gatehouse: twin turrets + lintel + portcullis + doors
	var gtris: Array = []
	for sx in [-9.2, 9.2]:
		var course2 = 0
		while course2 < 6:
			var cy2 = gy + 0.85 + float(course2) * 1.62
			_box(gtris, Vector3(sx, cy2, wz), Vector3(5.6, 1.66, 6.8),
				_stone_col(sx, cy2), 0.10)
			course2 += 1
		_box(gtris, Vector3(sx, gy + wh + 3.55, wz), Vector3(6.3, 0.6, 7.4),
			Color(0.34, 0.32, 0.29), 0.06)
		for mx in [-2.2, 0.0, 2.2]:
			_box(gtris, Vector3(sx + mx, gy + wh + 4.25, wz + 3.3),
				Vector3(1.2, 0.85, 0.7), _stone_col(sx + mx, wh), 0.08)
		# dark-red orc banner cloth on each turret
		_box(gtris, Vector3(sx, gy + wh + 1.1, wz + 3.45), Vector3(2.0, 3.4, 0.10),
			def_cloth)
		_box(gtris, Vector3(sx, gy + wh + 2.9, wz + 3.49), Vector3(2.3, 0.22, 0.12),
			Color(0.20, 0.15, 0.10))
	_box(gtris, Vector3(0, gy + wh + 1.15, wz), Vector3(13.4, 2.3, 5.8),
		_stone_col(0, wh + 1.0), 0.08)
	_box(gtris, Vector3(0, gy + wh + 2.55, wz), Vector3(14.2, 0.55, 6.4),
		Color(0.34, 0.32, 0.29), 0.06)
	# portcullis bars above the doors
	for bx in range(-5, 6):
		_tube(gtris, Vector3(float(bx), gy + 4.4, wz + 2.95),
			Vector3(float(bx), gy + wh + 0.2, wz + 2.95), 0.07, 0.07, 5,
			Color(0.16, 0.15, 0.14), Color(0.16, 0.15, 0.14))
	_mi(_mesh_from(gtris), siege_root)
	for side in [-1.0, 1.0]:
		var dtris: Array = []
		# planked door leaf with iron bands and studs
		for px in 3:
			_box(dtris, Vector3(side * (1.0 + float(px) * 1.95), gy + 2.9, wz + 2.6),
				Vector3(1.92, 5.8, 0.42), Color(0.42, 0.30, 0.19).lerp(
					Color(0.50, 0.38, 0.24), float(px) * 0.3), 0.08)
		for by in [1.1, 2.9, 4.7]:
			_box(dtris, Vector3(side * 2.95, gy + by, wz + 2.87),
				Vector3(5.9, 0.42, 0.14), Color(0.15, 0.14, 0.13))
		for k in 9:
			_blob(dtris, Vector3(side * (0.8 + float(k % 3) * 2.0),
				gy + 1.1 + float(k / 3) * 1.8, wz + 3.0),
				Vector3(0.17, 0.17, 0.12), Color(0.42, 0.38, 0.30), rng)
		var door = _mi(_mesh_from(dtris), siege_root)
		gate_doors.append(door)
	# ballista towers
	for tw in sim.towers:
		var tx = float(tw.x)
		var ttris: Array = []
		_tube(ttris, Vector3(tx, gy - 0.4, wz), Vector3(tx, gy + wh + 2.2, wz),
			4.5, 3.7, 9, Color(0.34, 0.32, 0.29), Color(0.40, 0.38, 0.34))
		_tube(ttris, Vector3(tx, gy + wh + 2.2, wz), Vector3(tx, gy + wh + 2.75, wz),
			4.45, 4.45, 9, Color(0.36, 0.34, 0.30), Color(0.38, 0.36, 0.32))
		for k in 8:
			var ang = TAU * float(k) / 8.0
			_box(ttris, Vector3(tx + cos(ang) * 4.05, gy + wh + 3.35, wz + sin(ang) * 4.05),
				Vector3(1.25, 0.95, 1.25), _stone_col(tx + cos(ang) * 4.0, wh), 0.08)
		_box(ttris, Vector3(tx, gy + wh - 0.6, wz + 4.05), Vector3(2.1, 3.6, 0.10),
			def_cloth)
		_mi(_mesh_from(ttris), siege_root)
		# P0.8.3 ballista: big readable machine -- heavy frame, twin
		# torsion skeins, long trough, animated arms + loaded bolt,
		# recoil on firing. Aims at the sim's tracked target.
		var bal = Node3D.new()
		bal.position = Vector3(tx, gy + wh + 2.75, wz)
		siege_root.add_child(bal)
		var btris: Array = []
		var bwood = Color(0.40, 0.29, 0.17)
		var bdark = Color(0.28, 0.20, 0.12)
		_box(btris, Vector3(0, 0.28, 0), Vector3(2.9, 0.56, 3.4), bdark, 0.06)
		_box(btris, Vector3(0, 0.85, -0.2), Vector3(0.7, 1.15, 0.7), bwood, 0.06)
		for sx2 in [-1.08, 1.08]:
			_box(btris, Vector3(sx2, 1.05, 1.05), Vector3(0.42, 1.7, 0.9), bwood, 0.06)
			_tube(btris, Vector3(sx2, 0.55, 1.05), Vector3(sx2, 1.85, 1.05),
				0.40, 0.40, 9, Color(0.52, 0.42, 0.25), Color(0.46, 0.37, 0.22))
			_tube(btris, Vector3(sx2, 1.95, 1.05), Vector3(sx2, 2.12, 1.05),
				0.46, 0.46, 9, Color(0.30, 0.29, 0.28), Color(0.30, 0.29, 0.28))
		_box(btris, Vector3(0, 1.98, 1.05), Vector3(2.9, 0.34, 0.8), bwood, 0.06)
		_box(btris, Vector3(0, 1.62, 0.35), Vector3(0.42, 0.36, 4.3),
			Color(0.46, 0.35, 0.21), 0.06)  # trough
		_box(btris, Vector3(0, 1.15, -1.55), Vector3(1.5, 0.5, 0.5), bdark, 0.06)
		for wx in [-1.25, 1.25]:
			_tube(btris, Vector3(wx, 0.05, -1.35), Vector3(wx, 0.95, -0.5),
				0.13, 0.11, 6, bwood, bdark)
			_tube(btris, Vector3(wx, 0.05, 1.55), Vector3(wx, 0.95, 0.7),
				0.13, 0.11, 6, bwood, bdark)
		_mi(_mesh_from(btris), bal)
		# arms + string, swept by recoil
		var arms = Node3D.new()
		arms.position = Vector3(0, 1.78, 1.05)
		bal.add_child(arms)
		var atris: Array = []
		for sgn in [-1.0, 1.0]:
			_tube(atris, Vector3(sgn * 1.08, 0, 0), Vector3(sgn * 2.75, 0.12, 0.95),
				0.15, 0.09, 6, Color(0.44, 0.32, 0.19), Color(0.38, 0.27, 0.16))
			_tube(atris, Vector3(sgn * 2.75, 0.12, 0.95), Vector3(0, 0.05, -0.55),
				0.035, 0.035, 4, Color(0.72, 0.66, 0.52), Color(0.72, 0.66, 0.52))
		_mi(_mesh_from(atris), arms)
		ballista_arms.append(arms)
		# loaded bolt, visible while the machine is spanned
		var bolt_node = Node3D.new()
		bolt_node.position = Vector3(0, 1.86, 0.35)
		bal.add_child(bolt_node)
		var vtris: Array = []
		_tube(vtris, Vector3(0, 0, -1.5), Vector3(0, 0, 2.05), 0.085, 0.085, 6,
			Color(0.55, 0.44, 0.28), Color(0.55, 0.44, 0.28))
		_tube(vtris, Vector3(0, 0, 2.05), Vector3(0, 0, 2.75), 0.13, 0.01, 6,
			Color(0.62, 0.62, 0.64), Color(0.50, 0.50, 0.52))
		_box(vtris, Vector3(0, 0.16, -1.35), Vector3(0.05, 0.34, 0.7),
			Color(0.70, 0.62, 0.48))
		_box(vtris, Vector3(0.16, 0, -1.35), Vector3(0.34, 0.05, 0.7),
			Color(0.70, 0.62, 0.48))
		_mi(_mesh_from(vtris), bolt_node)
		ballista_bolts.append(bolt_node)
		ballistae.append(bal)
		tower_tops.append(bal)
	# P0.8.1 inner wall stairs: four stone flights (gatehouse sides +
	# tower sides) from courtyard up to the wall walk, stepped parapets.
	var stris: Array = []
	for sx3 in EOKBattleSim.STAIR_XS:
		var stair_x = float(sx3)
		var steps = 14
		for i in steps:
			var u = float(i) / float(steps - 1)  # 0 top .. 1 foot
			var sz = lerpf(wz - 1.6, EOKBattleSim.STAIR_FOOT_Z, u)
			var sy = gy + wh * (1.0 - u)
			_box(stris, Vector3(stair_x, sy - 0.28, sz),
				Vector3(4.6, 0.55, 1.05), _stone_col(stair_x + float(i), sy), 0.07)
			# solid cheek walls stepping down both sides
			for side3 in [-1.0, 1.0]:
				_box(stris, Vector3(stair_x + side3 * 2.55,
					gy + (sy - gy) * 0.5 + 0.35, sz),
					Vector3(0.55, maxf(0.8, sy - gy + 0.7), 1.05),
					_stone_col(stair_x + side3 * 3.0, sy), 0.09)
		# top landing onto the wall walk + foot platform + foot braziers
		_box(stris, Vector3(stair_x, gy + wh - 0.15, wz - 1.2),
			Vector3(5.6, 0.35, 2.6), Color(0.30, 0.29, 0.27), 0.05)
		_box(stris, Vector3(stair_x, gy + 0.18, EOKBattleSim.STAIR_FOOT_Z - 1.2),
			Vector3(6.2, 0.36, 3.2), Color(0.30, 0.29, 0.27), 0.05)
		for side4 in [-1.0, 1.0]:
			var bx = stair_x + side4 * 3.4
			var bz = EOKBattleSim.STAIR_FOOT_Z - 1.6
			_tube(stris, Vector3(bx, gy, bz), Vector3(bx, gy + 1.5, bz),
				0.16, 0.22, 6, Color(0.18, 0.16, 0.14), Color(0.18, 0.16, 0.14))
			_tube(stris, Vector3(bx, gy + 1.45, bz), Vector3(bx, gy + 1.95, bz),
				0.42, 0.78, 8, Color(0.22, 0.18, 0.14), Color(0.30, 0.20, 0.12))
	_mi(_mesh_from(stris), siege_root)
	# plaza: paved disc, flag, capture ring, braziers, houses, crates
	var ptris: Array = []
	_tube(ptris, Vector3(0, EOKTerrain.height(0, -58) - 0.25, -58),
		Vector3(0, EOKTerrain.height(0, -58) + 0.16, -58),
		EOKBattleSim.PLAZA_R, EOKBattleSim.PLAZA_R, 22,
		Color(0.30, 0.29, 0.27), Color(0.36, 0.34, 0.31))
	for hx in [[-34.0, -52.0], [-26.0, -66.0], [30.0, -64.0], [40.0, -48.0],
			[-48.0, -40.0], [52.0, -58.0]]:
		var hy = EOKTerrain.height(hx[0], hx[1])
		_box(ptris, Vector3(hx[0], hy + 2.1, hx[1]), Vector3(9.0, 4.2, 7.0),
			Color(0.42, 0.37, 0.30), 0.08)
		# pitched roof as a stretched prism of boxes
		_box(ptris, Vector3(hx[0], hy + 4.75, hx[1]), Vector3(9.8, 1.1, 7.8),
			Color(0.30, 0.20, 0.15), 0.06)
		_box(ptris, Vector3(hx[0], hy + 5.65, hx[1]), Vector3(9.8, 0.9, 4.6),
			Color(0.34, 0.23, 0.17), 0.06)
		_box(ptris, Vector3(hx[0], hy + 6.3, hx[1]), Vector3(9.8, 0.7, 1.8),
			Color(0.38, 0.26, 0.19), 0.06)
		_box(ptris, Vector3(hx[0] + 1.8, hy + 1.5, hx[1] + 3.56), Vector3(1.5, 3.0, 0.14),
			Color(0.16, 0.11, 0.07))
		_box(ptris, Vector3(hx[0] - 2.2, hy + 2.4, hx[1] + 3.56), Vector3(1.1, 1.1, 0.14),
			Color(0.72, 0.48, 0.20))
	for cx2 in [[-8.0, -44.0], [9.0, -46.0], [-16.0, -62.0], [14.0, -68.0]]:
		var cy3 = EOKTerrain.height(cx2[0], cx2[1])
		_box(ptris, Vector3(cx2[0], cy3 + 0.65, cx2[1]), Vector3(1.5, 1.3, 1.5),
			Color(0.34, 0.26, 0.17), 0.12)
		_tube(ptris, Vector3(cx2[0] + 1.6, cy3, cx2[1] + 0.6),
			Vector3(cx2[0] + 1.6, cy3 + 1.25, cx2[1] + 0.6), 0.55, 0.48, 8,
			Color(0.30, 0.22, 0.14), Color(0.36, 0.27, 0.17))
	_mi(_mesh_from(ptris), siege_root)
	# plaza flag pole + cloth
	var ftris: Array = []
	var fy = EOKTerrain.height(0, -58)
	_tube(ftris, Vector3(0, fy, -58), Vector3(0, fy + 11.5, -58), 0.17, 0.10, 7,
		Color(0.24, 0.18, 0.12), Color(0.24, 0.18, 0.12))
	_box(ftris, Vector3(0, fy + 0.5, -58), Vector3(2.6, 1.0, 2.6),
		Color(0.34, 0.32, 0.29), 0.08)
	_mi(_mesh_from(ftris), siege_root)
	var cloth = QuadMesh.new()
	cloth.size = Vector2(4.6, 3.1)
	var cmat = StandardMaterial3D.new()
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cmat.albedo_color = def_cloth.lightened(0.12)
	cmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	cloth.material = cmat
	plaza_flag = MeshInstance3D.new()
	plaza_flag.mesh = cloth
	plaza_flag.position = Vector3(2.35, fy + 9.7, -58)
	plaza_flag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	siege_root.add_child(plaza_flag)
	# capture ring on the plaza edge
	var ringq = TorusMesh.new()
	ringq.inner_radius = EOKBattleSim.PLAZA_R - 0.35
	ringq.outer_radius = EOKBattleSim.PLAZA_R + 0.35
	ringq.rings = 40
	ringq.ring_segments = 6
	var rmat2 = StandardMaterial3D.new()
	rmat2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat2.albedo_color = Color(0.92, 0.76, 0.36, 0.85)
	rmat2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ringq.material = rmat2
	capture_ring = MeshInstance3D.new()
	capture_ring.mesh = ringq
	capture_ring.scale = Vector3(1, 0.22, 1)
	capture_ring.position = Vector3(0, fy + 0.32, -58)
	capture_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	siege_root.add_child(capture_ring)
	# braziers at gate + plaza
	var btris2: Array = []
	for bp in [[-8.0, -21.5], [8.0, -21.5], [-7.5, -50.5], [7.5, -50.5],
			[-7.5, -65.5], [7.5, -65.5]]:
		var by2 = EOKTerrain.height(bp[0], bp[1])
		_tube(btris2, Vector3(bp[0], by2, bp[1]), Vector3(bp[0], by2 + 1.5, bp[1]),
			0.16, 0.22, 6, Color(0.18, 0.16, 0.14), Color(0.18, 0.16, 0.14))
		_tube(btris2, Vector3(bp[0], by2 + 1.45, bp[1]), Vector3(bp[0], by2 + 1.95, bp[1]),
			0.42, 0.78, 8, Color(0.22, 0.18, 0.14), Color(0.30, 0.20, 0.12))
	_mi(_mesh_from(btris2), siege_root)
	# engines + ladders + structure hp bars + stones
	for sq in sim.squads:
		if sq.engine == "ram":
			engine_nodes[sq.id] = _build_ram()
		elif sq.engine == "catapult":
			engine_nodes[sq.id] = _build_catapult()
	for i in 8:
		ladder_nodes.append(_build_ladder())
	var hpq = QuadMesh.new()
	hpq.size = Vector2(1, 1)
	var hpmat = StandardMaterial3D.new()
	hpmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hpmat.vertex_color_use_as_albedo = true
	hpmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hpq.material = hpmat
	struct_hp_bg = _multimesh(hpq, 5, true, false, false).multimesh
	struct_hp_fg = _multimesh(hpq, 5, true, false, false).multimesh
	# P0.8.3 flying bolts: thick shaft + iron head, oriented by velocity
	var bolt_mesh = BoxMesh.new()
	bolt_mesh.size = Vector3(0.17, 0.17, 2.9)
	var bolt_mat = StandardMaterial3D.new()
	bolt_mat.albedo_color = Color(0.58, 0.47, 0.30)
	bolt_mat.emission_enabled = true
	bolt_mat.emission = Color(0.30, 0.24, 0.15)
	bolt_mat.emission_energy_multiplier = 0.7
	bolt_mesh.material = bolt_mat
	bolt_mm = _multimesh(bolt_mesh, 12, false, false, true).multimesh
	# P0.8.3 crack/scorch decals on wall segments, towers and gate
	var crack_quad = QuadMesh.new()
	crack_quad.size = Vector2(1, 1)
	var crack_mat = StandardMaterial3D.new()
	crack_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	crack_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	crack_mat.vertex_color_use_as_albedo = true
	crack_mat.albedo_texture = _crack_texture()
	crack_mat.no_depth_test = false
	crack_quad.material = crack_mat
	crack_mm = _multimesh(crack_quad, 15, true, false, false).multimesh
	var stone_mesh = SphereMesh.new()
	stone_mesh.radius = 0.55
	stone_mesh.height = 1.0
	stone_mesh.radial_segments = 7
	stone_mesh.rings = 4
	var smat2 = StandardMaterial3D.new()
	smat2.albedo_color = Color(0.38, 0.36, 0.33)
	smat2.roughness = 1.0
	stone_mesh.material = smat2
	stone_mm = _multimesh(stone_mesh, 16, false, false, true).multimesh

func _build_ram() -> Dictionary:
	# P0.8.1 rebuild (Hao: two black slabs, unreadable). Long hull,
	# correctly pitched hide roof, four spoked wheels outside the frame,
	# suspended log protruding through the open front toward the gate,
	# warm wood / hide / iron so it reads in shadow. Front = local +z.
	var root = Node3D.new()
	siege_root.add_child(root)
	var tris: Array = []
	var wood = Color(0.80, 0.62, 0.40)
	var wood2 = Color(0.70, 0.53, 0.34)
	var dark = Color(0.52, 0.40, 0.27)
	var hide = Color(0.96, 0.82, 0.57)
	var hide2 = Color(0.86, 0.71, 0.48)
	var iron = Color(0.52, 0.52, 0.55)
	# chassis: two long beams + cross beams + axles
	for sx in [-2.05, 2.05]:
		_box(tris, Vector3(sx, 1.02, 0), Vector3(0.42, 0.46, 8.6), wood, 0.06)
		_box(tris, Vector3(sx, 2.05, 0), Vector3(0.34, 0.36, 8.2), wood2, 0.06)
	for cz in [-3.4, -1.2, 1.2, 3.4]:
		_box(tris, Vector3(0, 1.02, cz), Vector3(4.5, 0.40, 0.42), wood2, 0.06)
	for az in [-2.9, 2.9]:
		_tube(tris, Vector3(-2.85, 1.05, az), Vector3(2.85, 1.05, az),
			0.17, 0.17, 7, dark, dark)
	# upright posts (corners + mid) and eave beams
	for sx in [-2.05, 2.05]:
		for sz in [-3.9, -1.3, 1.3, 3.9]:
			_tube(tris, Vector3(sx, 0.9, sz), Vector3(sx, 3.55, sz),
				0.19, 0.16, 6, wood, wood2)
		_box(tris, Vector3(sx, 3.55, 0), Vector3(0.36, 0.36, 8.6), wood, 0.05)
		# side hide panels, lower half only, planked strips
		for pz in [-2.6, 0.0, 2.6]:
			_box(tris, Vector3(sx * 1.04, 2.05, pz), Vector3(0.14, 1.85, 2.45),
				hide2, 0.10)
			_box(tris, Vector3(sx * 1.08, 2.95, pz), Vector3(0.10, 0.22, 2.45),
				dark, 0.05)
	# pitched roof: slabs slope DOWN from ridge to eaves (slope up inward)
	for side in [-1.0, 1.0]:
		var roof = Node3D.new()
		root.add_child(roof)
		var rtris: Array = []
		_box(rtris, Vector3.ZERO, Vector3(3.05, 0.20, 8.9), hide, 0.08)
		# plank battens across the hide, readable from above
		for bz in [-3.6, -2.4, -1.2, 0.0, 1.2, 2.4, 3.6]:
			_box(rtris, Vector3(0, 0.16, bz), Vector3(3.05, 0.10, 0.34),
				wood2, 0.06)
		_box(rtris, Vector3(side * -1.45, 0.14, 0), Vector3(0.30, 0.16, 8.9),
			dark, 0.05)
		var rmi = _mi(_mesh_from(rtris), roof)
		rmi.position = Vector3(side * 1.32, 4.12, 0)
		rmi.rotation.z = -side * 0.46
	_box(tris, Vector3(0, 4.82, 0), Vector3(0.55, 0.36, 9.0), wood2, 0.05)
	# front gable + hide flap above the open mouth; rear push bar
	_box(tris, Vector3(0, 4.05, 4.28), Vector3(3.4, 1.15, 0.18), hide2, 0.08)
	_box(tris, Vector3(0, 3.38, 4.34), Vector3(4.3, 0.34, 0.22), wood, 0.05)
	_box(tris, Vector3(0, 3.55, -4.28), Vector3(4.3, 0.34, 0.22), wood, 0.05)
	_tube(tris, Vector3(-2.5, 1.55, -4.55), Vector3(2.5, 1.55, -4.55),
		0.14, 0.14, 6, wood, wood2)
	for sx in [-2.05, 2.05]:
		_tube(tris, Vector3(sx, 1.55, -4.55), Vector3(sx, 1.05, -3.9),
			0.11, 0.11, 5, dark, dark)
	# iron corner straps
	for sx in [-2.05, 2.05]:
		for sz in [-3.9, 3.9]:
			_box(tris, Vector3(sx, 3.55, sz), Vector3(0.48, 0.48, 0.48), iron, 0.04)
	_mi(_mesh_from(tris), root)
	# four big spoked wheels outside the frame, iron tyres
	var wheels: Array = []
	for wx in [-3.08, 3.08]:
		for wz2 in [-2.9, 2.9]:
			var wtris: Array = []
			for k in 10:
				var ang = TAU * float(k) / 10.0
				var rim = Vector3(0, cos(ang) * 1.14, sin(ang) * 1.14)
				_box(wtris, rim, Vector3(0.40, 0.34, 0.70), wood2, 0.05)
				_tube(wtris, Vector3.ZERO, rim * 0.92, 0.085, 0.07, 5,
					wood, wood2)
			_tube(wtris, Vector3(-0.30, 0, 0), Vector3(0.30, 0, 0),
				0.30, 0.30, 8, iron, iron)
			var wheel = Node3D.new()
			wheel.position = Vector3(wx, 1.14, wz2)
			root.add_child(wheel)
			_mi(_mesh_from(wtris), wheel)
			wheels.append(wheel)
	# suspended battering log: horizontal, iron-capped head through the
	# front mouth pointing at the gate, rope slings to the roof beams
	var log_node = Node3D.new()
	log_node.position = Vector3(0, 3.45, 0)
	root.add_child(log_node)
	var ltris: Array = []
	_tube(ltris, Vector3(0, -1.55, -3.6), Vector3(0, -1.55, 3.9), 0.50, 0.44, 10,
		Color(0.78, 0.60, 0.38), Color(0.66, 0.50, 0.32))
	_tube(ltris, Vector3(0, -1.55, 3.9), Vector3(0, -1.55, 4.85), 0.46, 0.13, 10,
		iron, Color(0.46, 0.46, 0.48))
	for cz in [-2.6, -0.6, 1.4, 3.2]:
		_tube(ltris, Vector3(0, -1.55, cz - 0.16), Vector3(0, -1.55, cz + 0.16),
			0.54, 0.54, 10, iron, iron)
		_tube(ltris, Vector3(-0.30, 0, cz), Vector3(0, -1.10, cz), 0.05, 0.05, 5,
			Color(0.30, 0.24, 0.16), Color(0.30, 0.24, 0.16))
		_tube(ltris, Vector3(0.30, 0, cz), Vector3(0, -1.10, cz), 0.05, 0.05, 5,
			Color(0.30, 0.24, 0.16), Color(0.30, 0.24, 0.16))
	_mi(_mesh_from(ltris), log_node)
	_lift_ram(root)
	return {"root": root, "log": log_node, "wheels": wheels}

## Warm emission lift so the ram reads inside the gatehouse shadow
## (deep shadow opacity otherwise crushes wood/hide to black slabs).
func _lift_ram(root: Node) -> void:
	for child in root.get_children():
		if child is MeshInstance3D:
			var mat = StandardMaterial3D.new()
			mat.vertex_color_use_as_albedo = true
			mat.roughness = 1.0
			mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			mat.emission_enabled = true
			mat.emission = Color(0.40, 0.34, 0.26)
			mat.emission_energy_multiplier = 0.55
			(child as MeshInstance3D).material_override = mat
		_lift_ram(child)

func _build_catapult() -> Dictionary:
	var root = Node3D.new()
	siege_root.add_child(root)
	var tris: Array = []
	var wood = Color(0.46, 0.35, 0.22)
	var dark = Color(0.34, 0.26, 0.17)
	for sx in [-1.7, 1.7]:
		_box(tris, Vector3(sx, 0.95, 0), Vector3(0.42, 0.5, 6.2), wood, 0.08)
		# A-frame uprights
		_tube(tris, Vector3(sx, 1.1, -2.0), Vector3(sx, 4.1, 0.2), 0.20, 0.16, 6, wood, dark)
		_tube(tris, Vector3(sx, 1.1, 2.3), Vector3(sx, 4.1, 0.2), 0.20, 0.16, 6, wood, dark)
		# torsion skein
		_tube(tris, Vector3(sx, 1.35, 0.2), Vector3(sx, 2.35, 0.2), 0.52, 0.52, 8,
			Color(0.44, 0.36, 0.21), Color(0.44, 0.36, 0.21))
	_box(tris, Vector3(0, 1.15, -2.7), Vector3(3.9, 0.45, 0.5), dark, 0.08)
	_box(tris, Vector3(0, 1.15, 2.7), Vector3(3.9, 0.45, 0.5), dark, 0.08)
	_box(tris, Vector3(0, 4.25, 0.2), Vector3(3.9, 0.42, 0.55), wood, 0.08)
	_mi(_mesh_from(tris), root)
	var wheels: Array = []
	for wx in [-2.0, 2.0]:
		for wz2 in [-2.2, 2.2]:
			var wtris: Array = []
			_tube(wtris, Vector3(-0.20, 0, 0), Vector3(0.20, 0, 0), 0.82, 0.82, 10,
				Color(0.26, 0.19, 0.12), Color(0.30, 0.22, 0.14))
			var wheel = Node3D.new()
			wheel.position = Vector3(wx, 0.82, wz2)
			root.add_child(wheel)
			_mi(_mesh_from(wtris), wheel)
			wheels.append(wheel)
	# throwing arm with counterweight + sling stone
	var arm = Node3D.new()
	arm.position = Vector3(0, 1.95, 0.2)
	root.add_child(arm)
	var atris: Array = []
	_tube(atris, Vector3(0, -0.9, -0.4), Vector3(0, 3.4, 0.9), 0.21, 0.13, 7,
		Color(0.36, 0.27, 0.16), Color(0.30, 0.22, 0.13))
	_box(atris, Vector3(0, -1.35, -0.55), Vector3(1.7, 1.5, 1.5),
		Color(0.30, 0.29, 0.27), 0.10)
	_blob(atris, Vector3(0, 3.55, 1.0), Vector3(0.55, 0.5, 0.55),
		Color(0.38, 0.36, 0.33), rng)
	_mi(_mesh_from(atris), arm)
	return {"root": root, "arm": arm, "wheels": wheels}

## Procedural crack/scorch decal: jagged dark fractures + burnt blotches
## on transparent ground; instance alpha carries the damage stage.
func _crack_texture() -> ImageTexture:
	var img = Image.create(160, 200, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var crng = RandomNumberGenerator.new()
	crng.seed = 83083
	# scorch blotches
	for k in 26:
		var cx = crng.randi_range(15, 145)
		var cy = crng.randi_range(15, 185)
		var r = crng.randi_range(7, 26)
		for y in range(maxi(0, cy - r), mini(200, cy + r)):
			for x in range(maxi(0, cx - r), mini(160, cx + r)):
				var d = Vector2(x - cx, y - cy).length() / float(r)
				if d < 1.0:
					var a = (1.0 - d) * 0.30
					var old = img.get_pixel(x, y)
					img.set_pixel(x, y, Color(0.05, 0.045, 0.04,
						maxf(old.a, a)))
	# jagged cracks wandering down from the top, with branches
	for k in 9:
		var x = float(crng.randi_range(12, 148))
		var y = float(crng.randi_range(0, 40))
		var steps = crng.randi_range(26, 52)
		for st in steps:
			var w = 2 if st < steps / 2 else 1
			for dy in range(-w, w + 1):
				for dx in range(-w, w + 1):
					var px = int(x) + dx
					var py = int(y) + dy
					if px >= 0 and px < 160 and py >= 0 and py < 200:
						img.set_pixel(px, py, Color(0.03, 0.03, 0.03, 0.92))
			x += crng.randf_range(-3.4, 3.4)
			y += crng.randf_range(2.2, 5.2)
			if y > 198.0:
				break
	return ImageTexture.create_from_image(img)

func _build_ladder() -> Node3D:
	# P0.8.3 narrow single-man ladder with iron hooks over the parapet
	var root = Node3D.new()
	root.visible = false
	siege_root.add_child(root)
	var tris: Array = []
	for sx in [-0.52, 0.52]:
		_tube(tris, Vector3(sx, 0, 0), Vector3(sx, 8.8, 0), 0.10, 0.085, 6,
			Color(0.42, 0.32, 0.20), Color(0.34, 0.26, 0.16))
		_tube(tris, Vector3(sx, 8.8, 0), Vector3(sx, 9.15, -0.55), 0.07, 0.05, 5,
			Color(0.35, 0.35, 0.37), Color(0.35, 0.35, 0.37))
	var ry = 0.65
	while ry < 8.6:
		_tube(tris, Vector3(-0.52, ry, 0), Vector3(0.52, ry, 0), 0.065, 0.065, 5,
			Color(0.48, 0.37, 0.23), Color(0.48, 0.37, 0.23))
		ry += 0.78
	_mi(_mesh_from(tris), root)
	return root

func _update_siege_visuals(cam_forward: Vector2, delta: float, alpha: float = 1.0) -> void:
	var wz = EOKBattleSim.WALL_Z
	var wh = EOKBattleSim.WALL_H
	var gy = EOKTerrain.height(0, wz)
	# gate doors: sag with damage, fall when broken
	var frac = sim.gate_hp / sim.gate_max
	for i in gate_doors.size():
		var door: MeshInstance3D = gate_doors[i]
		if sim.gate_broken:
			door.rotation.x = -1.35
			door.position.y = -2.4
		else:
			door.rotation.x = (1.0 - frac) * 0.06
			door.position.y = -(1.0 - frac) * 0.35
	for i in sim.wall_segs.size():
		var breached: bool = sim.wall_segs[i].breached
		wall_groups[i].visible = not breached
		rubble_groups[i].visible = breached
	# P0.8.3 ballistae track the sim's chosen target, recoil on firing,
	# arms sweep, loaded bolt vanishes until re-spanned
	for ti in sim.towers.size():
		var tw: Dictionary = sim.towers[ti]
		var bal: Node3D = ballistae[ti]
		bal.visible = not tw.dead
		if tw.dead:
			continue
		var aim: Vector2 = tw.get("aim", Vector2(float(tw.x), wz + 30.0))
		var want = atan2(aim.x - float(tw.x), aim.y - wz)
		bal.rotation.y = lerp_angle(bal.rotation.y, want,
			1.0 - exp(-2.6 * delta))
		var rec = float(tw.get("recoil", 0.0))
		var back = Vector3(sin(bal.rotation.y), 0, cos(bal.rotation.y))
		bal.position = Vector3(float(tw.x), gy + wh + 2.75, wz) - back * rec * 0.55
		var arms: Node3D = ballista_arms[ti]
		arms.rotation.y = rec * 0.30
		arms.scale = Vector3(1.0 + rec * 0.16, 1.0, 1.0 - rec * 0.22)
		var loaded: Node3D = ballista_bolts[ti]
		loaded.visible = float(tw.cd) < 2.3
		loaded.position.z = 0.35 - rec * 1.1
	# engines follow their crew anchor
	for sid in engine_nodes:
		var sq = sim.squads[sid]
		var parts: Dictionary = engine_nodes[sid]
		var root: Node3D = parts.root
		root.visible = sq.alive > 0
		root.position = Vector3(sq.center.x,
			EOKTerrain.height(sq.center.x, sq.center.y)
			- (0.30 if sq.engine_dead else 0.0), sq.center.y)
		root.rotation.y = sq.facing
		root.rotation.z = 0.055 if sq.engine_dead else 0.0  # wreck slump
		for wheel in parts.wheels:
			(wheel as Node3D).rotation.x += sq.speed_now * delta * 1.05
		if sq.engine == "ram":
			var log_node: Node3D = parts.log
			var swing = sin(sq.engine_anim * PI * 2.0 - PI * 0.5) \
				if sq.order.kind == "siege" and sq.fighting_count < 3 else 0.0
			log_node.rotation.x = swing * 0.30
		else:
			var arm: Node3D = parts.arm
			# arm rests loaded, snaps up at the end of the reload cycle
			var a = sq.engine_anim
			arm.rotation.x = -0.85 + (1.55 * pow(a, 6.0) if a > 0.86 else 0.0)
	# P0.8.3 ladders in pairs, aligned with the sim's two climb lanes,
	# feet clear of the thick wall face
	var li = 0
	for sq in sim.squads:
		if (sq.climbing or sq.ladder_placed) and sq.alive > 0:
			for lane_off in [-sim.LADDER_LANE_DX, sim.LADDER_LANE_DX]:
				if li >= ladder_nodes.size():
					break
				var lad: Node3D = ladder_nodes[li]
				li += 1
				lad.visible = true
				lad.position = Vector3(sq.ladder_x + lane_off, gy - 0.2, wz + 5.2)
				lad.rotation.x = 0.42
	for i in range(li, ladder_nodes.size()):
		ladder_nodes[i].visible = false
	# plaza flag wave + capture ring colour by progress
	if plaza_flag:
		plaza_flag.rotation.y = 0.35 * sin(fx_time * 2.6)
		var cm = plaza_flag.mesh.material as StandardMaterial3D
		cm.albedo_color = Color(0.42, 0.12, 0.09).lerp(
			Color(0.30, 0.44, 0.68), sim.capture / 100.0)
	if capture_ring:
		var pulse = 1.0 + 0.03 * sin(fx_time * 3.4)
		capture_ring.scale = Vector3(pulse, 0.22, pulse)
		var rmat3 = capture_ring.mesh.material as StandardMaterial3D
		rmat3.albedo_color = Color(0.92, 0.76, 0.36, 0.85).lerp(
			Color(0.45, 0.62, 0.92, 0.95), sim.capture / 100.0)
	# brazier flames
	brazier_t -= delta
	if brazier_t <= 0.0:
		brazier_t = 0.16
		for bp in [[-8.0, -21.5], [8.0, -21.5], [-7.5, -50.5], [7.5, -50.5],
				[-7.5, -65.5], [7.5, -65.5]]:
			spawn_fx(Vector3(bp[0], EOKTerrain.height(bp[0], bp[1]) + 2.0, bp[1]), "flame")
	# structure + engine HP bars: gate, towers, ram, catapult
	var yaw = atan2(-cam_forward.x, -cam_forward.y)
	var rgt = Vector2(cam_forward.y, -cam_forward.x)
	var bw = cam_size_ref * 0.085
	var bh = cam_size_ref * 0.0095
	var structs = [[Vector2(0, wz), gy + wh + 4.6, frac],
		[Vector2(float(sim.towers[0].x), wz), gy + wh + 5.6,
			float(sim.towers[0].hp) / float(sim.towers[0].max)],
		[Vector2(float(sim.towers[1].x), wz), gy + wh + 5.6,
			float(sim.towers[1].hp) / float(sim.towers[1].max)]]
	for sq3 in sim.squads:
		if sq3.engine != "" and sq3.alive > 0 and not sq3.engine_dead:
			structs.append([sq3.center,
				EOKTerrain.height(sq3.center.x, sq3.center.y) + 7.4,
				sq3.engine_hp / maxf(1.0, sq3.engine_max)])
	for i in 5:
		if i >= structs.size():
			var hidden = Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO),
				Vector3(0, -50, 0))
			struct_hp_bg.set_instance_transform(i, hidden)
			struct_hp_fg.set_instance_transform(i, hidden)
			continue
		var sp: Vector2 = structs[i][0]
		var sy: float = structs[i][1]
		var sf: float = clampf(float(structs[i][2]), 0.0, 1.0)
		struct_hp_bg.set_instance_transform(i, Transform3D(
			Basis(Vector3.UP, yaw).scaled(Vector3(bw, bh, 1)), Vector3(sp.x, sy, sp.y)))
		struct_hp_bg.set_instance_color(i, Color(0.05, 0.05, 0.05, 0.75))
		var fc = sp - rgt * (bw * (1.0 - sf) * 0.5)
		struct_hp_fg.set_instance_transform(i, Transform3D(
			Basis(Vector3.UP, yaw).scaled(Vector3(maxf(bw * sf, 0.001), bh * 0.72, 1)),
			Vector3(fc.x, sy, fc.y)))
		struct_hp_fg.set_instance_color(i,
			Color(0.88, 0.22, 0.16, 0.95) if sf < 0.35
			else Color(0.85, 0.42, 0.20, 0.95))
	# P0.8.3 crack/scorch decals deepen with masonry damage
	var ci = 0
	for seg in sim.wall_segs:
		var dmg = 1.0 - clampf(float(seg.hp) / float(seg.max), 0.0, 1.0)
		var sc = 0.55 + dmg * 0.75
		crack_mm.set_instance_transform(ci, Transform3D(
			Basis(Vector3.RIGHT * 11.5 * sc, Vector3.UP * 6.4 * sc, Vector3.BACK),
			Vector3(float(seg.x), gy + 3.3, wz + 2.48)))
		crack_mm.set_instance_color(ci, Color(1, 1, 1,
			0.0 if seg.breached else clampf(dmg * 0.85, 0.0, 0.80)))
		ci += 1
	for tw2 in sim.towers:
		var tdmg = 1.0 - clampf(float(tw2.hp) / float(tw2.max), 0.0, 1.0)
		var tsc = 0.5 + tdmg * 0.8
		crack_mm.set_instance_transform(ci, Transform3D(
			Basis(Vector3.RIGHT * 8.2 * tsc, Vector3.UP * 10.5 * tsc, Vector3.BACK),
			Vector3(float(tw2.x), gy + 5.2, wz + 4.62)))
		crack_mm.set_instance_color(ci, Color(1, 1, 1,
			0.0 if tw2.dead else clampf(tdmg * 0.85, 0.0, 0.80)))
		ci += 1
	var gdmg = 1.0 - frac
	crack_mm.set_instance_transform(ci, Transform3D(
		Basis(Vector3.RIGHT * 12.0, Vector3.UP * 7.6, Vector3.BACK),
		Vector3(0, gy + 3.8, wz + 3.62)))
	crack_mm.set_instance_color(ci, Color(1, 1, 1,
		0.0 if sim.gate_broken else clampf(gdmg * 0.8, 0.0, 0.78)))
	ci += 1
	crack_mm.visible_instance_count = ci
	# P0.8.3 stones render-interpolated between sim ticks: continuous
	# arc and tumble at any display rate (was 15Hz stepping)
	for i in 16:
		if i < sim.stones.size():
			var st: Dictionary = sim.stones[i]
			var spos: Vector3 = st.prev.lerp(st.pos, alpha)
			var sage = lerpf(float(st.get("prev_age", 0.0)),
				float(st.get("age", 0.0)), alpha)
			stone_mm.set_instance_transform(i, Transform3D(
				Basis(Vector3.RIGHT, sage * 3.4 + float(i) * 1.7)
				* Basis(Vector3.UP, sage * 2.1), spos))
		else:
			stone_mm.set_instance_transform(i,
				Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0, -50, 0)))
	# P0.8.3 ballista bolts: thick shaft along velocity, interpolated,
	# dust-streak trail so the shot reads across the field
	for i in 12:
		if i < sim.bolts.size():
			var b: Dictionary = sim.bolts[i]
			var bpos: Vector3 = b.prev.lerp(b.pos, alpha)
			bolt_mm.set_instance_transform(i, Transform3D(
				Basis.looking_at(b.vel.normalized(), Vector3.UP), bpos))
			spawn_fx(bpos, "bolt_trail")
		else:
			bolt_mm.set_instance_transform(i,
				Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0, -50, 0)))
