extends Node3D
## Ember of Kingdoms P0: camera, input, fixed-step loop, HUD wiring.
## Modes: normal play | --p0test | --shots | --perf

var sim: EOKBattleSim
var ai: EOKEnemyAI
var renderer: EOKBattlefieldRenderer
var hud: EOKHud
var audio: EOKBattleAudio
var camera: Camera3D

var selected: Array = []
var groups: Dictionary = {}
var paused = false
var speed = 1.0
var group_mode = false
var menu_open = false

var cam_focus = Vector3(0, 0, 8)
var cam_yaw = PI          # looking north (-z), player army in foreground
var cam_pitch = 0.63      # ~36deg above horizon (P0.2: properly oblique)
var cam_size = 62.0       # orthographic size

var accumulator = 0.0
var sim_ms_ema = 0.0
var tick_dt = 0.05

# input state
var lmb_down = false
var lmb_start = Vector2.ZERO
var lmb_dragging = false
var rmb_down = false
var rmb_start = Vector2.ZERO
var rmb_start_ground = Vector2.ZERO
var rmb_dragging = false
var mmb_down = false
var last_rmb_click_msec = 0
var drag_preview: Dictionary = {}
var gestures = EOKTouchGestures.new()
var touch_clock = 0.0

var mode = "play"
var mode_time = 0.0
var shot_stage = 0
var shot_impacts0 = 0
var shake_t: float = 0.0  # P0.6 cavalry impact camera shake
var shake_enabled: bool = true
var perf_samples: Array = []
var seed_rng = RandomNumberGenerator.new()  # P0.7 terrain seeds
var p07_stage: int = 0

func _ready() -> void:
	var args = OS.get_cmdline_user_args()
	if "--bench" in args:
		var bsim = EOKBattleSim.new(42)
		bsim.setup_battle()
		for sq in bsim.squads:
			bsim.order_attack([sq.id], (sq.id + 5) % 10, true, false)
		var bt0 = Time.get_ticks_usec()
		for i in 600:
			bsim.tick(0.05)
		var bms = float(Time.get_ticks_usec() - bt0) / 1000.0
		print("BENCH 600 ticks %.0f ms total, %.3f ms/tick, deaths=%d/%d engaged=%d" % [
			bms, bms / 600.0, bsim.stats.deaths[0], bsim.stats.deaths[1], bsim.stats.engaged])
		get_tree().quit(0)
		return
	if "--p0test" in args:
		var failures = EOKP0Test.run()
		get_tree().quit(1 if failures > 0 else 0)
		return
	if "--shots" in args:
		mode = "shots"
	elif "--bannershot" in args:
		mode = "bannershot"
	elif "--p05shot" in args:
		mode = "p05shot"
	elif "--p06shot" in args:
		mode = "p06shot"
	elif "--p061shot" in args:
		mode = "p061shot"
	elif "--p07shots" in args:
		mode = "p07shots"
	elif "--p071shot" in args:
		mode = "p071shot"
	elif "--p08shots" in args:
		mode = "p08shots"
	elif "--p081shots" in args:
		mode = "p081shots"
	elif "--p082shots" in args:
		mode = "p082shots"
	elif "--p083shots" in args:
		mode = "p083shots"
	elif "--perf" in args:
		mode = "perf"
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	seed_rng.randomize()
	var cfg = EOKConfig.load_config()
	tick_dt = 1.0 / float(cfg.get("sim_tick_hz", 20))
	sim = EOKBattleSim.new(int(cfg.get("seed", 20261225)))
	sim.setup_battle()
	if mode == "play":
		sim.enter_deploy()  # P0.3: free opening deployment
		selected = [0]
		cam_focus = Vector3(0, 0, 16)
		cam_size = 78.0
	ai = EOKEnemyAI.new(sim)
	renderer = EOKBattlefieldRenderer.new()
	add_child(renderer)
	renderer.build(sim)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.near = 0.5
	camera.far = 420.0
	add_child(camera)
	audio = EOKBattleAudio.new()
	add_child(audio)
	hud = EOKHud.new()
	add_child(hud)
	hud.build(sim)
	hud.pause_toggled.connect(_toggle_pause)
	hud.speed_set.connect(func(m: float) -> void:
		speed = m
		paused = false)
	hud.order_action.connect(_on_order_action)
	hud.card_clicked.connect(_on_card_clicked)
	hud.menu_action.connect(_on_menu_action)
	hud.camera_action.connect(_on_camera_action)
	hud.auto_toggled.connect(func(sid: int) -> void:
		sim.set_auto([sid], not sim.squads[sid].auto))
	hud.auto_all_toggled.connect(func() -> void:
		var player_ids: Array = []
		for sq in sim.squads:
			if sq.faction == 0:
				player_ids.append(sq.id)
		var any_off = false
		for i in player_ids:
			if not sim.squads[i].auto:
				any_off = true
		sim.set_auto(player_ids, any_off))
	hud.inspect_closed.connect(func() -> void: pass)
	hud.deploy_action.connect(_on_deploy_action)
	hud.restart_requested.connect(_show_terrain_select)  # P0.7: again = pick battlefield
	hud.terrain_selected.connect(_on_terrain_selected)
	hud.card_double_clicked.connect(func(sid: int) -> void:
		var c: Vector2 = sim.squads[sid].center
		cam_focus = Vector3(c.x, 0, c.y)
		cam_size = minf(cam_size, 36.0))
	gestures.form_hit_test = func(screen: Vector2) -> bool:
		if selected.is_empty():
			return false
		if _pick_banner(screen, 0, 64.0) in selected:
			return true
		return _pick_squad(_ground_point(screen), 0) in selected
	# P0.8.3 long-press at the destination + drag = facing arrow
	gestures.long_press_form = func() -> bool:
		return not selected.is_empty()
	hud.minimap_jump.connect(func(p: Vector2) -> void:
		cam_focus = Vector3(p.x, 0, p.y))
	_update_camera(0.0)
	if mode == "play":
		hud.show_select()  # P0.7: choose terrain before deployment
	elif mode == "p07shots":
		_p07_apply_stage(0)
	elif mode == "p071shot":
		_setup_p071shot()
	elif mode == "p08shots":
		_setup_p08shots()
	elif mode == "p081shots":
		_setup_p081shots()
	elif mode == "p082shots":
		_setup_p082shots()
	elif mode == "p083shots":
		_setup_p083shots()
	elif mode == "p06shot":
		_setup_p06shot()
	elif mode == "p061shot":
		_setup_p061shot()
	elif mode == "shots":
		_setup_shots()
	elif mode == "bannershot":
		_setup_bannershot()
	elif mode == "p05shot":
		_setup_p05shot()
	elif mode == "perf":
		_setup_perf()

func _setup_shots() -> void:
	speed = 1.0
	sim.enter_deploy()
	# showcase a custom layout: spear+sword forward, archers on the rise,
	# cavalry refused on the wings
	sim.deploy_place(0, Vector2(-14, 20), PI, 10)
	sim.deploy_place(1, Vector2(12, 20), PI, 10)
	sim.deploy_place(2, Vector2(0, 38), PI, 14)
	sim.deploy_place(3, Vector2(-44, 30), PI, 8)
	sim.deploy_place(4, Vector2(44, 32), PI, 6)
	selected = [0]
	hud.show_inspect(0)
	cam_focus = Vector3(0, 0, 14)
	cam_size = 88.0
	cam_pitch = 0.63

## P0.4 banner verification shot: line-locked melee close-up.
func _setup_bannershot() -> void:
	sim.enter_deploy()
	sim.deploy_place(0, Vector2(-13, 14), PI, 10)
	sim.deploy_place(1, Vector2(13, 14), PI, 10)
	sim.deploy_place(2, Vector2(0, 30), PI, 14)
	sim.deploy_place(3, Vector2(-40, 20), PI, 8)
	sim.deploy_place(4, Vector2(40, 22), PI, 6)
	sim.start_battle()
	sim.order_attack([0], 5, true, false)
	sim.order_attack([1], 6, true, false)
	sim.order_attack([5], 0, true, false)
	sim.order_attack([6], 1, true, false)
	for i in 700:
		ai.update(tick_dt)
		sim.tick(tick_dt)
	selected = [0]
	hud.show_inspect(0)
	cam_focus = Vector3(0, 0, 2)
	cam_size = 52.0
	cam_pitch = 0.63

## P0.5 verification shot: corpses, sparks/dust, facing arrow, cards.
func _setup_p05shot() -> void:
	sim.enter_deploy()
	sim.deploy_place(0, Vector2(-13, 14), PI, 10)
	sim.deploy_place(1, Vector2(13, 14), PI, 10)
	sim.deploy_place(2, Vector2(0, 30), PI, 14)
	sim.deploy_place(3, Vector2(-40, 20), PI, 8)
	sim.deploy_place(4, Vector2(40, 22), PI, 6)
	sim.start_battle()
	sim.order_attack([0], 5, true, false)
	sim.order_attack([1], 6, true, false)
	sim.order_attack([3], 7, true, false)
	sim.order_attack([5], 0, true, false)
	sim.order_attack([6], 1, true, false)
	for i in 1500:
		ai.update(tick_dt)
		sim.tick(tick_dt)
	selected = [0]
	hud.show_inspect(5)
	cam_focus = Vector3(0, 0, 2)
	cam_size = 46.0
	cam_pitch = 0.63

