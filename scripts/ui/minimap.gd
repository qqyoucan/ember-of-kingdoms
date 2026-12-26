extends Control
## Tactical minimap: squad dots on the battlefield outline. Click to jump camera.

signal jump_to(world_pos: Vector2)

var sim: EOKBattleSim
var selected: Array = []
var cam_focus = Vector2.ZERO

func _ready() -> void:
	custom_minimum_size = Vector2(196, 196)
	mouse_filter = MOUSE_FILTER_STOP

func _world_to_map(p: Vector2) -> Vector2:
	return Vector2((p.x + 90.0) / 180.0, (p.y + 90.0) / 180.0) * size

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var frac: Vector2 = event.position / size
		jump_to.emit(Vector2(frac.x * 180.0 - 90.0, frac.y * 180.0 - 90.0))
		accept_event()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.15, 0.14, 0.12, 0.88))
	# road
	var pts = PackedVector2Array()
	for i in range(-85, 86, 5):
		pts.append(_world_to_map(Vector2(EOKTerrain.road_x(float(i)), float(i))))
	draw_polyline(pts, Color(0.38, 0.35, 0.29, 0.8), 2.0)
	# P0.7 river + fords + groves follow the generated terrain
	if EOKTerrain.river_strength() >= 0.2:
		var rpts = PackedVector2Array()
		for i in range(-85, 86, 5):
			rpts.append(_world_to_map(Vector2(float(i), EOKTerrain.river_z(float(i)))))
		draw_polyline(rpts, Color(0.30, 0.42, 0.48, 0.85), 2.5)
		for f in EOKTerrain.ford_points():
			draw_circle(_world_to_map(f), 3.0, Color(0.85, 0.78, 0.55, 0.95))
	for g in EOKTerrain.groves():
		var gv: Vector3 = g
		draw_circle(_world_to_map(Vector2(gv.x, gv.y)), gv.z * 0.55,
			Color(0.16, 0.19, 0.13, 0.55))
	if sim == null:
		return
	if sim.siege:
		var wz = EOKBattleSim.WALL_Z
		draw_line(_world_to_map(Vector2(-72, wz)), _world_to_map(Vector2(72, wz)),
			Color(0.62, 0.60, 0.55, 0.95), 3.5)
		draw_circle(_world_to_map(Vector2(0, wz)), 3.6,
			Color(0.45, 0.80, 0.40) if sim.gate_broken else Color(0.85, 0.55, 0.25))
		for tw in sim.towers:
			draw_circle(_world_to_map(Vector2(float(tw.x), wz)), 3.4,
				Color(0.35, 0.33, 0.30) if tw.dead else Color(0.80, 0.38, 0.22))
		draw_arc(_world_to_map(EOKBattleSim.PLAZA), EOKBattleSim.PLAZA_R / 180.0 * size.x,
			0, TAU, 28, Color(0.92, 0.76, 0.36, 0.9), 1.8)
	for sq in sim.squads:
		if sq.alive <= 0:
			continue
		var p = _world_to_map(sq.center)
		var col = Color(0.42, 0.56, 0.78) if sq.faction == 0 else Color(0.72, 0.30, 0.20)
		if sq.id in selected:
			draw_circle(p, 6.0, Color(0.95, 0.85, 0.45))
		draw_circle(p, 3.6, col)
	draw_rect(Rect2(_world_to_map(cam_focus) - Vector2(9, 6), Vector2(18, 12)),
		Color(1, 1, 1, 0.75), false, 1.2)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.72, 0.64, 0.44, 0.9), false, 1.5)