## P0.6 verification: cavalry charge impact, corpses, advantage markers.
func _setup_p06shot() -> void:
	sim.enter_deploy()
	sim.deploy_place(0, Vector2(-13, 14), PI, 10)
	sim.deploy_place(1, Vector2(13, 14), PI, 10)
	sim.deploy_place(2, Vector2(0, 30), PI, 14)
	sim.deploy_place(3, Vector2(-40, 20), PI, 8)
	sim.deploy_place(4, Vector2(40, 22), PI, 6)
	sim.start_battle()
	sim.order_attack([0], 5, true, false)
	sim.order_attack([1], 6, true, false)
	sim.order_attack([3], 7, true, false)
	sim.order_attack([4], 6, true, false)
	sim.order_attack([5], 0, true, false)
	sim.order_attack([6], 1, true, false)
	sim.order_attack([8], 2, true, false)
	for i in 820:
		ai.update(tick_dt)
		sim.tick(tick_dt)
	selected = [4]
	hud.show_inspect(4)
	var hc: Vector2 = sim.squads[4].center
	cam_focus = Vector3(hc.x, 0, hc.y)
	cam_size = 34.0
	cam_pitch = 0.63

## P0.6.1 verification: corner-bracket selection (multi-select in deploy,
## then gold move destination + red attack target in battle).
func _setup_p061shot() -> void:
	sim.enter_deploy()
	sim.deploy_place(0, Vector2(-16, 16), PI, 10)
	sim.deploy_place(1, Vector2(14, 16), PI, 10)
	sim.deploy_place(2, Vector2(0, 34), PI, 14)
	sim.deploy_place(3, Vector2(-42, 22), PI, 8)
	sim.deploy_place(4, Vector2(42, 24), PI, 6)
	selected = [0, 1, 3]
	cam_focus = Vector3(0, 0, 14)
	cam_size = 66.0
	cam_pitch = 0.63

## P0.7.1 verification: light cavalry runs down fleeing archers,
## riders off-slot cutting into the ranks, archers falling.
func _setup_p071shot() -> void:
	for sq in sim.squads:
		if sq.id != 3 and sq.id != 7:
			sq.center = Vector2(-74.0 + float(sq.id) * 3.0,
				76.0 if sq.faction == 0 else -76.0)
			sq.order = {"kind": "hold"}
			for id in sq.soldier_ids:
				sim.soldiers[id].pos = sq.center
				sim.soldiers[id].prev = sq.center
	var hunter = sim.squads[3]
	var prey = sim.squads[7]
	hunter.center = Vector2(-38, 34)
	prey.center = Vector2(-14, 34)
	for sqp in [hunter, prey]:
		sqp.facing = PI * 0.5
		sqp.fwd = EOKBattleSim.forward_of(sqp.facing)
		sqp.rgt = EOKBattleSim.right_of(sqp.facing)
		sqp.slots_cache = EOKFormation.slots(sqp.formation, sqp.alive, sqp.cols, sqp.spacing)
		sqp.slots_key = "%s|%d|%d" % [sqp.formation, sqp.alive, sqp.cols]
		for id in sqp.soldier_ids:
			var sd = sim.soldiers[id]
			sd.pos = sim._slot_world(sqp, sd, sqp.slots_cache)
			sd.prev = sd.pos
			sd.facing = sqp.facing
	prey.ammo = 0
	sim.order_move([7], Vector2(70, 34), true, false)
	sim.order_attack([3], 7, true, false)
	var guard = 0
	while prey.alive > 36 and guard < 500:
		sim.tick(tick_dt)
		guard += 1
	for i in 12:
		sim.tick(tick_dt)
	selected = [3]
	hud.show_inspect(7)
	cam_focus = Vector3(prey.center.x, 0, prey.center.y)
	cam_size = 36.0
	cam_pitch = 0.63


## P0.8 staged siege: engines + ladders ordered, battle running.
func _setup_p08shots() -> void:
	_apply_terrain("siege", 777)
	sim.start_battle()
	sim.order_siege([5], "gate", true)
	sim.order_siege([6], "tower0", true)
	sim.order_siege([0], "wall:-18", true)
	sim.order_siege([1], "wall:16", true)
	sim.order_move([2], Vector2(-2, -4), false, false, PI)
	for i in 20 * 7:
		ai.update(tick_dt)
		sim.tick(tick_dt)
	selected = [5, 6]
	cam_focus = Vector3(0, 0, -12)
	cam_size = 110.0
	cam_pitch = 0.63

## P0.8.1 staged defence: archers deployed on wall, stairs in use.
func _setup_p081shots() -> void:
	_apply_terrain("defend", 777)
	sim.deploy_place(9, Vector2(-20, EOKBattleSim.WALL_Z))
	sim.deploy_place(7, Vector2(22, EOKBattleSim.WALL_Z))
	selected = [9]
	cam_focus = Vector3(-6, 0, -30)
	cam_size = 72.0
	cam_pitch = 0.63

## P0.8.2 playtest shots: real orders only (no teleports) — assault
## develops, gate falls, plaza fight; then defence wall archers.
func _setup_p082shots() -> void:
	_apply_terrain("siege", 777)
	sim.deploy_place(5, Vector2(-6, 6))
	sim.deploy_place(6, Vector2(24, 34))
	sim.deploy_place(0, Vector2(-20, 14))
	sim.deploy_place(1, Vector2(18, 14))
	sim.start_battle()
	sim.order_siege([6], "tower1", true)
	sim.order_siege([5], "gate", true)
	sim.order_siege([0], "wall:-20", true)
	sim.order_siege([1], "wall:18", true)
	sim.order_move([2], Vector2(0, -2), false, false, PI, -1, {}, true)
	sim.order_move([3], EOKBattleSim.PLAZA + Vector2(-6, 0), true, false, PI, -1, {}, true)
	sim.order_move([4], EOKBattleSim.PLAZA + Vector2(6, 0), true, false, PI, -1, {}, true)
	selected = [5, 6]
	cam_focus = Vector3(0, 0, -14)
	cam_size = 104.0
	cam_pitch = 0.63

## P0.8.3 staged verification: real player orders only, defender AI on.
## Ladder single-file + parapet defence, bolt vs ram, wall impact dust,
## selection outlines near/far, touch facing arrow, wall thickness;
## then the same battle is played out to a result (self-play check).
var p083_wall_hit := Vector3.ZERO
var p083_max_wall := 0

func _setup_p083shots() -> void:
	_apply_terrain("siege", 777)
	sim.deploy_place(5, Vector2(-6, 6))
	sim.deploy_place(6, Vector2(24, 34))
	sim.deploy_place(0, Vector2(-20, 14))
	sim.deploy_place(1, Vector2(18, 14))
	sim.start_battle()
	sim.order_siege([6], "tower1", true)
	sim.order_siege([5], "gate", true)
	sim.order_siege([0], "wall:-20", true)
	sim.order_siege([1], "wall:18", true)
	sim.order_move([2], Vector2(0, -2), false, false, PI, -1, {}, true)
	selected = [0]
	cam_focus = Vector3(-20, 0, -22)
	cam_size = 40.0
	cam_pitch = 0.58

func _p083_tick() -> void:
	ai.update(tick_dt)
	sim.tick(tick_dt)
	for ev in sim.events:
		if ev.kind == "wall_dust":
			p083_wall_hit = ev.pos
	sim.events.clear()
	var onw = 0
	for sq in sim.squads:
		if sq.faction == 0:
			for id in sq.soldier_ids:
				var sd = sim.soldiers[id]
				if sd.alive and sd.elev > 5.0:
					onw += 1
	p083_max_wall = maxi(p083_max_wall, onw)

func _p083_render() -> void:
	_update_camera(0.016)
	renderer.cam_size_ref = cam_size
	renderer.update(1.0, Vector2(sin(cam_yaw), cos(cam_yaw)),
		selected, drag_preview, 0.016)

func _setup_perf() -> void:
	speed = 2.0
	for sq in sim.squads:
		if sq.faction == 0:
			var target: int = 5 + (int(sq.id) % 5)
			sim.order_attack([sq.id], target, true, false)
	cam_size = 80.0

# ---------------------------------------------------------------- loop
func _process(delta: float) -> void:
	if sim == null:
		return
	mode_time += delta
	touch_clock += delta
	for act in gestures.poll(touch_clock):
		_on_gesture(act)
	_handle_camera_keys(delta)
	var effective = 0.0 if (paused or menu_open or sim.phase == "deploy"
		or sim.battle_over or hud.select_open) else speed
	accumulator += delta * effective
	var ticks = 0
	var t0 = Time.get_ticks_usec()
	while accumulator >= tick_dt and ticks < 16:
		ai.update(tick_dt)
		sim.tick(tick_dt)
		accumulator -= tick_dt
		ticks += 1
	if ticks == 16:
		accumulator = 0.0
	if ticks > 0:
		var ms = float(Time.get_ticks_usec() - t0) / 1000.0 / float(ticks)
		sim_ms_ema = ms if sim_ms_ema == 0.0 else lerpf(sim_ms_ema, ms, 0.08)
	for ev in sim.events:
		renderer.spawn_fx(ev.pos, ev.kind)
		if ev.kind == "impact" and shake_enabled:
			var d = Vector2(ev.pos.x, ev.pos.z).distance_to(
				Vector2(cam_focus.x, cam_focus.z))
			if d < 55.0:
				shake_t = maxf(shake_t, 0.28 * (1.0 - d / 70.0))
	sim.events.clear()
	_update_camera(delta)
	var alpha = clampf(accumulator / tick_dt, 0.0, 1.0) if effective > 0.0 else 1.0
	var cam_forward = Vector2(sin(cam_yaw), cos(cam_yaw))
	renderer.update(alpha, cam_forward, selected, drag_preview, delta)
	renderer.cam_size_ref = cam_size
	audio.update(sim, Vector2(cam_focus.x, cam_focus.z),
		paused or menu_open or sim.phase == "deploy" or hud.select_open, delta)
	var draw_calls = int(RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	hud.minimap.cam_focus = Vector2(cam_focus.x, cam_focus.z)
	hud.refresh(selected, paused, speed, Engine.get_frames_per_second(),
		sim_ms_ema, draw_calls, group_mode, delta)
	if mode == "shots":
		_shots_step(delta)
	elif mode == "p05shot" and mode_time > 1.2:
		# burst of melee fx so sparks/dust are visible in the still
		for sq in sim.squads:
			if sq.fighting_count >= 3:
				for k in 14:
					var c: Vector2 = sq.center + Vector2(
						randf_range(-7, 7), randf_range(-4, 4))
					renderer.spawn_fx(Vector3(c.x,
						EOKTerrain.height(c.x, c.y) + 1.25, c.y),
						"spark" if k % 2 == 0 else "dust")
		renderer.update(1.0, Vector2(sin(cam_yaw), cos(cam_yaw)),
			selected, drag_preview, 0.016)
		_capture("res://docs/screenshots/p0_10_p05_melee.png")
		mode = "done"
		cam_size = 104.0
		cam_focus = Vector3(0, 0, 0)
		_update_camera(0.016)
		renderer.update(1.0, Vector2(sin(cam_yaw), cos(cam_yaw)),
			selected, drag_preview, 0.016)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		_capture("res://docs/screenshots/p0_11_p05_far.png")
		await get_tree().create_timer(0.5).timeout
		get_tree().quit(0)
	elif mode == "p071shot" and mode_time > 1.2:
		mode = "done"
		for k in 18:
			var c: Vector2 = sim.squads[7].center + Vector2(
				randf_range(-8, 8), randf_range(-4, 4))
			renderer.spawn_fx(Vector3(c.x,
				EOKTerrain.height(c.x, c.y) + 0.9, c.y),
				"impact" if k % 3 == 0 else ("spark" if k % 2 == 0 else "dust"))
		renderer.update(1.0, Vector2(sin(cam_yaw), cos(cam_yaw)),
			selected, drag_preview, 0.016)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_21_p071_pursuit.png")
		await get_tree().create_timer(0.5).timeout
		get_tree().quit(0)
	elif mode == "p082shots" and mode_time > 1.2:
		mode = "done"
		for i in 20 * 34:
			ai.update(tick_dt)
			sim.tick(tick_dt)
		renderer.update(1.0, Vector2(sin(cam_yaw), cos(cam_yaw)), selected, drag_preview, 0.016)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_30_p082_assault.png")
		var guard82 = 0
		while not sim.battle_over and sim.time < 150.0 and guard82 < 20 * 180:
			ai.update(tick_dt)
			sim.tick(tick_dt)
			guard82 += 1
			if guard82 % 300 == 0:
				for sid in [0, 1]:
					if sim.squads[sid].alive > 0 and not sim.squads[sid].routed and sim.squads[sid].on_wall:
						sim.order_move([sid], EOKBattleSim.PLAZA, true, false, -999.0, -1, {}, true)
		selected = [0, 3]
		cam_focus = Vector3(0, 0, -44)
		cam_size = 84.0
		_update_camera(0.016)
		renderer.update(1.0, Vector2(sin(cam_yaw), cos(cam_yaw)), selected, drag_preview, 0.016)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_31_p082_plaza.png")
		_apply_terrain("defend", 777)
		sim.deploy_place(9, Vector2(-14, EOKBattleSim.WALL_Z))
		sim.deploy_place(7, Vector2(20, EOKBattleSim.WALL_Z))
		sim.deploy_place(8, Vector2(0, -41))
		sim.start_battle()
		for i in 20 * 40:
			ai.update(tick_dt)
			sim.tick(tick_dt)
		selected = [9]
		cam_focus = Vector3(0, 0, -24)
		cam_size = 96.0
		_update_camera(0.016)
		renderer.update(1.0, Vector2(sin(cam_yaw), cos(cam_yaw)), selected, drag_preview, 0.016)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_32_p082_defend.png")
		await get_tree().create_timer(0.5).timeout
		get_tree().quit(0)
	elif mode == "p083shots" and mode_time > 1.2:
		mode = "done"
		# A: ladders up, men single-file, defenders at the parapet
		var guard83 = 0
		while guard83 < int(70.0 / tick_dt):
			_p083_tick()
			guard83 += 1
			var climber_high = false
			for id in sim.squads[0].soldier_ids:
				var sd83 = sim.soldiers[id]
				if sd83.alive and sd83.climb_t > 0.0 and sd83.elev > 4.2:
					climber_high = true
			if sim.squads[0].climbing and climber_high and sim.time > 26.0:
				break
		for i in int(2.5 / tick_dt):
			_p083_tick()
		selected = [0]
		cam_focus = Vector3(-20, 0, -26)
		cam_size = 29.0
		cam_pitch = 0.52
		_p083_render()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_33_p083_ladders.png")
		print("P083 ladder t=%.0f sword=%d spear=%d max_wall=%d push=%d" % [
			sim.time, sim.squads[0].alive, sim.squads[1].alive,
			p083_max_wall, sim.stats.push_offs])
		# B: bolt in flight toward the ram / striking it
		guard83 = 0
		var bolt_near = false
		while guard83 < int(60.0 / tick_dt) and not bolt_near:
			_p083_tick()
			guard83 += 1
			for b in sim.bolts:
				var bd83 = Vector2(b.pos.x, b.pos.z).distance_to(sim.squads[5].center)
				if bd83 > 9.0 and bd83 < 24.0:
					bolt_near = true
		selected = [5]
		cam_focus = Vector3(sim.squads[5].center.x + 6.0, 0,
			sim.squads[5].center.y - 6.0)
		cam_size = 52.0
		for k in 6:
			_p083_render()  # trail streaks accumulate, bolt frozen mid-flight
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_34_p083_bolt_ram.png")
		print("P083 bolt t=%.0f fired=%d hits=%d ram_hp=%.0f/%.0f" % [
			sim.time, sim.stats.bolt_fired, sim.stats.bolt_hits,
			sim.squads[5].engine_hp, sim.squads[5].engine_max])
		# C: stone impact dust on masonry (real impact point, fresh burst)
		guard83 = 0
		while p083_wall_hit == Vector3.ZERO and guard83 < int(60.0 / tick_dt):
			_p083_tick()
			guard83 += 1
		selected = [6]
		cam_focus = Vector3(p083_wall_hit.x, 0, p083_wall_hit.z + 3.0)
		cam_size = 40.0
		renderer.spawn_fx(p083_wall_hit, "wall_dust")
		renderer.spawn_fx(p083_wall_hit, "rock")
		renderer.spawn_fx(p083_wall_hit, "dust")
		for k in 4:
			_p083_render()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_35_p083_wall_impact.png")
		print("P083 wallhit t=%.0f wall_hits=%d gate_hits=%d at %s" % [
			sim.time, sim.stats.wall_hits, sim.stats.gate_hits,
			str(p083_wall_hit)])
		# D/E: selection gold outline + red attack target, near and far
		selected = [0, 1]
		sim.order_attack([0], 8, true, false)
		cam_focus = Vector3(sim.squads[0].center.x, 0, sim.squads[0].center.y)
		cam_size = 34.0
		_p083_render()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_36_p083_selection_near.png")
		cam_focus = Vector3(0, 0, -12)
		cam_size = 98.0
		_p083_render()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_37_p083_selection_far.png")
		# F: touch destination facing arrow preview
		selected = [0]
		drag_preview = _make_arrow_preview(Vector2(-8, 0), Vector2(-8, -19))
		cam_focus = Vector3(-8, 0, -6)
		cam_size = 46.0
		_p083_render()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_38_p083_touch_facing.png")
		drag_preview = {}
		# G: thick wall closeup: curtain depth, walk, parapet, buttress
		selected = []
		cam_focus = Vector3(14, 0, -25)
		cam_size = 32.0
		cam_pitch = 0.52
		_p083_render()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_39_p083_wall_thickness.png")
		# self-play the same siege out with player orders
		sim.order_siege([0], "wall:-20", true)
		var cav_sent = false
		guard83 = 0
		while not sim.battle_over and sim.time < 260.0 \
				and guard83 < int(300.0 / tick_dt):
			_p083_tick()
			guard83 += 1
			if sim.gate_broken and not cav_sent:
				cav_sent = true
				sim.order_move([3], EOKBattleSim.PLAZA + Vector2(-6, 0),
					true, false, PI, -1, {}, true)
				sim.order_move([4], EOKBattleSim.PLAZA + Vector2(6, 0),
					true, false, PI, -1, {}, true)
				print("P083 gate broken t=%.0f ram_hp=%.0f, cavalry in" % [
					sim.time, sim.squads[5].engine_hp])
			if guard83 % int(20.0 / tick_dt) == 0:
				for sid in [0, 1]:
					if sim.squads[sid].alive > 0 and sim.squads[sid].on_wall \
							and not sim.squads[sid].climbing:
						sim.order_move([sid], EOKBattleSim.PLAZA, true,
							false, -999.0, -1, {}, true)
		print("P083 SELFPLAY t=%.0f over=%s winner=%d result=%s max_wall=%d gate=%s capture=%.0f ram_hp=%.0f sword=%d spear=%d" % [
			sim.time, str(sim.battle_over), sim.winner, sim.siege_result,
			p083_max_wall, str(sim.gate_broken), sim.capture,
			sim.squads[5].engine_hp, sim.squads[0].alive,
			sim.squads[1].alive])
		await get_tree().create_timer(0.5).timeout
		get_tree().quit(0)
	elif mode == "p081shots" and mode_time > 1.2:
		mode = "done"
		renderer.cam_size_ref = cam_size
		renderer.update(1.0, Vector2(sin(cam_yaw), cos(cam_yaw)),
			selected, drag_preview, 0.016)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_27_p081_wall_deploy.png")
		# battle: orcs assault, spear files up the gatehouse stair
		sim.start_battle()
		sim._snap_squad(sim.squads[8], Vector2(-13, -47), 0.0)
		sim.order_move([8], Vector2(-16, EOKBattleSim.WALL_Z), true, false)
		var guard = 0
		while not sim.squads[8].stairing and guard < 20 * 40:
			ai.update(tick_dt)
			sim.tick(tick_dt)
			guard += 1
		for i in 20 * 3:
			sim.tick(tick_dt)
		selected = [8]
		cam_focus = Vector3(-11, 0, -34)
		cam_size = 46.0
		_update_camera(0.016)
		renderer.cam_size_ref = cam_size
		renderer.update(1.0, Vector2(sin(cam_yaw), cos(cam_yaw)),
			selected, drag_preview, 0.016)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_26_p081_stairs.png")
		# defence far view: orc ram/catapult/ladders against the wall
		for i in 20 * 14:
			ai.update(tick_dt)
			sim.tick(tick_dt)
		selected = [9]
		cam_focus = Vector3(0, 0, -18)
		cam_size = 112.0
		_update_camera(0.016)
		renderer.cam_size_ref = cam_size
		renderer.update(1.0, Vector2(sin(cam_yaw), cos(cam_yaw)),
			selected, drag_preview, 0.016)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_28_p081_defend_far.png")
		# ram close-up at the gate: roof pitch, wheels, log, crew stations
		var ram81 = sim.squads[5]
		sim._snap_squad(ram81, Vector2(0, EOKBattleSim.WALL_Z + 7.5), PI)
		sim.order_siege([5], "gate", true)
		for i in 20 * 4:
			sim.tick(tick_dt)
		selected = [5]
		cam_yaw = PI - 0.65  # three-quarter view: wheels + log read
		cam_focus = Vector3(0, 0, -19)
		cam_size = 34.0
		_update_camera(0.016)
		renderer.cam_size_ref = cam_size
		renderer.update(1.0, Vector2(sin(cam_yaw), cos(cam_yaw)),
			selected, drag_preview, 0.016)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_29_p081_ram_closeup.png")
		await get_tree().create_timer(0.5).timeout
		get_tree().quit(0)
	elif mode == "p08shots" and mode_time > 1.2:
		mode = "done"
		renderer.cam_size_ref = cam_size
		renderer.update(1.0, Vector2(sin(cam_yaw), cos(cam_yaw)),
			selected, drag_preview, 0.016)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_22_p08_siege_far.png")
		# ram hammering the gate, splinters flying
		var ram = sim.squads[5]
		sim._snap_squad(ram, Vector2(0, EOKBattleSim.WALL_Z + 5.4), PI)
		sim.order_siege([5], "gate", true)
		sim.gate_hp = sim.gate_max * 0.55
		for i in 20 * 3:
			ai.update(tick_dt)
			sim.tick(tick_dt)
		for k in 16:
			renderer.spawn_fx(Vector3(randf_range(-4, 4),
				EOKTerrain.height(0, EOKBattleSim.WALL_Z) + randf_range(1.0, 3.4),
				EOKBattleSim.WALL_Z + 2.2), "splinter" if k % 2 == 0 else "dust")
		cam_focus = Vector3(0, 0, -23)
		cam_size = 50.0
		_update_camera(0.016)
		renderer.cam_size_ref = cam_size
		renderer.update(1.0, Vector2(sin(cam_yaw), cos(cam_yaw)),
			selected, drag_preview, 0.016)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_23_p08_ram_gate.png")
		# catapult stone mid-flight at the east tower
		var cat = sim.squads[6]
		sim._snap_squad(cat, Vector2(20, 8), PI)
		cat.engine_cd = 0.05
		sim.order_siege([6], "tower1", true)
		for i in 20 * 2:
			sim.tick(tick_dt)
		cam_focus = Vector3(24, 0, -10)
		cam_size = 76.0
		_update_camera(0.016)
		renderer.cam_size_ref = cam_size
		renderer.update(1.0, Vector2(sin(cam_yaw), cos(cam_yaw)),
			selected, drag_preview, 0.016)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_24_p08_catapult.png")
		# ladders on the wall, men climbing / fighting on top
		for i in 20 * 16:
			ai.update(tick_dt)
			sim.tick(tick_dt)
		selected = [0, 1]
		cam_focus = Vector3(-2, 0, -25)
		cam_size = 62.0
		_update_camera(0.016)
		renderer.cam_size_ref = cam_size
		renderer.update(1.0, Vector2(sin(cam_yaw), cos(cam_yaw)),
			selected, drag_preview, 0.016)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_25_p08_ladders.png")
		await get_tree().create_timer(0.5).timeout
		get_tree().quit(0)
	elif mode == "p06shot" and mode_time > 1.2:
		for sq in sim.squads:
			if sq.fighting_count >= 3:
				for k in 16:
					var c: Vector2 = sq.center + Vector2(
						randf_range(-7, 7), randf_range(-4, 4))
					renderer.spawn_fx(Vector3(c.x,
						EOKTerrain.height(c.x, c.y) + 0.8, c.y),
						"impact" if k % 3 == 0 else ("spark" if k % 2 == 0 else "dust"))
		renderer.update(1.0, Vector2(sin(cam_yaw), cos(cam_yaw)),
			selected, drag_preview, 0.016)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		_capture("res://docs/screenshots/p0_12_p06_charge.png")
		mode = "done"
		cam_size = 104.0
		cam_focus = Vector3(0, 0, 0)
		_update_camera(0.016)
		renderer.update(1.0, Vector2(sin(cam_yaw), cos(cam_yaw)),
			selected, drag_preview, 0.016)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		_capture("res://docs/screenshots/p0_13_p06_far.png")
		await get_tree().create_timer(0.5).timeout
		get_tree().quit(0)
	elif mode == "p061shot" and mode_time > 1.2:
		mode = "done"
		renderer.cam_size_ref = cam_size
		renderer.update(1.0, Vector2(sin(cam_yaw), cos(cam_yaw)),
			selected, drag_preview, 0.016)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_14_p061_brackets_deploy.png")
		sim.start_battle()
		sim.order_attack([0], 5, true, false)
		sim.order_move([1], Vector2(20, -6), true, false)
		selected = [0, 1]
		cam_focus = Vector3(0, 0, 2)
		cam_size = 74.0
		_update_camera(0.016)
		renderer.cam_size_ref = cam_size
		renderer.update(1.0, Vector2(sin(cam_yaw), cos(cam_yaw)),
			selected, drag_preview, 0.016)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		await _capture("res://docs/screenshots/p0_15_p061_brackets_orders.png")
		await get_tree().create_timer(0.5).timeout
		get_tree().quit(0)
	elif mode == "bannershot" and mode_time > 1.2:
		_capture("res://docs/screenshots/p0_09_banner_melee.png")
		mode = "done"
		await get_tree().create_timer(0.5).timeout
		get_tree().quit(0)
	elif mode == "perf":
		_perf_step(delta, draw_calls)
	elif mode == "p07shots":
		_p07_step()

func _update_camera(_delta: float) -> void:
	cam_pitch = clampf(cam_pitch, 0.49, 1.05)  # range ~28-60 degrees
	cam_size = clampf(cam_size, 9.0, 110.0)
	cam_focus.x = clampf(cam_focus.x, -85.0, 85.0)
	cam_focus.z = clampf(cam_focus.z, -85.0, 85.0)
	cam_focus.y = EOKTerrain.height(cam_focus.x, cam_focus.z)
	var fwd = Vector3(sin(cam_yaw) * cos(cam_pitch), -sin(cam_pitch),
		cos(cam_yaw) * cos(cam_pitch))
	camera.size = cam_size
	var focus = cam_focus
	if shake_t > 0.001:
		shake_t = maxf(0.0, shake_t - _delta)
		var amp = shake_t * 1.15
		focus += Vector3(randf_range(-amp, amp), randf_range(-amp, amp) * 0.5,
			randf_range(-amp, amp))
	camera.global_position = focus - fwd * 180.0
	camera.look_at(focus, Vector3.UP)

func _handle_camera_keys(delta: float) -> void:
	if mode != "play" or hud.select_open:
		return
	var pan = Vector2.ZERO
	if Input.is_key_pressed(KEY_W): pan.y += 1.0
	if Input.is_key_pressed(KEY_S): pan.y -= 1.0
	if Input.is_key_pressed(KEY_A): pan.x -= 1.0
	if Input.is_key_pressed(KEY_D): pan.x += 1.0
	if pan != Vector2.ZERO:
		# P0.7.1 screen-relative WASD (old right vector was mirrored)
		var move = EOKTouchGestures.camera_key_move(cam_yaw, pan).normalized() \
			* cam_size * 0.55 * delta
		cam_focus.x += move.x
		cam_focus.z += move.y
	if Input.is_key_pressed(KEY_Q): cam_yaw += 1.5 * delta
	if Input.is_key_pressed(KEY_E): cam_yaw -= 1.5 * delta
	if Input.is_key_pressed(KEY_Z): cam_pitch += 0.9 * delta
	if Input.is_key_pressed(KEY_X): cam_pitch -= 0.9 * delta

# ---------------------------------------------------------------- picking
func _ground_point(screen: Vector2) -> Vector2:
	var origin = camera.project_ray_origin(screen)
	var dir = camera.project_ray_normal(screen)
	# P0.8.1: clicking the wall walk returns the wall-top point, so
	# deploy/move orders can target the wall itself.
	if sim != null and sim.siege and absf(dir.y) > 0.0001:
		var wy = EOKTerrain.height(0, EOKBattleSim.WALL_Z) + EOKBattleSim.WALL_H
		var wt = (wy - origin.y) / dir.y
		if wt > 0.0:
			var wp = origin + dir * wt
			if absf(wp.z - EOKBattleSim.WALL_Z) < 3.2 and absf(wp.x) < 72.0:
				return Vector2(wp.x, EOKBattleSim.WALL_Z)
	var t = 0.0
	var p = origin
	for i in 24:
		var target_y = EOKTerrain.height(p.x, p.z)
		if absf(dir.y) < 0.0001:
			break
		t = (target_y - origin.y) / dir.y
		p = origin + dir * t
	return Vector2(clampf(p.x, -88, 88), clampf(p.z, -88, 88))

## P0.8.3 footprint pick: the tap must land on the formation rectangle
## (the old 9m circular radius swallowed ground taps near a squad and
## re-selected it instead of moving). Small centre fallback for cavalry.
func _pick_squad(ground: Vector2, faction: int) -> int:
	var best = -1
	var best_score = 1e9
	for sq in sim.squads:
		if sq.faction != faction or sq.alive <= 0:
			continue
		var rel = ground - sq.center
		var score: float
		if sq.engine != "":
			var fwd_e = Vector2(sin(sq.facing), cos(sq.facing))
			var rgt_e = EOKBattleSim.right_of(sq.facing)
			score = maxf(absf(rel.dot(rgt_e)) / 4.6, absf(rel.dot(fwd_e)) / 5.6)
		else:
			var fwd = Vector2(sin(sq.facing), cos(sq.facing))
			var rgt = EOKBattleSim.right_of(sq.facing)
			var half_w = sim.squad_width(sq) * 0.5 + 1.3
			var rows = int(ceil(float(maxi(1, sq.alive)) / float(maxi(1, sq.cols))))
			var half_d = float(rows) * sq.spacing * 0.5 + 1.3
			score = maxf(absf(rel.dot(rgt)) / half_w, absf(rel.dot(fwd)) / half_d)
			if rel.length() < 2.4:
				score = minf(score, 0.5)
		if score < 1.0 and score < best_score:
			best_score = score
			best = sq.id
	return best

## P0.4 war-banner tap target: banner sits above the captain (or squad
## centre); screen-space disc is finger-sized at any zoom.
func _banner_world(sq) -> Vector3:
	var base: Vector2 = sq.center
	for id in sq.soldier_ids:
		if sim.soldiers[id].captain and sim.soldiers[id].alive:
			base = sim.soldiers[id].pos
			break
	var bscale = clampf(cam_size / 42.0, 0.9, 2.2)
	return Vector3(base.x, EOKTerrain.height(base.x, base.y) + sq.elev + 3.05 * bscale, base.y)

func _pick_banner(screen: Vector2, faction: int, radius_px: float) -> int:
	var best = -1
	var best_d = radius_px
	for sq in sim.squads:
		if sq.faction != faction or sq.alive <= 0 or sq.routed:
			continue
		var sp = camera.unproject_position(_banner_world(sq))
		if EOKTouchGestures.banner_hit(screen, sp, radius_px) \
				and screen.distance_to(sp) < best_d:
			best_d = screen.distance_to(sp)
			best = sq.id
	return best

# ---------------------------------------------------------------- input
func _unhandled_input(event: InputEvent) -> void:
	if mode != "play" or hud.select_open:
		return
	audio.unlock()  # first touch/click unlocks web audio (iPad)
	if event is InputEventScreenTouch:
		var st = event as InputEventScreenTouch
		var acts = gestures.press(st.index, st.position, touch_clock) if st.pressed \
			else gestures.release(st.index, st.position, touch_clock)
		for act in acts:
			_on_gesture(act)
		return
	if event is InputEventScreenDrag:
		var sd = event as InputEventScreenDrag
		for act in gestures.drag(sd.index, sd.position, touch_clock):
			_on_gesture(act)
		return
	if event is InputEventMouseButton:
		var mb = event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed: cam_size *= 0.88
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed: cam_size *= 1.14
			MOUSE_BUTTON_MIDDLE:
				mmb_down = mb.pressed
			MOUSE_BUTTON_LEFT:
				if mb.pressed:
					lmb_down = true
					lmb_dragging = false
					lmb_start = mb.position
				else:
					_lmb_release(mb)
					lmb_down = false
			MOUSE_BUTTON_RIGHT:
				if mb.pressed:
					rmb_down = true
					rmb_dragging = false
					rmb_start = mb.position
					rmb_start_ground = _ground_point(mb.position)
				else:
					_rmb_release(mb)
					rmb_down = false
	elif event is InputEventMouseMotion:
		var mm = event as InputEventMouseMotion
		if mmb_down:
			_pan_camera(mm.relative)
		if lmb_down and mm.position.distance_to(lmb_start) > 8.0:
			lmb_dragging = true
			var rect = Rect2(lmb_start, mm.position - lmb_start).abs()
			hud.set_box_rect(rect, true)
		if rmb_down and not selected.is_empty():
			var ground = _ground_point(mm.position)
			if ground.distance_to(rmb_start_ground) > 2.6:
				rmb_dragging = true
				drag_preview = _make_drag_preview(rmb_start_ground, ground)
	elif event is InputEventKey and event.pressed and not event.echo:
		_handle_key(event as InputEventKey)

func _lmb_release(mb: InputEventMouseButton) -> void:
	hud.set_box_rect(Rect2(), false)
	var append = Input.is_key_pressed(KEY_SHIFT)
	if lmb_dragging and Input.is_key_pressed(KEY_ALT) and not selected.is_empty() \
			and sim.phase == "battle":
		var delta_g = _ground_point(mb.position) - _ground_point(lmb_start)
		var cent3 = Vector2.ZERO
		for sid in selected:
			cent3 += sim.squads[sid].center
		cent3 /= float(selected.size())
		var offs3 = {}
		for sid in selected:
			offs3[sid] = sim.squads[sid].center - cent3
		sim.order_move(selected, cent3 + delta_g, _selected_run(), false,
			-999.0, -1, offs3, true)
		hud.set_box_rect(Rect2(), false)
		lmb_dragging = false
		return
	if lmb_dragging:
		var rect = Rect2(lmb_start, mb.position - lmb_start).abs()
		var found: Array = []
		for sq in sim.squads:
			if sq.faction != 0 or sq.alive <= 0:
				continue
			var sp = camera.unproject_position(Vector3(sq.center.x,
				EOKTerrain.height(sq.center.x, sq.center.y) + 1.0, sq.center.y))
			if rect.has_point(sp):
				found.append(sq.id)
		if append:
			for id in found:
				if id not in selected:
					selected.append(id)
		else:
			selected = found
		lmb_dragging = false
		return
	var ground = _ground_point(mb.position)
	var picked = _pick_banner(mb.position, 0, 44.0)
	if picked < 0:
		picked = _pick_squad(ground, 0)
	if mb.double_click and picked >= 0:
		var c: Vector2 = sim.squads[picked].center
		cam_focus = Vector3(c.x, 0, c.y)
		cam_size = minf(cam_size, 34.0)
	if picked >= 0:
		hud.show_inspect(picked)
		if append:
			if picked in selected:
				selected.erase(picked)
			else:
				selected.append(picked)
		else:
			selected = [picked]
	elif sim.phase == "deploy" and not selected.is_empty() and not append:
		var enemy_d2 = _pick_banner(mb.position, 1, 44.0)
		if enemy_d2 < 0:
			enemy_d2 = _pick_squad(ground, 1)
		if enemy_d2 >= 0:
			hud.show_inspect(enemy_d2)
		else:
			_deploy_place_selected(ground)
	elif not append:
		# clicking an enemy banner shows its info; empty ground closes
		var enemy_pick = _pick_banner(mb.position, 1, 44.0)
		if enemy_pick < 0:
			enemy_pick = _pick_squad(ground, 1)
		if enemy_pick >= 0:
			hud.show_inspect(enemy_pick)
		else:
			selected = []
			hud.show_inspect(-1)

func _make_drag_preview(a: Vector2, b: Vector2) -> Dictionary:
	var drag_dir = (b - a).normalized()
	var fwd = Vector2(-drag_dir.y, drag_dir.x)
	var mid = (a + b) * 0.5
	var centroid = Vector2.ZERO
	for sid in selected:
		centroid += sim.squads[sid].center
	centroid /= float(maxi(1, selected.size()))
	if fwd.dot(mid - centroid) < 0.0:
		fwd = -fwd
		drag_dir = -drag_dir
	var facing = atan2(fwd.x, fwd.y)
	var first = sim.squads[selected[0]]
	var cols = clampi(int(round(a.distance_to(b) / first.spacing)) + 1, 2, maxi(2, first.alive))
	var slots_local = EOKFormation.slots(first.formation, first.alive, cols, first.spacing)
	var world_slots: Array = []
	var rgt = EOKBattleSim.right_of(facing)
	for local in slots_local:
		world_slots.append(mid + rgt * local.x + fwd * local.y)
	return {"a": a, "b": b, "facing_vec": fwd, "facing": facing, "cols": cols,
		"mid": mid, "slots": world_slots}


## P0.8.3 destination-arrow preview: anchor = destination centre,
## drag direction = facing, drag length = width/depth via cols.
func _make_arrow_preview(a: Vector2, b: Vector2) -> Dictionary:
	var first = sim.squads[selected[0]]
	var pv = EOKTouchGestures.form_preview(a, b, first.spacing, first.alive)
	var facing: float = pv.facing
	var cols: int = pv.cols
	var fwd: Vector2 = pv.facing_vec
	var rgt = EOKBattleSim.right_of(facing)
	var half_w = float(cols) * first.spacing * 0.5
	var slots_local = EOKFormation.slots(first.formation, first.alive, cols,
		first.spacing)
	var world_slots: Array = []
	for local in slots_local:
		world_slots.append(a + rgt * local.x + fwd * local.y)
	return {"a": a - rgt * half_w, "b": a + rgt * half_w,
		"facing_vec": fwd, "facing": facing, "cols": cols,
		"mid": a, "slots": world_slots}

## P0.8: clicking gate / tower / wall with squads selected issues the
## siege order each squad can perform (ram rams, catapult bombards,
## foot ladders, cavalry refused until the gate falls).
func _pick_structure(ground: Vector2) -> String:
	if not sim.siege or sim.attacker_faction != 0:
		return ""  # defender clicks wall/ground = move via stairs
	if absf(ground.x) < 8.5 and absf(ground.y - EOKBattleSim.WALL_Z) < 8.0:
		return "gate"
	for i in sim.towers.size():
		if ground.distance_to(Vector2(float(sim.towers[i].x), EOKBattleSim.WALL_Z)) < 8.0:
			return "tower%d" % i
	if absf(ground.y - EOKBattleSim.WALL_Z) < 9.0 and absf(ground.x) < 74.0:
		return "wall:%d" % int(ground.x)
	return ""

func _order_siege_selected(target: String) -> void:
	if selected.is_empty():
		return
	var acted = sim.order_siege(selected, target, true)
	if target == "gate":
		hud.show_hint("撞击城门！冲车撞门，步兵砍门" if acted else "骑兵不能攻门，等破门后入城")
	elif target.begins_with("tower"):
		hud.show_hint("攻击箭塔！投石车抛射，步兵云梯攻塔" if acted else "骑兵不能爬墙，等破门")
	else:
		hud.show_hint("云梯攀墙！步兵架梯，投石车砸墙" if acted else "骑兵不能爬墙，等破门后入城")

## Attacking wall-top / inside defenders with the gate shut sends foot
## up ladders instead of milling at the wall base.
func _order_attack_smart(enemy: int, queue: bool) -> void:
	if sim.siege and sim.attacker_faction == 0 and not sim.gate_broken:
		var tgt = sim.squads[enemy]
		if tgt.on_wall or tgt.center.y < EOKBattleSim.WALL_Z - 2.0:
			var foot: Array = []
			var rest: Array = []
			for id in selected:
				var sq = sim.squads[id]
				if sq.engine == "" and not sq.mounted:
					foot.append(id)
				else:
					rest.append(id)
			if not foot.is_empty():
				sim.order_siege(foot, "wall:%d" % int(clampf(tgt.center.x, -56.0, 56.0)), true)
				hud.show_hint("云梯攀墙！先登上城墙再接战")
			if not rest.is_empty():
				sim.order_attack(rest, enemy, _selected_run(), queue, true)
			hud.show_inspect(enemy)
			return
	sim.order_attack(selected, enemy, _selected_run(), queue, true)
	hud.show_inspect(enemy)

func _rmb_release(mb: InputEventMouseButton) -> void:
	if sim.phase == "deploy":
		if selected.is_empty():
			drag_preview = {}
			return
		if rmb_dragging and not drag_preview.is_empty():
			_deploy_place_selected(drag_preview.mid, drag_preview.facing,
				drag_preview.cols)
			drag_preview = {}
			rmb_dragging = false
		else:
			_deploy_place_selected(_ground_point(mb.position))
		return
	if selected.is_empty():
		drag_preview = {}
		return
	var queue = Input.is_key_pressed(KEY_SHIFT)
	var now = Time.get_ticks_msec()
	if rmb_dragging and not drag_preview.is_empty():
		# formation drag: width + facing from the drag line
		var mid: Vector2 = drag_preview.mid
		var facing: float = drag_preview.facing
		var cols: int = drag_preview.cols
		var rgt = EOKBattleSim.right_of(facing)
		var width = float(cols) * float(sim.squads[selected[0]].spacing)
		for i in selected.size():
			var offset = rgt * (float(i) - float(selected.size() - 1) * 0.5) * (width + 3.0)
			sim.order_move([selected[i]], mid + offset, _selected_run(), queue, facing, cols, {}, true)
		drag_preview = {}
		rmb_dragging = false
		return
	drag_preview = {}
	var ground = _ground_point(mb.position)
	var enemy = _pick_banner(mb.position, 1, 48.0)
	if enemy < 0:
		enemy = _pick_squad(ground, 1)
	if enemy >= 0:
		_order_attack_smart(enemy, queue)
		return
	var structure = _pick_structure(ground)
	if structure != "":
		_order_siege_selected(structure)
		return
	if now - last_rmb_click_msec < 380:
		_toggle_run()
		last_rmb_click_msec = 0
		return
	last_rmb_click_msec = now
	# move: preserve relative offsets (group) or form a line abreast
	var offsets = {}
	if group_mode or selected.size() == 1:
		var centroid = Vector2.ZERO
		for sid in selected:
			centroid += sim.squads[sid].center
		centroid /= float(selected.size())
		for sid in selected:
			offsets[sid] = sim.squads[sid].center - centroid
	else:
		var fwd = Vector2(sin(cam_yaw), cos(cam_yaw))
		var rgt = Vector2(fwd.y, -fwd.x)
		for i in selected.size():
			offsets[selected[i]] = rgt * (float(i) - float(selected.size() - 1) * 0.5) * 19.0
	sim.order_move(selected, ground, _selected_run(), queue, -999.0, -1, offsets, true)

func _selected_run() -> bool:
	for sid in selected:
		if bool(sim.squads[sid].order.get("run", false)):
			return true
	return false

func _toggle_run() -> void:
	var target = not _selected_run()
	sim.set_run(selected, target)



# ---------------------------------------------------------------- deployment
var deploy_drag_offsets: Dictionary = {}
var deploy_grab_offset: Vector2 = Vector2.ZERO
var deploy_dragging: bool = false

func _deploy_place_selected(ground: Vector2, facing: float = -999.0,
		cols: int = -1) -> void:
	if selected.is_empty():
		return
	var centroid = Vector2.ZERO
	for sid in selected:
		centroid += sim.squads[sid].center
	centroid /= float(selected.size())
	for sid in selected:
		var offset: Vector2 = sim.squads[sid].center - centroid
		var r = sim.deploy_place(sid, ground + offset, facing, cols)
		if not r.ok:
			hud.show_deploy_hint("⚠ " + str(r.reason))
		elif r.clamped:
			hud.show_deploy_hint("⚠ 超出部署区，已钳制到边界内")
		elif r.adjusted:
			hud.show_deploy_hint("该位置与友军重叠，已自动错开")
		else:
			hud.show_deploy_hint("已部署 %s — 点「开始战斗」开战" % sim.squads[sid].name)

func _on_deploy_action(action: String) -> void:
	match action:
		"start":
			sim.start_battle()
			hud.show_deploy_hint("")
			audio.unlock()
		"reset":
			sim.reset_deploy()
			hud.show_deploy_hint("已恢复默认阵位")
		"rotate":
			for sid in selected:
				sim.deploy_place(sid, sim.squads[sid].center,
					sim.squads[sid].facing + PI / 12.0, sim.squads[sid].cols)
		"widen":
			for sid in selected:
				sim.deploy_place(sid, sim.squads[sid].center, sim.squads[sid].facing,
					sim.squads[sid].cols + 2)
		"narrow":
			for sid in selected:
				sim.deploy_place(sid, sim.squads[sid].center, sim.squads[sid].facing,
					maxi(2, sim.squads[sid].cols - 2))

# ---------------------------------------------------------------- touch
func _pan_camera(screen_delta: Vector2) -> void:
	# P0.4 grab-the-ground: content follows the finger (was reversed)
	var scale = cam_size / maxf(1.0, get_viewport().get_visible_rect().size.y)
	var move = EOKTouchGestures.camera_pan_move(cam_yaw, screen_delta, scale)
	cam_focus.x += move.x
	cam_focus.z += move.y

func _on_gesture(act: Dictionary) -> void:
	match act.kind:
		"tap":
			_touch_tap(act.pos)
		"pan":
			_pan_camera(act.delta)
		"pinch":
			cam_size = clampf(cam_size * float(act.zoom), 9.0, 120.0)
			_pan_camera(act.pan)
			cam_yaw -= float(act.rotate)
			cam_pitch = clampf(cam_pitch + float(act.pitch), 0.49, 1.05)
		"box":
			hud.set_box_rect(act.rect, not bool(act.done))
			if bool(act.done):
				var found: Array = []
				for sq in sim.squads:
					if sq.faction != 0 or sq.alive <= 0:
						continue
					var sp = camera.unproject_position(Vector3(sq.center.x,
						EOKTerrain.height(sq.center.x, sq.center.y) + 1.0, sq.center.y))
					if (act.rect as Rect2).has_point(sp):
						found.append(sq.id)
				if not found.is_empty():
					selected = found
		"form_drag":
			var a = _ground_point(act.from)
			var b = _ground_point(act.to)
			if bool(act.get("arrow", false)) and not selected.is_empty():
				# P0.8.3 facing arrow at the destination (deploy + battle)
				if b.distance_to(a) > 1.6:
					drag_preview = _make_arrow_preview(a, b)
					hud.show_hint("朝向箭头：拖动定朝向与宽窄，松手确认")
					if bool(act.done):
						if sim.phase == "deploy":
							_deploy_place_selected(drag_preview.mid,
								drag_preview.facing, drag_preview.cols)
						else:
							var mid2: Vector2 = drag_preview.mid
							var facing2: float = drag_preview.facing
							var cols2: int = drag_preview.cols
							var rgt2 = EOKBattleSim.right_of(facing2)
							var width2 = float(cols2) \
								* float(sim.squads[selected[0]].spacing)
							for i in selected.size():
								var offset2 = rgt2 * (float(i)
									- float(selected.size() - 1) * 0.5) \
									* (width2 + 3.0)
								sim.order_move([selected[i]], mid2 + offset2,
									_selected_run(), false, facing2, cols2,
									{}, true)
							hud.show_hint("移动到此处，按箭头朝向列阵")
						drag_preview = {}
				elif bool(act.done):
					drag_preview = {}
				return
			if sim.phase == "deploy" and not selected.is_empty():
				if not deploy_dragging:
					deploy_dragging = true
					var cent = Vector2.ZERO
					for sid in selected:
						cent += sim.squads[sid].center
					deploy_grab_offset = a - cent / float(selected.size())
				_deploy_place_selected(b - deploy_grab_offset)
				if bool(act.done):
					deploy_dragging = false
				return
			if group_mode and not selected.is_empty():
				# group translate drag: keep relative positions (touch Alt-drag)
				if bool(act.done):
					var cent2 = Vector2.ZERO
					for sid in selected:
						cent2 += sim.squads[sid].center
					cent2 /= float(selected.size())
					var offs = {}
					for sid in selected:
						offs[sid] = sim.squads[sid].center - cent2
					sim.order_move(selected, cent2 + (b - a), _selected_run(),
						false, -999.0, -1, offs, true)
				return
			if b.distance_to(a) > 2.6:
				drag_preview = _make_drag_preview(a, b)
				if bool(act.done):
					var mid: Vector2 = drag_preview.mid
					var facing: float = drag_preview.facing
					var cols: int = drag_preview.cols
					var rgt = EOKBattleSim.right_of(facing)
					var width = float(cols) * float(sim.squads[selected[0]].spacing)
					for i in selected.size():
						var offset = rgt * (float(i) - float(selected.size() - 1) * 0.5) * (width + 3.0)
						sim.order_move([selected[i]], mid + offset, _selected_run(), false, facing, cols, {}, true)
					drag_preview = {}
			elif bool(act.done):
				drag_preview = {}
		"gesture_cancel":
			drag_preview = {}
			hud.set_box_rect(Rect2(), false)
		"long_press":
			hud.show_hint("拖出箭头定朝向与宽窄，松手确认" if not selected.is_empty()
				else "拖拽框选多队")

func _touch_tap(screen: Vector2) -> void:
	var ground = _ground_point(screen)
	var friendly = _pick_banner(screen, 0, 64.0)
	if friendly < 0:
		friendly = _pick_squad(ground, 0)
	if sim.phase == "deploy":
		if friendly >= 0:
			selected = [friendly]
			hud.show_inspect(friendly)
		elif not selected.is_empty():
			var enemy_d = _pick_banner(screen, 1, 64.0)
			if enemy_d < 0:
				enemy_d = _pick_squad(ground, 1)
			if enemy_d >= 0:
				hud.show_inspect(enemy_d)
			else:
				_deploy_place_selected(ground)
		return
	if friendly >= 0:
		selected = [friendly]
		hud.show_inspect(friendly)
		hud.show_hint("已选中 %s：点地面移动，长按目的地拖箭头定朝向"
			% sim.squads[friendly].name)
		return
	if selected.is_empty():
		return
	var enemy = _pick_banner(screen, 1, 64.0)
	if enemy < 0:
		enemy = _pick_squad(ground, 1)
	if enemy >= 0:
		_order_attack_smart(enemy, false)
		return
	var structure = _pick_structure(ground)
	if structure != "":
		_order_siege_selected(structure)
		return
	hud.show_hint("移动到此处")
	# move, line abreast like right-click
	var fwd = Vector2(sin(cam_yaw), cos(cam_yaw))
	var rgt = Vector2(fwd.y, -fwd.x)
	var offsets = {}
	for i in selected.size():
		offsets[selected[i]] = rgt * (float(i) - float(selected.size() - 1) * 0.5) * 19.0
	sim.order_move(selected, ground, _selected_run(), false, -999.0, -1, offsets, true)

func _on_camera_action(action: String) -> void:
	match action:
		"menu":
			menu_open = not menu_open
			hud.menu_panel.visible = menu_open
		"help": hud.help_panel.visible = not hud.help_panel.visible
		"sound":
			audio.set_enabled(not audio.enabled)
			hud.sound_btn.text = "声音:%s" % ("开" if audio.enabled else "关")
		"drums":
			audio.set_drums(not audio.drums_on)
			hud.drums_btn.text = "战鼓:%s" % ("开" if audio.drums_on else "关")
		"shake":
			shake_enabled = not shake_enabled
			if not shake_enabled:
				shake_t = 0.0
			hud.shake_btn.text = "震屏:%s" % ("开" if shake_enabled else "关")

func _handle_key(k: InputEventKey) -> void:
	match k.keycode:
		KEY_SPACE:
			_toggle_pause()
		KEY_ESCAPE:
			menu_open = not menu_open
			hud.menu_panel.visible = menu_open
			hud.help_panel.visible = false
		KEY_F1:
			hud.help_panel.visible = not hud.help_panel.visible
		KEY_H:
			sim.order_hold(selected, true)
		KEY_G:
			group_mode = not group_mode
		KEY_R:
			if sim.phase == "deploy":
				_on_deploy_action("rotate")
			else:
				_toggle_run()
		KEY_T:
			if sim.phase == "battle":
				sim.order_withdraw(selected, true)
		KEY_ENTER, KEY_KP_ENTER:
			if sim.phase == "deploy":
				_on_deploy_action("start")
		KEY_F:
			_cycle_formation()
		KEY_BRACKETLEFT:
			_cycle_speed(-1)
		KEY_BRACKETRIGHT:
			_cycle_speed(1)
		_:
			if k.keycode >= KEY_1 and k.keycode <= KEY_9:
				var n = int(k.keycode - KEY_1) + 1
				if k.ctrl_pressed:
					groups[n] = selected.duplicate()
				elif groups.has(n):
					if k.shift_pressed:
						for id in groups[n]:
							if id not in selected:
								selected.append(id)
					else:
						selected = (groups[n] as Array).duplicate()

func _cycle_speed(dir: int) -> void:
	var steps = [0.5, 1.0, 2.0, 4.0]
	var idx = steps.find(speed)
	idx = clampi(idx + dir, 0, steps.size() - 1)
	speed = steps[idx]
	paused = false

func _cycle_formation() -> void:
	if selected.is_empty():
		return
	var kinds: Array = EOKConfig.load_config().get("formations", ["block"])
	var current: String = sim.squads[selected[0]].formation
	var idx = kinds.find(current)
	var next_kind: String = kinds[(idx + 1) % kinds.size()]
	sim.set_formation(selected, next_kind)

func _toggle_pause() -> void:
	paused = not paused

func _on_order_action(action: String) -> void:
	# P0.4 simplified command set: hold / retreat / autonomous-all
	# (move and attack are tap commands on ground / enemy banner)
	match action:
		"hold": sim.order_hold(selected, true)
		"retreat":
			if sim.phase == "battle":
				sim.order_withdraw(selected, true)
		"auto_all": hud.auto_all_toggled.emit()
		"face_left", "face_right":
			var step = PI / 6.0 * (1.0 if action == "face_left" else -1.0)
			for sid in selected:
				sim.order_face([sid], sim.squads[sid].facing + step, true)

func _on_card_clicked(squad_id: int, append: bool) -> void:
	hud.show_inspect(squad_id)
	if append:
		if squad_id in selected:
			selected.erase(squad_id)
		else:
			selected.append(squad_id)
	else:
		selected = [squad_id]

func _on_menu_action(action: String) -> void:
	match action:
		"resume":
			menu_open = false
			hud.menu_panel.visible = false
		"restart":
			_show_terrain_select()
		"quit":
			get_tree().quit()

# ---------------------------------------------------------------- P0.7 terrain
## Restart / play again returns to battlefield select; picking a kind
## (even the same one) generates a fresh seed, rebuilds terrain and
## vegetation, resets both armies and re-enters deployment.
func _show_terrain_select() -> void:
	menu_open = false
	hud.show_select()

func _on_terrain_selected(kind: String) -> void:
	var use_kind = kind
	if kind == "random":
		use_kind = EOKTerrain.KINDS[seed_rng.randi_range(0, EOKTerrain.KINDS.size() - 1)]
	_apply_terrain(use_kind, seed_rng.randi_range(1, 999999999))
	hud.show_deploy_hint("已生成%s — 拖拽定位置，点「开始战斗」开战" % ("守城" if use_kind == "defend" else EOKTerrain.kind_name()))

func _apply_terrain(kind: String, seed_value: int) -> void:
	EOKTerrain.configure("siege" if kind == "defend" else kind, seed_value)
	if kind == "siege":
		sim.setup_siege(false)
	elif kind == "defend":
		sim.setup_siege(true)
	else:
		sim.setup_battle()
	sim.enter_deploy()
	ai = EOKEnemyAI.new(sim)
	# rebuild renderer wholesale: terrain mesh, river, vegetation, props
	remove_child(renderer)
	renderer.queue_free()
	renderer = EOKBattlefieldRenderer.new()
	add_child(renderer)
	renderer.build(sim)
	hud.rebuild_cards()
	selected = []
	for sq in sim.squads:
		if sq.faction == 0:
			selected = [sq.id]
			break
	groups.clear()
	drag_preview = {}
	paused = false
	speed = 1.0
	menu_open = false
	hud.hide_select()
	hud.show_inspect(-1)
	if kind == "siege":
		cam_focus = Vector3(0, 0, -4)
		cam_size = 108.0
	elif kind == "defend":
		cam_focus = Vector3(0, 0, -26)
		cam_size = 108.0
	else:
		cam_focus = Vector3(0, 0, 16)
		cam_size = 78.0
	cam_yaw = PI
	cam_pitch = 0.63
	_update_camera(0.0)

## P0.7 verification shots: each terrain deploy far view + select panel.
const P07_SHOTS := [["plain", 7101, "p0_16_p07_plain.png"],
	["hills", 7102, "p0_17_p07_hills.png"],
	["forest", 7103, "p0_18_p07_forest.png"],
	["river", 7104, "p0_19_p07_river.png"]]

func _p07_apply_stage(stage: int) -> void:
	p07_stage = stage
	mode_time = 0.0
	if stage < P07_SHOTS.size():
		_apply_terrain(P07_SHOTS[stage][0], int(P07_SHOTS[stage][1]))
		cam_focus = Vector3(0, 0, 4)
		cam_size = 104.0
	else:
		hud.show_select()
		cam_focus = Vector3(0, 0, 16)
		cam_size = 78.0
	_update_camera(0.0)

func _p07_step() -> void:
	if p07_stage < 0 or mode_time < 1.4:
		return
	var stage = p07_stage
	p07_stage = -1  # guard re-entry while capturing
	renderer.cam_size_ref = cam_size
	renderer.update(1.0, Vector2(sin(cam_yaw), cos(cam_yaw)),
		selected, drag_preview, 0.016)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if stage < P07_SHOTS.size():
		await _capture("res://docs/screenshots/" + str(P07_SHOTS[stage][2]))
		_p07_apply_stage(stage + 1)
	else:
		await _capture("res://docs/screenshots/p0_20_p07_select.png")
		await get_tree().create_timer(0.5).timeout
		get_tree().quit(0)

# ---------------------------------------------------------------- shots/perf
func _capture(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img = get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT ", path, " ", img.get_size())

func _shots_step(_delta: float) -> void:
	match shot_stage:
		0:
			if mode_time > 0.7 and shot_stage == 0:
				shot_stage = 8
				_capture("res://docs/screenshots/p0_07_deploy.png")
		8:
			if mode_time > 1.4:
				shot_stage = 7
				sim.start_battle()
				selected = [0, 1, 2, 3, 4]
				cam_focus = Vector3(0, 0, 0)
				cam_size = 104.0
				_capture("res://docs/screenshots/p0_06_ipad_ui.png")
		7:
			if mode_time > 1.4:
				shot_stage = 1
				hud.show_inspect(-1)
				_capture("res://docs/screenshots/p0_01_far_armies.png")
				# player forms a battle line; enemy AI advances into it
				for sq in sim.squads:
					if sq.faction == 0 and not sq.mounted:
						var line_z = 20.0 if sq.type in ["archer", "crossbow"] else 8.0
						sim.order_move([sq.id], Vector2(sq.center.x * 0.92, line_z), true, false, PI)
				# light cav swings wide onto enemy archers; heavy cav charges spear flank
				sim.order_move([3], Vector2(-54, -8), true, false)
				sim.order_attack([3], 7, true, true)
				sim.order_move([4], Vector2(46, 2), true, false)
				sim.order_attack([4], 6, true, true)
				speed = 4.0
		1:
			if (sim.stats.engaged > 12 and sim.stats.deaths[0] + sim.stats.deaths[1] >= 1) or sim.time > 75.0:
				shot_stage = 2
				speed = 1.0
				# close camera on the heaviest fighting
				var best = sim.squads[0]
				var best_score = -1.0
				for sq in sim.squads:
					if sq.faction == 0 and sq.engaged and not sq.mounted:
						var score = float(sq.full - sq.alive) + 10.0 - sq.center.length() * 0.05
						if score > best_score:
							best_score = score
							best = sq
				cam_focus = Vector3(best.center.x, 0, best.center.y)
				cam_size = 34.0
				cam_pitch = 0.60
				selected = [best.id]
				mode_time = 0.0
		2:
			if mode_time > 2.2:
				shot_stage = 3
				_capture("res://docs/screenshots/p0_02_close_melee.png")
				# follow the heavy cavalry charge into the enemy line
				speed = 2.0
				selected = [4]
				cam_size = 44.0
				cam_pitch = 0.60
				mode_time = 0.0
				shot_impacts0 = sim.stats.impacts
		3:
			var cav = sim.squads[4]
			cam_focus = Vector3(cav.center.x, 0, cav.center.y)
			if (sim.stats.impacts > shot_impacts0 and cav.engaged) or (cav.engaged and mode_time > 6.0) or mode_time > 12.0:
				shot_stage = 4
				_capture("res://docs/screenshots/p0_05_cavalry_charge.png")
				speed = 1.0
				# paused planning: selection + formation drag preview + full UI
				paused = true
				selected = [0, 1, 2]
				var c: Vector2 = sim.squads[1].center
				var a = c + Vector2(-11, -9)
				var b = c + Vector2(11, -9)
				drag_preview = _make_drag_preview(a, b)
				cam_focus = Vector3(c.x, 0, c.y - 4)
				cam_size = 48.0
				cam_pitch = 0.63
				mode_time = 0.0
		4:
			if mode_time > 1.2:
				shot_stage = 5
				_capture("res://docs/screenshots/p0_03_formation_drag_ui.png")
				paused = false
				drag_preview = {}
				selected = [2]
				var c2: Vector2 = sim.squads[2].center
				cam_focus = Vector3(c2.x, 0, c2.y - 12)
				cam_size = 52.0
				speed = 2.0
				mode_time = 0.0
		5:
			if mode_time > 3.0:
				shot_stage = 6
				_capture("res://docs/screenshots/p0_04_archers_arrows.png")
				shot_stage = 9
				sim.battle_over = true
				sim.winner = 0
				hud.show_result()
				mode_time = 0.0
		9:
			if mode_time > 1.0:
				shot_stage = 10
				_capture("res://docs/screenshots/p0_08_result.png")
				_print_perf("shots")
				get_tree().quit(0)

func _perf_step(delta: float, draw_calls: int) -> void:
	if mode_time > 3.0:
		perf_samples.append({
			"fps": Engine.get_frames_per_second(),
			"frame_ms": delta * 1000.0,
			"sim_ms": sim_ms_ema,
			"draw": draw_calls,
			"engaged": sim.stats.engaged,
		})
	if mode_time > 28.0:
		_print_perf("perf")
		get_tree().quit(0)

func _print_perf(tag: String) -> void:
	var fps_avg = 0.0
	var frame_avg = 0.0
	var draw_avg = 0.0
	var engaged_max = 0
	for s in perf_samples:
		fps_avg += s.fps
		frame_avg += s.frame_ms
		draw_avg += s.draw
		engaged_max = maxi(engaged_max, s.engaged)
	var n = maxi(1, perf_samples.size())
	print("PERF tag=%s samples=%d fps_avg=%.1f frame_ms_avg=%.2f sim_ms=%.3f draw_avg=%.0f engaged_max=%d alive=%d/%d deaths=%d/%d arrows=%d mem_mb=%.1f sim_time=%.1f" % [
		tag, perf_samples.size(), fps_avg / n, frame_avg / n, sim_ms_ema,
		draw_avg / n, engaged_max, sim.army_alive(0), sim.army_alive(1),
		sim.stats.deaths[0], sim.stats.deaths[1], sim.stats.arrows_fired,
		float(OS.get_static_memory_usage()) / 1048576.0, sim.time])
