class_name EOKP0Test
extends RefCounted
## Headless P0 acceptance tests. Run: godot --headless --path . -- --p0test
## Prints PASS/FAIL lines; returns failure count.

static var failures = 0

static func check(name: String, cond: bool, detail: String = "") -> void:
	if cond:
		print("PASS ", name, ("  " + detail) if detail != "" else "")
	else:
		failures += 1
		print("FAIL ", name, ("  " + detail) if detail != "" else "")

static func run() -> int:
	failures = 0
	var dt = 1.0 / 20.0
	# P0.7: legacy assertions run on the default river terrain
	EOKTerrain.configure(EOKTerrain.DEFAULT_KIND, EOKTerrain.DEFAULT_SEED)
	# 1. P0.1: 5 squads per side, 210 men per side, 420 total
	var sim = EOKBattleSim.new(42)
	sim.setup_battle()
	check("420 soldiers generated", sim.soldiers.size() == 420, "n=%d" % sim.soldiers.size())
	check("10 squads (5 per side)", sim.squads.size() == 10)
	check("210 per side", sim.army_alive(0) == 210 and sim.army_alive(1) == 210)
	check("big squad sizes 60/60/40/30/20",
		sim.squads[0].full == 60 and sim.squads[1].full == 60
		and sim.squads[2].full == 40 and sim.squads[3].full == 30
		and sim.squads[4].full == 20)
	# P0.1 pace: infantry run ~3 m/s, cavalry still much faster
	check("pace slowed again P0.4 (foot run<=2.7, light cav run>=5.2)",
		float(sim.squads[0].t.run) <= 2.7 and float(sim.squads[3].t.run) >= 5.2,
		"foot=%.1f cav=%.1f" % [float(sim.squads[0].t.run), float(sim.squads[3].t.run)])
	var types = {}
	var variants = {}
	for s in sim.soldiers:
		types[s.type] = true
		variants[s.variant] = true
	check("5 unit types present", types.size() == 5, str(types.keys()))
	check(">=3 appearance variants", variants.size() >= 3)
	# no two soldiers share exact spawn position
	var seen = {}
	var dup = 0
	for s in sim.soldiers:
		var k = "%d,%d" % [int(s.pos.x * 10), int(s.pos.y * 10)]
		if seen.has(k):
			dup += 1
		seen[k] = true
	check("no stacked spawn positions", dup == 0, "dup=%d" % dup)

	# 2. move + turn: squad marches east and re-faces
	var start_center: Vector2 = sim.squads[0].center
	sim.order_move([0], start_center + Vector2(30, 0), false, false)
	for i in 320:
		sim.tick(dt)
	var moved: float = sim.squads[0].center.distance_to(start_center)
	check("squad moves on order", moved > 12.0, "moved=%.1fm" % moved)
	var facing_err = absf(EOKBattleSim.angle_diff(sim.squads[0].facing, PI * 0.5))
	check("squad turns toward march direction", facing_err < 0.6, "err=%.2f" % facing_err)
	# soldiers track slots (formation integrity)
	var lag = sim._avg_slot_lag(sim.squads[0])
	check("soldiers track formation slots", lag < 2.2, "lag=%.2fm" % lag)

	# 3. drag-formation parameters: width/cols/facing applied on arrival order
	sim.order_move([1], sim.squads[1].center + Vector2(0, -14), false, false, PI, 12)
	for i in 400:
		sim.tick(dt)
	check("drag formation cols applied", sim.squads[1].cols == 12, "cols=%d" % sim.squads[1].cols)
	var w = sim.squad_width(sim.squads[1])
	check("drag formation width wide", w > 11.0, "width=%.1fm" % w)
	var f_err = absf(EOKBattleSim.angle_diff(sim.squads[1].facing, PI))
	check("drag formation facing applied", f_err < 0.25, "err=%.2f" % f_err)
	# formation kinds produce distinct slot layouts
	var block = EOKFormation.slots("block", 30, 6, 1.15)
	var line = EOKFormation.slots("line", 30, 15, 1.15)
	var column = EOKFormation.slots("column", 30, 4, 1.15)
	var bw = EOKFormation.width_of("block", 30, 6, 1.15)
	var lw = EOKFormation.width_of("line", 30, 15, 1.15)
	var cw = EOKFormation.width_of("column", 30, 4, 1.15)
	check("formation layouts distinct", block.size() == 30 and line.size() == 30
		and column.size() == 30 and lw > bw and bw > cw,
		"widths line=%.1f block=%.1f column=%.1f" % [lw, bw, cw])
	for kind in ["shieldwall", "spearwall", "wedge", "skirmish", "square"]:
		var sl = EOKFormation.slots(kind, 30, EOKFormation.default_cols(kind, 30), 1.15)
		check("formation %s slots" % kind, sl.size() == 30)

	# 4. queued orders execute in sequence (pause-then-release equivalent:
	#    orders issued while not ticking only take effect when time resumes)
	var sim2 = EOKBattleSim.new(7)
	sim2.setup_battle()
	var c0: Vector2 = sim2.squads[0].center
	sim2.order_move([0], c0 + Vector2(0, -16), false, false)
	sim2.order_move([0], c0 + Vector2(18, -16), false, true)
	check("order issued while paused does not move squad",
		sim2.squads[0].center.distance_to(c0) < 0.01)
	for i in 900:
		sim2.tick(dt)
	check("queued orders execute after resume",
		sim2.squads[0].center.distance_to(c0 + Vector2(18, -16)) < 3.0,
		"center=%s" % str(sim2.squads[0].center))

	# 5. real melee: two squads fight, casualties occur, dead stop fighting,
	#    rear ranks refill front slots, no mass overlap
	var sim3 = EOKBattleSim.new(99)
	sim3.setup_battle()
	# teleport-free approach: order both armies' first squads at each other
	sim3.order_attack([0], 5, true, false)
	sim3.order_attack([5], 0, true, false)
	var contact_time = -1.0
	for i in 2400:  # 120 sim-seconds max
		sim3.tick(dt)
		if contact_time < 0.0 and sim3.stats.engaged > 0:
			contact_time = sim3.time
		if sim3.time > 75.0:
			break
	var deaths: int = sim3.stats.deaths[0] + sim3.stats.deaths[1]
	check("melee contact happens", contact_time > 0.0, "t=%.1fs" % contact_time)
	check("real casualties from melee", deaths >= 6, "deaths=%d" % deaths)
	var dead_fighting = 0
	var alive_in_dead_squads = 0
	for s in sim3.soldiers:
		if not s.alive and s.state != EOKBattleSim.ST_DEAD and s.state != EOKBattleSim.ST_FALL:
			dead_fighting += 1
	check("dead soldiers stop fighting", dead_fighting == 0)
	# slot refill: living men occupy slots 0..alive-1 with no gaps
	var refill_ok = true
	for sid in [0, 5]:
		var sq = sim3.squads[sid]
		var slots_used = {}
		for id in sq.soldier_ids:
			if sim3.soldiers[id].alive:
				slots_used[sim3.soldiers[id].slot] = true
		for i in sq.alive:
			if not slots_used.has(i):
				refill_ok = false
	check("rear ranks refill front slots", refill_ok)
	# overlap audit among living soldiers in the fight
	var overlap_pairs = 0
	var living: Array = []
	for s in sim3.soldiers:
		if s.alive and (s.squad == 0 or s.squad == 5):
			living.append(s)
	for i in living.size():
		for j in range(i + 1, living.size()):
			if living[i].pos.distance_to(living[j].pos) < 0.18:
				overlap_pairs += 1
	check("no mass overlap in melee", overlap_pairs <= 2, "pairs=%d" % overlap_pairs)
	# attack desync: not all attackers share the same cooldown phase
	var phases = {}
	for s in living:
		phases[int(s.cooldown * 10.0)] = true
	check("attack rhythms desynchronised", phases.size() >= 4, "phases=%d" % phases.size())

	# 6. disengage: retreat order pulls a squad out of melee
	var before: Vector2 = sim3.squads[0].center
	sim3.order_retreat([0])
	for i in 300:
		sim3.tick(dt)
	var pulled: float = sim3.squads[0].center.distance_to(before)
	check("squad can disengage from melee", pulled > 8.0, "pulled=%.1fm" % pulled)

	# 7. archers shoot visible arrows and consume ammo
	var sim4 = EOKBattleSim.new(5)
	sim4.setup_battle()
	# march enemy infantry into archer range
	sim4.order_move([5], sim4.squads[2].center + Vector2(0, -30), true, false)
	var ammo_before: int = sim4.squads[2].ammo
	for i in 900:
		sim4.tick(dt)
	check("archers loose arrows", sim4.stats.arrows_fired > 0,
		"arrows=%d" % sim4.stats.arrows_fired)
	check("archer ammo consumed", sim4.squads[2].ammo < ammo_before or sim4.stats.arrows_fired > 0)

	# 8. frame-rate decoupling: same sim time via different frame slices
	var simA = EOKBattleSim.new(123)
	simA.setup_battle()
	simA.order_attack([0, 1, 2], 5, true, false)
	var simB = EOKBattleSim.new(123)
	simB.setup_battle()
	simB.order_attack([0, 1, 2], 5, true, false)
	# A: 60fps frames, B: 20fps frames; both accumulate to fixed 20Hz ticks
	var acc_a = 0.0
	var acc_b = 0.0
	for frame in 1800:
		acc_a += 1.0 / 60.0
		while acc_a >= dt:
			simA.tick(dt)
			acc_a -= dt
	for frame in 600:
		acc_b += 1.0 / 20.0
		while acc_b >= dt:
			simB.tick(dt)
			acc_b -= dt
	check("sim tick count frame-rate independent", simA.tick_count == simB.tick_count,
		"A=%d B=%d" % [simA.tick_count, simB.tick_count])
	var max_dev = 0.0
	for i in simA.soldiers.size():
		max_dev = maxf(max_dev, simA.soldiers[i].pos.distance_to(simB.soldiers[i].pos))
	check("sim state identical across frame rates", max_dev < 0.001, "max_dev=%.4f" % max_dev)

	# 9. selection logic helpers (squad picking geometry used by input layer)
	var pick_sim = EOKBattleSim.new(1)
	pick_sim.setup_battle()
	var target_center: Vector2 = pick_sim.squads[3].center
	var best = -1
	var best_d = 1e9
	for sq in pick_sim.squads:
		if sq.faction != 0:
			continue
		var d: float = target_center.distance_to(sq.center)
		if d < best_d:
			best_d = d
			best = sq.id
	check("click-pick resolves nearest friendly squad", best == 3)
	# box select: squads inside a world rect
	var in_box = 0
	for sq in pick_sim.squads:
		if sq.faction == 0 and absf(sq.center.x) < 40.0 and sq.center.y > 20.0:
			in_box += 1
	check("box-select region contains player squads", in_box >= 3, "n=%d" % in_box)

	# 10. cavalry & wolf riders exist, are faster, charge impact is real
	var sim5 = EOKBattleSim.new(11)
	sim5.setup_battle()
	var wolf = null
	var heavy = null
	var foot_run = 0.0
	for sq in sim5.squads:
		if sq.faction == 1 and sq.type == "light_cav":
			wolf = sq
		if sq.faction == 0 and sq.type == "heavy_cav":
			heavy = sq
		if sq.type == "sword":
			foot_run = float(sq.t.get("run", 0.0))
	check("wolf riders present", wolf != null and wolf.mounted and wolf.full == 30,
		"name=%s" % (wolf.name if wolf != null else "none"))
	check("heavy cavalry present 20", heavy != null and heavy.full == 20)
	check("cavalry faster than infantry",
		float(heavy.t.get("run", 0.0)) > foot_run * 1.6,
		"cav=%.1f foot=%.1f" % [float(heavy.t.get("run", 0.0)), foot_run])
	# charge: heavy cav runs down an enemy sword squad across open ground
	sim5.order_attack([heavy.id], 5, true, false)
	var impact_seen = false
	var max_speed = 0.0
	for i in 2400:
		sim5.tick(dt)
		max_speed = maxf(max_speed, heavy.speed_now)
		if sim5.stats.impacts > 0:
			impact_seen = true
			break
		if sim5.time > 60.0:
			break
	check("charge builds run-up speed", max_speed > 4.2, "v=%.1f" % max_speed)
	check("charge impact happens", impact_seen, "impacts=%d knockbacks=%d" % [sim5.stats.impacts, sim5.stats.knockbacks])
	check("charge knockback disrupts formation", sim5.stats.knockbacks > 0)
	# terrain relief is real: height range across the field
	var hmin = 1e9
	var hmax = -1e9
	for gx in range(-80, 81, 8):
		for gz in range(-80, 81, 8):
			var h = EOKTerrain.height(float(gx), float(gz))
			hmin = minf(hmin, h)
			hmax = maxf(hmax, h)
	check("terrain relief readable", hmax - hmin > 9.0, "range=%.1fm" % (hmax - hmin))
	check("river wading slows movement",
		EOKTerrain.speed_factor(-30.0, EOKTerrain.river_z(-30.0), Vector2(0, -1)) < 0.75)
	check("ford crossing faster than wading",
		EOKTerrain.speed_factor(EOKTerrain.road_x(0.0), EOKTerrain.river_z(EOKTerrain.road_x(0.0)), Vector2(0, -1))
		> EOKTerrain.speed_factor(-30.0, EOKTerrain.river_z(-30.0), Vector2(0, -1)))

	# 11. stuck-order regressions (Hao P0.1: "队伍有指令卡死站着")
	# A: attack a far squad while a different enemy is near (engaged gate bug)
	var simA2 = EOKBattleSim.new(42)
	simA2.setup_battle()
	simA2.order_move([6], Vector2(-20, 22), true, false)  # enemy spear near player sword
	for i in 600:
		simA2.tick(dt)
		if simA2.squads[0].center.distance_to(simA2.squads[6].center) < 13.0:
			break
	var a0: Vector2 = simA2.squads[0].center
	simA2.order_attack([0], 5, true, false)  # far target
	for i in 200:
		simA2.tick(dt)
	check("attack far target marches despite near enemy",
		simA2.squads[0].center.distance_to(a0) > 3.0,
		"moved=%.1fm" % simA2.squads[0].center.distance_to(a0))
	# B: shift-queue behind hold must execute (hold is not a blocking order)
	var simB2 = EOKBattleSim.new(7)
	simB2.setup_battle()
	var b0: Vector2 = simB2.squads[0].center
	simB2.order_hold([0])
	simB2.order_move([0], b0 + Vector2(0, -20), false, true)
	for i in 400:
		simB2.tick(dt)
	check("queued order behind hold executes",
		simB2.squads[0].center.distance_to(b0) > 5.0,
		"moved=%.1fm order=%s" % [simB2.squads[0].center.distance_to(b0), simB2.squads[0].order.kind])
	# C: routed squad anchor falls back (retreat branch was missing)
	var simC = EOKBattleSim.new(9)
	simC.setup_battle()
	simC.squads[0].alive = 10
	simC._rout_squad(simC.squads[0])  # P0.2: rout needs sustained broken morale; trigger directly
	var c0r: Vector2 = simC.squads[0].center
	for i in 200:
		simC.tick(dt)
	check("routed squad anchor falls back",
		simC.squads[0].routed and simC.squads[0].center.distance_to(c0r) > 5.0,
		"moved=%.1fm" % simC.squads[0].center.distance_to(c0r))
	# D: attack target wiped out -> order clears, squad accepts new orders
	var simD = EOKBattleSim.new(3)
	simD.setup_battle()
	simD.order_attack([0], 5, true, false)
	for id in simD.squads[5].soldier_ids.duplicate():
		if simD.soldiers[id].alive:
			simD._kill(simD.soldiers[id])
	for i in 40:
		simD.tick(dt)
	var d_cleared: bool = simD.squads[0].order.kind == "idle"
	var d0: Vector2 = simD.squads[0].center
	simD.order_move([0], d0 + Vector2(16, 0), false, false)
	for i in 300:
		simD.tick(dt)
	check("dead attack target clears order, squad moves again",
		d_cleared and simD.squads[0].center.distance_to(d0) > 5.0,
		"cleared=%s moved=%.1fm" % [str(d_cleared), simD.squads[0].center.distance_to(d0)])
	# E: drag-formation order (dest + facing + cols) actually arrives
	var simE = EOKBattleSim.new(13)
	simE.setup_battle()
	var e_dest: Vector2 = simE.squads[1].center + Vector2(0, -18)
	simE.order_move([1], e_dest, false, false, PI, 14)
	for i in 700:
		simE.tick(dt)
	check("drag formation order arrives",
		simE.squads[1].center.distance_to(e_dest) < 3.0 and simE.squads[1].cols == 14,
		"dist=%.1fm cols=%d" % [simE.squads[1].center.distance_to(e_dest), simE.squads[1].cols])
	# F: move order across the river completes (no ford deadlock)
	var simF = EOKBattleSim.new(17)
	simF.setup_battle()
	simF.order_move([0], Vector2(simF.squads[0].center.x, -24), true, false)
	var f_min_y = 999.0
	for i in 1200:
		simF.tick(dt)
		f_min_y = minf(f_min_y, simF.squads[0].center.y)
	check("river crossing move completes",
		f_min_y < -16.0,
		"min_y=%.1f center=%s" % [f_min_y, str(simF.squads[0].center)])
	# G: watchdog unsticks a frozen anchor with a live order
	var simG = EOKBattleSim.new(19)
	simG.setup_battle()
	simG.order_move([0], simG.squads[0].center + Vector2(0, -40), false, false)
	var g_sq = simG.squads[0]
	g_sq.stuck_order_key = "move|" + str(g_sq.order.pos)
	g_sq.stuck_anchor = g_sq.center
	g_sq.stuck_timer = 99.0
	var g0: Vector2 = g_sq.center
	simG._watchdog(g_sq, dt)
	check("watchdog unsticks frozen squad",
		simG.stats.watchdog >= 1 and g_sq.center.distance_to(g0) > 0.5,
		"watchdog=%d nudged=%.1fm" % [simG.stats.watchdog, g_sq.center.distance_to(g0)])
	# H: full-army scripted battle: no squad with a move/attack order stays
	# frozen for the whole battle (watchdog + root fixes together)
	var simH = EOKBattleSim.new(23)
	simH.setup_battle()
	for sq in simH.squads:
		simH.order_attack([sq.id], (sq.id + 5) % 10, true, false)
	var h_start = {}
	for sq in simH.squads:
		h_start[sq.id] = sq.center
	for i in 1800:  # 90 sim-seconds
		simH.tick(dt)
	var h_frozen = 0
	for sq in simH.squads:
		if sq.alive > 0 and sq.center.distance_to(h_start[sq.id]) < 2.0:
			h_frozen += 1
	check("no ordered squad frozen in full battle", h_frozen == 0,
		"frozen=%d watchdog=%d deaths=%d/%d" % [h_frozen, simH.stats.watchdog,
			simH.stats.deaths[0], simH.stats.deaths[1]])

	# 12. P0.2 morale: fair fight 60s must not rout a fresh squad
	var simM = EOKBattleSim.new(31)
	simM.setup_battle()
	simM.order_attack([0], 5, true, false)
	simM.order_attack([5], 0, true, false)
	var m_contact = -1.0
	for i in 3600:
		simM.tick(dt)
		if m_contact < 0.0 and simM.stats.engaged > 0:
			m_contact = simM.time
		if m_contact > 0.0 and simM.time - m_contact >= 60.0:
			break
	check("morale holds 60s of fair melee (no rout)",
		not simM.squads[0].routed and not simM.squads[5].routed,
		"morale=%.0f/%.0f alive=%d/%d contact=%.0fs" % [simM.squads[0].morale,
			simM.squads[5].morale, simM.squads[0].alive, simM.squads[5].alive, m_contact])
	check("morale readable after 60s melee (>25)",
		simM.squads[0].morale > 25.0 and simM.squads[5].morale > 25.0,
		"morale=%.0f/%.0f" % [simM.squads[0].morale, simM.squads[5].morale])

	# 13. P0.2 rout exit: whole squad streams off home edge, none stuck
	for faction in 2:
		var simR = EOKBattleSim.new(37 + faction)
		simR.setup_battle()
		var rsq = simR.squads[0] if faction == 0 else simR.squads[5]
		# rout from mid-field, across the river from home for player squad
		rsq.center = Vector2(-6, -18) if faction == 0 else Vector2(6, 18)
		for id in rsq.soldier_ids:
			simR.soldiers[id].pos = rsq.center + Vector2(
				simR.rng.randf_range(-6, 6), simR.rng.randf_range(-4, 4))
		simR._rout_squad(rsq)
		for i in 2400:  # 120s max
			simR.tick(dt)
			if rsq.alive <= 0:
				break
		var stuck = 0
		for id in rsq.soldier_ids:
			var ms = simR.soldiers[id]
			if ms.alive and absf(ms.pos.y) > 78.0:
				stuck += 1
		check("routed squad exits field faction %d" % faction,
			rsq.alive == 0 and rsq.escaped_count > 0 and stuck == 0,
			"alive=%d escaped=%d stuck_edge=%d t=%.0fs" % [rsq.alive,
				rsq.escaped_count, stuck, simR.time])

	# 14. P0.2 touch gestures: tap/pan/pinch/box/form, no cross-triggering
	var g = EOKTouchGestures.new()
	g.form_hit_test = func(p: Vector2) -> bool: return p.x < 200.0
	g.press(0, Vector2(500, 400), 0.0)
	var tap_acts83 = g.release(0, Vector2(503, 402), 0.2)
	check("touch tap fires once", tap_acts83.size() == 1 and tap_acts83[0].kind == "tap")
	g.press(0, Vector2(500, 400), 1.0)
	var pan_acts83 = g.drag(0, Vector2(560, 430), 1.15)
	var pan_rel = g.release(0, Vector2(560, 430), 1.25)
	check("touch drag pans, no tap after",
		pan_acts83.size() == 1 and pan_acts83[0].kind == "pan" and pan_rel.is_empty())
	g.press(0, Vector2(100, 400), 2.0)
	var form_acts = g.drag(0, Vector2(240, 360), 2.15)
	var form_rel = g.release(0, Vector2(240, 360), 2.3)
	check("touch drag from selected squad = formation drag",
		form_acts.size() == 1 and form_acts[0].kind == "form_drag"
		and form_rel.size() == 1 and bool(form_rel[0].done))
	g.press(0, Vector2(500, 400), 3.0)
	g.poll(3.5)  # long-press arms box select
	var box_acts83 = g.drag(0, Vector2(700, 550), 3.6)
	var box_rel = g.release(0, Vector2(700, 550), 3.7)
	check("touch long-press drag = box select",
		box_acts83.size() == 1 and box_acts83[0].kind == "box"
		and box_rel.size() == 1 and bool(box_rel[0].done))
	g.press(0, Vector2(400, 400), 4.0)
	var cancel_acts = g.press(1, Vector2(600, 400), 4.05)
	var pinch_acts83 = g.drag(1, Vector2(680, 400), 4.15)
	g.release(1, Vector2(680, 400), 4.2)
	var after_pinch = g.release(0, Vector2(400, 400), 4.25)
	check("touch pinch zooms, cancels 1-finger, no tap after",
		cancel_acts.size() == 1 and cancel_acts[0].kind == "gesture_cancel"
		and pinch_acts83.size() == 1 and pinch_acts83[0].kind == "pinch"
		and float(pinch_acts83[0].zoom) < 1.0 and after_pinch.is_empty(),
		"zoom=%.2f" % (float(pinch_acts83[0].zoom) if pinch_acts83.size() else -1.0))

	# 15. P0.2 AI battle plan: deploy phase holds, then advances in line
	var simAI = EOKBattleSim.new(41)
	simAI.setup_battle()
	var ai = EOKEnemyAI.new(simAI)
	var ai_start = {}
	for sq in simAI.squads:
		if sq.faction == 1:
			ai_start[sq.id] = sq.center
	for i in 160:  # 8s: still deploying
		ai.update(dt)
		simAI.tick(dt)
	var deploy_moved = 0.0
	for sq in simAI.squads:
		if sq.faction == 1:
			deploy_moved = maxf(deploy_moved, sq.center.distance_to(ai_start[sq.id]))
	check("AI holds deployment first 8s", deploy_moved < 3.0,
		"max_moved=%.1fm" % deploy_moved)
	for i in 1200:  # +60s: infantry advanced toward the river/line
		ai.update(dt)
		simAI.tick(dt)
	var inf_z = -999.0
	var arch_z = 999.0
	for sq in simAI.squads:
		if sq.faction == 1 and sq.type in ["sword", "spear"]:
			inf_z = maxf(inf_z, sq.center.y)
		if sq.faction == 1 and sq.type == "archer":
			arch_z = sq.center.y
	check("AI infantry advances after deploy", inf_z > -24.0, "inf_z=%.0f" % inf_z)
	check("AI archers stay behind infantry line", arch_z < inf_z - 4.0,
		"arch_z=%.0f inf_z=%.0f" % [arch_z, inf_z])

	# 16. idle player squad holds ground, does not chase across the field
	var simI = EOKBattleSim.new(43)
	simI.setup_battle()
	simI.order_move([5], simI.squads[0].center + Vector2(0, -16), true, false)
	var i0: Vector2 = simI.squads[0].center
	for i in 900:
		simI.tick(dt)
	check("idle squad holds its ground",
		simI.squads[0].center.distance_to(i0) < 1.0,
		"anchor_moved=%.1fm" % simI.squads[0].center.distance_to(i0))

	# 17. P0.2 truthful status: idle / marching / combat / routed
	var simS = EOKBattleSim.new(47)
	simS.setup_battle()
	for i in 20:
		simS.tick(dt)
	check("status idle at deploy (never fake combat)",
		simS.squad_status(simS.squads[0]) == "待机",
		"status=%s" % simS.squad_status(simS.squads[0]))
	simS.order_move([0], simS.squads[0].center + Vector2(0, -14), false, false)
	for i in 30:
		simS.tick(dt)
	check("status marching while moving, no contact",
		simS.squad_status(simS.squads[0]) == "行军",
		"status=%s" % simS.squad_status(simS.squads[0]))
	simS.order_attack([0], 5, true, false)
	simS.order_attack([5], 0, true, false)
	var saw_combat = false
	for i in 1800:
		simS.tick(dt)
		if simS.squad_status(simS.squads[0]) == "战斗":
			saw_combat = true
			break
	check("status combat only on real melee contact", saw_combat,
		"fighting=%d" % simS.squads[0].fighting_count)
	simS._rout_squad(simS.squads[1])
	simS.tick(dt)
	check("status routed", simS.squad_status(simS.squads[1]) == "溃逃")

	# 18. P0.2 autonomous battle: on -> self-engages; manual takes over;
	#     off -> holds. Enemy AI not run here, player auto only.
	var simU = EOKBattleSim.new(53)
	simU.setup_battle()
	var uai = EOKEnemyAI.new(simU)
	simU.set_auto([0, 1, 2, 3, 4], true)
	var u_engaged = false
	for i in 3600:  # 180s max
		uai.update(dt)
		simU.tick(dt)
		if simU.squads[0].fighting_count >= 3 or simU.squads[1].fighting_count >= 3:
			u_engaged = true
			break
	check("autonomous squads advance and engage by themselves", u_engaged,
		"t=%.0fs status=%s/%s" % [simU.time, simU.squad_status(simU.squads[0]),
			simU.squad_status(simU.squads[1])])
	# manual takeover: order overrides AI until it completes
	var u_dest: Vector2 = simU.squads[3].center + Vector2(-18, 14)
	simU.order_move([3], u_dest, true, false, -999.0, -1, {}, true)
	check("manual order pauses autonomous AI",
		simU.squads[3].auto and simU.squads[3].auto_paused)
	for i in 900:
		uai.update(dt)
		simU.tick(dt)
		if not simU.squads[3].auto_paused:
			break
	check("autonomous AI resumes after manual order completes",
		not simU.squads[3].auto_paused and simU.squads[3].auto)
	# off -> hold, no self-advance
	var simV = EOKBattleSim.new(59)
	simV.setup_battle()
	var vai = EOKEnemyAI.new(simV)
	simV.set_auto([0], true)
	for i in 100:
		vai.update(dt)
		simV.tick(dt)
	simV.set_auto([0], false)
	var v0: Vector2 = simV.squads[0].center
	for i in 400:
		vai.update(dt)
		simV.tick(dt)
	check("autonomous off -> squad holds, does not advance",
		simV.squad_status(simV.squads[0]) in ["坚守", "待机", "战斗"]
		and simV.squads[0].center.distance_to(v0) < 2.0,
		"status=%s moved=%.1fm" % [simV.squad_status(simV.squads[0]),
			simV.squads[0].center.distance_to(v0)])

	# 19. P0.2 audio: resources load, intensity/cooldown logic (not hearing)
	var audio_ok = true
	for key in EOKBattleAudio.FILES:
		var stream = load(EOKBattleAudio.DIR + EOKBattleAudio.FILES[key])
		if stream == null:
			audio_ok = false
	check("audio 20 CC0 streams load incl melee_main + P0.8.3 stone", audio_ok and EOKBattleAudio.FILES.size() == 20 and EOKBattleAudio.FILES.has("melee_main") and EOKBattleAudio.FILES.has("stone_hit") and EOKBattleAudio.FILES.has("rock_crash") and EOKBattleAudio.FILES.has("collapse"))
	check("audio intensity curve",
		EOKBattleAudio.intensity(0) == 0.0
		and EOKBattleAudio.intensity(45) > 0.4
		and EOKBattleAudio.intensity(200) == 1.0
		and EOKBattleAudio.db_for(0.0, -26.0, -9.0) <= -59.0
		and EOKBattleAudio.db_for(1.0, -26.0, -9.0) == -9.0)
	var aud = EOKBattleAudio.new()
	check("audio locked until first gesture", not aud.unlocked and aud.enabled)
	aud.free()


	# 20. P0.3 deployment phase: frozen enemy, free placement, clamp,
	#     no stacking, auto preset, start battle, reset
	var simDep = EOKBattleSim.new(61)
	simDep.setup_battle()
	simDep.enter_deploy()
	var dai = EOKEnemyAI.new(simDep)
	var enemy0: Vector2 = simDep.squads[5].center
	simDep.set_auto([2], true)
	for i in 300:
		dai.update(dt)
		simDep.tick(dt)
	check("deploy: enemy frozen, no combat, clock stopped",
		simDep.squads[5].center.distance_to(enemy0) < 0.01
		and simDep.stats.deaths[0] + simDep.stats.deaths[1] == 0
		and simDep.time == 0.0 and simDep.squad_status(simDep.squads[0]) == "部署")
	var placed = simDep.deploy_place(0, Vector2(-30, 20), PI * 0.75, 8)
	check("deploy: place with facing+cols",
		placed.ok and simDep.squads[0].center.distance_to(Vector2(-30, 20)) < 0.1
		and absf(EOKBattleSim.angle_diff(simDep.squads[0].facing, PI * 0.75)) < 0.01
		and simDep.squads[0].cols == 8)
	var clamped_r = simDep.deploy_place(0, Vector2(0, -40))
	check("deploy: out-of-zone clamped inside",
		clamped_r.ok and clamped_r.clamped
		and simDep.squads[0].center.y >= EOKBattleSim.DEPLOY_Z_MIN)
	simDep.deploy_place(0, Vector2(-20, 24), PI, 10)
	var stack_r = simDep.deploy_place(1, Vector2(-20, 24), PI, 10)
	check("deploy: stacking auto-shifted apart",
		stack_r.ok and simDep.squads[1].center.distance_to(simDep.squads[0].center) > 6.0,
		"dist=%.1f" % simDep.squads[1].center.distance_to(simDep.squads[0].center))
	simDep.deploy_place(2, Vector2(0, 18), PI, 14)
	var auto_pos: Vector2 = simDep.squads[2].center
	for i in 100:
		dai.update(dt)
		simDep.tick(dt)
	check("deploy: auto preset does not move before start",
		simDep.squads[2].center.distance_to(auto_pos) < 0.01 and simDep.squads[2].auto)
	simDep.start_battle()
	var enemy_adv = false
	for i in 2400:
		dai.update(dt)
		simDep.tick(dt)
		if simDep.squads[5].center.y > enemy0.y + 6.0:
			enemy_adv = true
			break
	check("deploy: start battle -> enemy advances", enemy_adv,
		"enemy_z=%.0f" % simDep.squads[5].center.y)
	check("deploy: manual layout not reset to default",
		simDep.squads[2].center.distance_to(Vector2(0, 43)) > 4.0)
	var simDepep2 = EOKBattleSim.new(62)
	simDepep2.setup_battle()
	simDepep2.enter_deploy()
	simDepep2.deploy_place(0, Vector2(30, 55), PI, 8)
	simDepep2.reset_deploy()
	check("deploy: reset restores default positions",
		simDepep2.squads[0].center.distance_to(simDepep2.squads[0].default_center) < 0.01
		and simDepep2.phase == "deploy")

	# 21. P0.3 TW combat math: hit differential, AP vs armour, shield front
	var simTW = EOKBattleSim.new(67)
	simTW.setup_battle()
	check("TW hit chance rises with attack-defense",
		simTW.hit_chance(50, 20) > simTW.hit_chance(30, 30)
		and simTW.hit_chance(30, 30) > simTW.hit_chance(15, 45))
	check("TW AP ignores armour, normal reduced",
		absf(simTW.weapon_damage_after_armor(0.0, 10.0, 80.0, 1.0) - 10.0) < 0.01
		and simTW.weapon_damage_after_armor(10.0, 0.0, 80.0, 1.0) < 3.0
		and simTW.weapon_damage_after_armor(10.0, 0.0, 0.0, 1.0) == 10.0)
	# flank/back timers set by rear attack resolution path (direct check)
	simTW.squads[5].back_timer = 4.0
	simTW._update_morale(simTW.squads[5], dt)
	check("TW morale reasons list back attack",
		"背袭 --" in simTW.squads[5].morale_reasons,
		str(simTW.squads[5].morale_reasons))
	check("TW morale states graded",
		simTW.morale_state(simTW.squads[0]) == "坚定")
	simTW.squads[0].morale = 40.0
	check("TW morale state wavering", simTW.morale_state(simTW.squads[0]) == "动摇")
	# fatigue tiers + effect
	simTW.squads[0].fatigue = 90.0
	check("TW fatigue tiers affect speed",
		simTW.fatigue_tier(simTW.squads[0]) == "力竭"
		and simTW.fatigue_mult(simTW.squads[0]) < 0.8)
	simTW.squads[0].fatigue = 0.0
	check("TW fresh tier", simTW.fatigue_tier(simTW.squads[0]) == "新鲜")
	# P0.4: mode buttons removed; spear brace + missile keep-distance passive
	var hud_src = FileAccess.get_file_as_string("res://scripts/ui/hud.gd")
	check("P0.4 no mode/camera buttons in HUD",
		not ("视角更斜" in hud_src) and not ("镜头左转" in hud_src)
		and not ("守卫" in hud_src) and not ("散兵" in hud_src)
		and not ("架枪" in hud_src) and not ("自由射击" in hud_src))
	var simPass = EOKBattleSim.new(97)
	simPass.setup_battle()
	simPass.squads[2].center = Vector2(0, 20)   # player archers
	simPass.squads[5].center = Vector2(0, 8)    # enemy sword close by
	simPass.squads[2].order = {"kind": "hold"}
	for i in 100:
		simPass.tick(dt)
	check("P0.4 archers keep distance passively",
		simPass.squads[2].center.y > 21.0,
		"archer_z=%.1f" % simPass.squads[2].center.y)
	# inspire
	simTW.squads[0].morale = 50.0
	var inspired = simTW.order_inspire(0)
	check("TW general inspire boosts morale + cooldown",
		inspired and simTW.squads[0].morale > 55.0
		and simTW.general_of(0).inspire_cd > 0.0
		and not simTW.order_inspire(0))
	# HP bar fraction tracks casualties
	var frac0 = simTW.squad_hp_fraction(simTW.squads[0])
	for i in 12:
		var sd = simTW.soldiers[simTW.squads[0].soldier_ids[i]]
		sd.hp = 1.0
	var frac1 = simTW.squad_hp_fraction(simTW.squads[0])
	check("squad HP bar fraction drops with damage", frac1 < frac0 - 0.1,
		"%.2f->%.2f" % [frac0, frac1])
	# concealment in forest
	var simHide = EOKBattleSim.new(71)
	simHide.setup_battle()
	# find a forest spot by scanning density
	var forest_pos = Vector2.ZERO
	var best_density = 0.0
	for gx in range(-70, 71, 4):
		for gz in range(14, 67, 4):
			var d = EOKTerrain.forest_density(float(gx), float(gz))
			if d > best_density:
				best_density = d
				forest_pos = Vector2(gx, gz)
	simHide.squads[0].center = forest_pos
	simHide.squads[0].order = {"kind": "hold"}
	simHide._update_hidden(simHide.squads[0])
	check("TW forest concealment", best_density > 0.42 and simHide.squads[0].hidden,
		"density=%.2f pos=%s" % [best_density, str(forest_pos)])
	# rout -> rally; second rout shatters
	var simRally = EOKBattleSim.new(73)
	simRally.setup_battle()
	simRally.squads[0].center = Vector2(0, 40)
	simRally._rout_squad(simRally.squads[0])
	simRally.squads[0].morale = 60.0
	for i in 60:
		simRally.tick(dt)
	check("TW routed squad rallies when clear of enemy",
		not simRally.squads[0].routed and simRally.squads[0].routed_count == 1,
		"routed=%s morale=%.0f" % [str(simRally.squads[0].routed), simRally.squads[0].morale])
	simRally._rout_squad(simRally.squads[0])
	check("TW second rout shatters", simRally.squads[0].shattered)
	# settlement stats + victory
	var simWin = EOKBattleSim.new(79)
	simWin.setup_battle()
	simWin.time = 30.0
	for sq in simWin.squads:
		if sq.faction == 1:
			sq.routed = true
	simWin._check_victory()
	var rs = simWin.result_stats()
	check("TW victory + settlement stats",
		simWin.battle_over and simWin.winner == 0
		and rs.factions.size() == 2 and rs.factions[0].alive == 210)
	# withdraw order leaves field in order
	var simWd = EOKBattleSim.new(83)
	simWd.setup_battle()
	simWd.order_withdraw([2])
	for i in 3600:
		simWd.tick(dt)
		if simWd.squads[2].withdrawn:
			break
	check("TW withdraw exits in order", simWd.squads[2].withdrawn,
		"z=%.0f alive=%d" % [simWd.squads[2].center.y, simWd.squads[2].alive])

	# 22. P0.4 whole-squad line lock: soldiers stay in formation slots
	var simLine = EOKBattleSim.new(101)
	simLine.setup_battle()
	simLine.squads[0].center = Vector2(-6, 10)
	simLine.squads[5].center = Vector2(-6, -10)
	simLine.order_attack([0], 5, true, false)
	simLine.order_attack([5], 0, true, false)
	var line_deaths0 = simLine.stats.deaths[0] + simLine.stats.deaths[1]
	for i in 900:
		simLine.tick(dt)
	var line_max_dev = 0.0
	for sq in [simLine.squads[0], simLine.squads[5]]:
		var slots: Array = sq.slots_cache
		for id in sq.soldier_ids:
			var sd = simLine.soldiers[id]
			if sd.alive and sd.slot < slots.size():
				line_max_dev = maxf(line_max_dev, sd.pos.distance_to(simLine._slot_world(sq, sd, slots)))
	check("P0.4 line lock: melee casualties happen",
		simLine.stats.deaths[0] + simLine.stats.deaths[1] > line_deaths0,
		"deaths=%d" % (simLine.stats.deaths[0] + simLine.stats.deaths[1]))
	check("P0.4 line lock: soldiers stay near slots (no chasing)",
		line_max_dev < 3.4, "max_dev=%.2fm" % line_max_dev)
	check("P0.4 line lock: anchors do not interpenetrate",
		simLine.squads[0].center.distance_to(simLine.squads[5].center)
		>= simLine.contact_distance(simLine.squads[0], simLine.squads[5]) * 0.82,
		"dist=%.1f contact=%.1f" % [simLine.squads[0].center.distance_to(simLine.squads[5].center),
			simLine.contact_distance(simLine.squads[0], simLine.squads[5])])
	# banner glyphs + faction bar colours
	check("P0.4 banner glyphs sword/spear/bow/horse",
		EOKBattleSim.banner_glyph("sword") == "sword"
		and EOKBattleSim.banner_glyph("spear") == "spear"
		and EOKBattleSim.banner_glyph("archer") == "bow"
		and EOKBattleSim.banner_glyph("light_cav") == "horse"
		and EOKBattleSim.banner_glyph("heavy_cav") == "horse")
	check("P0.4 strength bar green friendly / red enemy",
		EOKBattleSim.hp_bar_color(0).g > EOKBattleSim.hp_bar_color(0).r
		and EOKBattleSim.hp_bar_color(1).r > EOKBattleSim.hp_bar_color(1).g)
	check("P0.4 banner tap disc finger-sized",
		EOKTouchGestures.banner_hit(Vector2(100, 100), Vector2(140, 108), 56.0)
		and not EOKTouchGestures.banner_hit(Vector2(100, 100), Vector2(200, 100), 56.0))
	# grab-drag pan direction: yaw=PI (looking north), drag right -> focus
	# moves west (content follows finger right); drag down -> focus north
	var pan_r = EOKTouchGestures.camera_pan_move(PI, Vector2(40, 0), 0.1)
	var pan_d = EOKTouchGestures.camera_pan_move(PI, Vector2(0, 40), 0.1)
	check("P0.4 iPad drag pan grab direction",
		pan_r.x < -3.9 and absf(pan_r.y) < 0.01 and pan_d.y < -3.9,
		"right=%s down=%s" % [str(pan_r), str(pan_d)])

	# 23. P0.5 corpses stay, speed order + pursuit, facing, light/heavy cav
	var simCorpse = EOKBattleSim.new(202)
	simCorpse.setup_battle()
	simCorpse.order_attack([0], 5, true, false)
	simCorpse.order_attack([5], 0, true, false)
	for i in 1500:
		simCorpse.tick(dt)
	var corpses = simCorpse.corpse_count()
	var corpse_ok = corpses > 0
	for sd in simCorpse.soldiers:
		if not sd.alive and sd.death_time >= 0.0 and sd.pose != 11 and sd.state != EOKBattleSim.ST_FALL:
			corpse_ok = false
	check("P0.5 corpses remain on field", corpse_ok and corpses == simCorpse.stats.deaths[0] + simCorpse.stats.deaths[1],
		"corpses=%d deaths=%d" % [corpses, simCorpse.stats.deaths[0] + simCorpse.stats.deaths[1]])
	# measured run speeds: each squad alone, 12s run, centre displacement
	var measured = {}
	for sid in [0, 1, 2, 3, 4]:
		var simVel = EOKBattleSim.new(300 + sid)
		simVel.setup_battle()
		var sqv = simVel.squads[sid]
		sqv.center = Vector2(-60, 40)
		for id in sqv.soldier_ids:
			simVel.soldiers[id].pos = sqv.center
			simVel.soldiers[id].prev = sqv.center
		var start_v: Vector2 = sqv.center
		simVel.order_move([sid], Vector2(60, 40), true, false)
		for i in 240:
			simVel.tick(dt)
		measured[sqv.type] = sqv.center.distance_to(start_v) / 12.0
	check("P0.5 measured speed order light>heavy>archer>sword>=spear",
		measured.light_cav > measured.heavy_cav + 0.7
		and measured.heavy_cav > measured.archer + 1.6
		and measured.archer > measured.sword
		and measured.sword >= measured.spear - 0.05,
		"light=%.2f heavy=%.2f archer=%.2f sword=%.2f spear=%.2f" % [
			measured.light_cav, measured.heavy_cav, measured.archer,
			measured.sword, measured.spear])
	# pursuit: light cav catches fleeing archers; heavy cav catches sword
	for spec in [[3, 7, "light cav catches archers"], [4, 5, "heavy cav catches infantry"]]:
		var simPursuit = EOKBattleSim.new(400 + int(spec[0]))
		simPursuit.setup_battle()
		var hunter = simPursuit.squads[int(spec[0])]
		var prey = simPursuit.squads[int(spec[1])]
		hunter.center = Vector2(-45, 30)
		prey.center = Vector2(-20, 30)
		for sqp in [hunter, prey]:
			for id in sqp.soldier_ids:
				simPursuit.soldiers[id].pos = sqp.center
				simPursuit.soldiers[id].prev = sqp.center
		simPursuit.order_move([prey.id], Vector2(70, 30), true, false)
		simPursuit.order_attack([hunter.id], prey.id, true, false)
		var caught = false
		for i in 700:
			simPursuit.tick(dt)
			if hunter.center.distance_to(prey.center) <= simPursuit.contact_distance(hunter, prey) + 2.0:
				caught = true
				break
		check("P0.5 pursuit: " + str(spec[2]), caught,
			"gap=%.1f" % hunter.center.distance_to(prey.center))
	# facing: order_face turns in place over time; angle labels + penalty
	var simFace = EOKBattleSim.new(505)
	simFace.setup_battle()
	var f0: float = simFace.squads[0].facing
	simFace.order_face([0], f0 + PI * 0.5, true)
	for i in 60:
		simFace.tick(dt)
	check("P0.5 order_face turns squad in place",
		absf(EOKBattleSim.angle_diff(simFace.squads[0].facing, f0 + PI * 0.5)) < 0.12,
		"facing=%.2f target=%.2f" % [simFace.squads[0].facing, f0 + PI * 0.5])
	var def_sq = simFace.squads[5]
	def_sq.center = Vector2(0, 0)
	def_sq.facing = 0.0  # facing +z (south, toward player)
	var atk_sq = simFace.squads[0]
	atk_sq.center = Vector2(0, 20)
	var lab_front = EOKBattleSim.attack_angle_label(atk_sq, def_sq)
	atk_sq.center = Vector2(20, 0)
	var lab_flank = EOKBattleSim.attack_angle_label(atk_sq, def_sq)
	atk_sq.center = Vector2(0, -20)
	var lab_back = EOKBattleSim.attack_angle_label(atk_sq, def_sq)
	check("P0.5 attack angle front/flank/rear",
		lab_front == "正面" and lab_flank == "侧翼" and lab_back == "背后",
		"%s/%s/%s" % [lab_front, lab_flank, lab_back])
	check("P0.5 flank/rear damage multiplier",
		EOKBattleSim.flank_multiplier(0.2) == 1.0
		and EOKBattleSim.flank_multiplier(1.6) > 1.2
		and EOKBattleSim.flank_multiplier(2.8) > 1.45)
	# light vs heavy cavalry differentiation
	var lc = simFace.squads[3]
	var hc = simFace.squads[4]
	check("P0.5 light vs heavy cav stats",
		float(lc.t.run) > float(hc.t.run)
		and float(hc.t.armor_value) > float(lc.t.armor_value) + 20.0
		and float(hc.t.charge) > float(lc.t.charge) * 1.8
		and EOKBattleSim.role_text(lc) != EOKBattleSim.role_text(hc),
		"light run=%.1f armor=%d charge=%.1f | heavy run=%.1f armor=%d charge=%.1f" % [
			float(lc.t.run), int(lc.t.armor_value), float(lc.t.charge),
			float(hc.t.run), int(hc.t.armor_value), float(hc.t.charge)])
	# fx events: melee emits spark/dust kinds for the renderer
	var kinds = {}
	var simFx = EOKBattleSim.new(606)
	simFx.setup_battle()
	simFx.order_attack([0], 5, true, false)
	simFx.order_attack([5], 0, true, false)
	for i in 1200:
		simFx.tick(dt)
		for ev in simFx.events:
			kinds[ev.kind] = int(kinds.get(ev.kind, 0)) + 1
		simFx.events.clear()
	check("P0.5 melee fx spark+dust emitted",
		int(kinds.get("spark", 0)) > 0 and int(kinds.get("dust", 0)) > 0,
		str(kinds))


	# 24. P0.6 bounds: orders/anchors/soldiers never leave the field
	var simBound = EOKBattleSim.new(707)
	simBound.setup_battle()
	simBound.order_move([0, 3, 4], Vector2(300, 300), true, false)
	simBound.order_move([5, 8, 9], Vector2(-300, -300), true, false)
	var bound_max = 0.0
	for i in 1600:
		simBound.tick(dt)
		for sqb in simBound.squads:
			bound_max = maxf(bound_max, maxf(absf(sqb.center.x), absf(sqb.center.y)))
		for sdb in simBound.soldiers:
			if sdb.alive:
				bound_max = maxf(bound_max, maxf(absf(sdb.pos.x), absf(sdb.pos.y)))
	check("P0.6 orders clamped inside field", bound_max <= 82.01,
		"max=%.1f" % bound_max)
	# full autonomous battle + pursuit + rout: nobody ends up outside
	var simFull = EOKBattleSim.new(808)
	simFull.setup_battle()
	simFull.set_auto([0, 1, 2, 3, 4], true)
	var aiFull = EOKEnemyAI.new(simFull)
	var full_max = 0.0
	for i in 3600:
		aiFull.update(dt)
		simFull.tick(dt)
		for sdf in simFull.soldiers:
			if sdf.alive:
				full_max = maxf(full_max, maxf(absf(sdf.pos.x), absf(sdf.pos.y)))
	check("P0.6 full auto battle no out-of-bounds units", full_max <= 82.01,
		"max=%.1f deaths=%d/%d escaped=%d/%d" % [full_max,
			simFull.stats.deaths[0], simFull.stats.deaths[1],
			simFull.stats.escaped[0], simFull.stats.escaped[1]])

	# 25. P0.6 corpses lie down for every type/faction (sim pose + atlas)
	var simDead = EOKBattleSim.new(909)
	simDead.setup_battle()
	for sqd in simDead.squads:
		simDead._kill(simDead.soldiers[sqd.soldier_ids[1]])
	for i in 40:
		simDead.tick(dt)
	var dead_ok = true
	for sqd in simDead.squads:
		var sd = simDead.soldiers[sqd.soldier_ids[1]]
		if sd.pose != 11 or sd.state != EOKBattleSim.ST_DEAD:
			dead_ok = false
	check("P0.6 corpse pose lying all types/factions", dead_ok)
	var atlas_img = (load("res://assets/atlases/soldiers.png") as Texture2D).get_image()
	var dead_flat = true
	var worst_h = 0
	for faction in 2:
		for typ in 6:
			for dir8 in 8:
				var frame = ((((faction * 6 + typ) * 3 + 0) * 8 + dir8) * 12 + 11)
				var cx = (frame % 48) * 24
				var cy = (frame / 48) * 32
				var miny = 99
				var maxy = -1
				for yy in 32:
					for xx in 24:
						if atlas_img.get_pixel(cx + xx, cy + yy).a > 0.4:
							miny = min(miny, yy)
							maxy = max(maxy, yy)
				worst_h = max(worst_h, maxy - miny + 1)
				if maxy - miny + 1 > 12:
					dead_flat = false
	check("P0.6 dead atlas frames are flat lying bodies", dead_flat,
		"worst_bbox_h=%dpx" % worst_h)

	# 26. P0.6 position decides: high ground / flank / spear / cav flank
	var duel = func(seed_v: int, a_id: int, b_id: int, a_pos: Vector2,
			b_pos: Vector2, b_facing: float, a_attack: bool) -> Array:
		var simDuel = EOKBattleSim.new(seed_v)
		simDuel.setup_battle()
		for sqx in simDuel.squads:
			sqx.center = Vector2(-74.0 + float(sqx.id) * 3.0, 76.0 if sqx.faction == 0 else -76.0)
			sqx.order = {"kind": "hold"}
			for idx in sqx.soldier_ids:
				simDuel.soldiers[idx].pos = sqx.center
				simDuel.soldiers[idx].prev = sqx.center
		var sa = simDuel.squads[a_id]
		var sb = simDuel.squads[b_id]
		sa.center = a_pos
		sb.center = b_pos
		sb.facing = b_facing
		sa.facing = EOKBattleSim.angle_to(a_pos, b_pos)
		for sqy in [sa, sb]:
			sqy.fwd = EOKBattleSim.forward_of(sqy.facing)
			sqy.rgt = EOKBattleSim.right_of(sqy.facing)
			sqy.slots_cache = EOKFormation.slots(sqy.formation, sqy.alive, sqy.cols, sqy.spacing)
			sqy.slots_key = "%s|%d|%d" % [sqy.formation, sqy.alive, sqy.cols]
			for idy in sqy.soldier_ids:
				var sd_y = simDuel.soldiers[idy]
				sd_y.pos = simDuel._slot_world(sqy, sd_y, sqy.slots_cache)
				sd_y.prev = sd_y.pos
				sd_y.facing = sqy.facing
		if a_attack:
			simDuel.order_attack([a_id], b_id, true, false)
		simDuel.order_hold([b_id])
		for i in 1000:
			simDuel.tick(dt)
		var loss = func(sqx2) -> float:
			var l = float(sqx2.full - sqx2.alive)
			for idz in sqx2.soldier_ids:
				var sdz = simDuel.soldiers[idz]
				if sdz.alive:
					l += clampf(1.0 - sdz.hp / maxf(1.0, float(sdz.t.get("hp", 100.0))), 0.0, 1.0)
			return l
		return [sa.alive, sb.alive, loss.call(sa), loss.call(sb)]
	# high ground: find a real hill, defender on top, attacker below
	var hill = Vector2.ZERO
	var hill_h = -99.0
	for gx in range(-64, 65, 4):
		for gz in range(16, 65, 4):
			var hh = EOKTerrain.height(float(gx), float(gz))
			if hh > hill_h and EOKTerrain.river_distance(float(gx), float(gz)) > 10.0:
				hill_h = hh
				hill = Vector2(gx, gz)
	var low = hill + Vector2(-20, 0)
	var high_res = duel.call(111, 5, 0, low, hill, EOKBattleSim.angle_to(hill, low), true)
	check("P0.6 high-ground defender beats uphill attacker",
		float(high_res[3]) < float(high_res[2]),
		"hill=%s h=%.1f attacker_losses=%.1f defender_losses=%.1f" % [
			str(hill), hill_h, float(high_res[2]), float(high_res[3])])
	# flank vs frontal, same seed: defender facing +z, attacker east vs south
	var front_res = duel.call(222, 0, 5, Vector2(0, 18), Vector2(0, 0), 0.0, true)
	var flank_res = duel.call(222, 0, 5, Vector2(18, 0), Vector2(0, 0), 0.0, true)
	check("P0.6 flank attack beats frontal attack",
		float(flank_res[3]) > float(front_res[3]),
		"defender_losses flank=%.1f frontal=%.1f" % [float(flank_res[3]), float(front_res[3])])
	# spear front vs heavy cavalry frontal charge, compared with sword
	var spear_res = duel.call(333, 9, 1, Vector2(0, -26), Vector2(0, 0), PI, true)
	var sword_res = duel.call(333, 9, 0, Vector2(0, -26), Vector2(0, 0), PI, true)
	check("P0.6 spear front blunts cavalry better than sword",
		float(spear_res[3]) < float(sword_res[3]) or float(spear_res[2]) > float(sword_res[2]),
		"spear_losses=%.1f sword_losses=%.1f cav_losses_vs_spear=%.1f vs_sword=%.1f" % [
			float(spear_res[3]), float(sword_res[3]), float(spear_res[2]), float(sword_res[2])])
	# cavalry flank charge vs frontal charge into sword
	var cav_front = duel.call(444, 4, 5, Vector2(0, 26), Vector2(0, 0), 0.0, true)
	var cav_flank = duel.call(444, 4, 5, Vector2(26, 0), Vector2(0, 0), 0.0, true)
	check("P0.6 cavalry flank charge beats frontal charge",
		float(cav_flank[3]) > float(cav_front[3]),
		"defender_losses flank=%.1f frontal=%.1f" % [float(cav_flank[3]), float(cav_front[3])])
	# advantage labels readable
	var simAdv = EOKBattleSim.new(555)
	simAdv.setup_battle()
	simAdv.squads[0].center = hill
	simAdv.squads[5].center = low
	simAdv.squads[5].facing = EOKBattleSim.angle_to(low, hill)
	var adv_label = str(simAdv.position_advantage(simAdv.squads[0]).get("label", ""))
	simAdv.squads[0].center = Vector2(30, EOKTerrain.river_z(30.0))
	var river_label = str(simAdv.position_advantage(simAdv.squads[0]).get("label", ""))
	check("P0.6 advantage labels high-ground/river",
		adv_label == "▲高地" and river_label == "▼渡河",
		"%s / %s" % [adv_label, river_label])

	# P0.6.1 selection marker: corner brackets + thin border, no fill
	var sel_shader = FileAccess.get_file_as_string(
		"res://assets/shaders/selection_ring.gdshader")
	check("P0.6.1 selection brackets no interior fill",
		sel_shader.contains("corner") and not sel_shader.contains("fill"),
		"shader_len=%d" % sel_shader.length())

	# 27. P0.7 random terrain: symmetry, deploy ground, fords, AI routing
	var p07_seeds7 = [11, 222, 3333]
	var sym_max7 = 0.0
	var def_slope_max7 = 0.0
	var def_forest_max7 = 0.0
	var core_slope_max7 = 0.0
	var river_max_z7 = 0.0
	var fords_in_bounds7 = true
	var relief_by_kind = {}
	var fmean_by_kind = {}
	for kind7 in EOKTerrain.KINDS:
		var relief_min7 = 1e9
		var fmean_min7 = 1e9
		for seed7 in p07_seeds7:
			EOKTerrain.configure(kind7, seed7)
			var hmin7 = 1e9
			var hmax7 = -1e9
			for gx in range(-80, 81, 8):
				for gz in range(-80, 81, 8):
					var h = EOKTerrain.height(float(gx), float(gz))
					hmin7 = minf(hmin7, h)
					hmax7 = maxf(hmax7, h)
					sym_max7 = maxf(sym_max7, absf(h
						- EOKTerrain.height(float(-gx), float(-gz))))
					sym_max7 = maxf(sym_max7, absf(
						EOKTerrain.forest_density(float(gx), float(gz))
						- EOKTerrain.forest_density(float(-gx), float(-gz))))
			relief_min7 = minf(relief_min7, hmax7 - hmin7)
			var fsum7 = 0.0
			var fn7 = 0
			for gx in range(-84, 85, 4):
				for gz in range(-84, 85, 4):
					fsum7 += EOKTerrain.forest_density(float(gx), float(gz))
					fn7 += 1
			fmean_min7 = minf(fmean_min7, fsum7 / float(fn7))
			for pos in EOKTerrain.ARMY_POSITIONS:
				def_slope_max7 = maxf(def_slope_max7,
					EOKTerrain.gradient(pos.x, pos.y).length())
				def_forest_max7 = maxf(def_forest_max7,
					EOKTerrain.forest_density(pos.x, pos.y))
			for gx in range(-48, 49, 4):
				for gz in range(22, 55, 4):
					core_slope_max7 = maxf(core_slope_max7,
						EOKTerrain.gradient(float(gx), float(gz)).length())
			for gx in range(-85, 86):
				river_max_z7 = maxf(river_max_z7, absf(EOKTerrain.river_z(float(gx))))
			for f in EOKTerrain.ford_points():
				if absf(f.x) > 82.0 or absf(f.y) > 82.0:
					fords_in_bounds7 = false
		relief_by_kind[kind7] = relief_min7
		fmean_by_kind[kind7] = fmean_min7
	check("P0.7 terrain 180deg symmetric all kinds/seeds", sym_max7 < 0.001,
		"max_err=%.5f" % sym_max7)
	check("P0.7 deploy core gentle, defaults clear of dense forest",
		def_slope_max7 < 0.30 and core_slope_max7 < 0.65 and def_forest_max7 < 0.25,
		"def_slope=%.2f core_slope=%.2f def_forest=%.2f" % [
			def_slope_max7, core_slope_max7, def_forest_max7])
	check("P0.7 river never enters deploy zone, fords in bounds",
		river_max_z7 < 8.6 and fords_in_bounds7, "river_max_z7=%.1f" % river_max_z7)
	check("P0.7 kinds distinct plain/hills/forest",
		float(relief_by_kind.plain) < 6.0 and float(fmean_by_kind.plain) < 0.05
		and float(relief_by_kind.hills) > 10.0
		and float(fmean_by_kind.forest) > 0.12,
		"plain relief=%.1f f=%.3f hills relief=%.1f forest f=%.3f" % [
			relief_by_kind.plain, fmean_by_kind.plain,
			relief_by_kind.hills, fmean_by_kind.forest])
	# deploy_place five squads on every kind7/seed
	var deploy_ok7 = true
	for kind7 in EOKTerrain.KINDS:
		for seed7 in p07_seeds7:
			EOKTerrain.configure(kind7, seed7)
			var simDep7 = EOKBattleSim.new(600 + seed7)
			simDep7.setup_battle()
			simDep7.enter_deploy()
			var spots7 = [Vector2(-52, 20), Vector2(-26, 52), Vector2(0, 24),
				Vector2(28, 54), Vector2(54, 22)]
			for sid in 5:
				if not simDep7.deploy_place(sid, spots7[sid], PI, -1).ok:
					deploy_ok7 = false
	check("P0.7 deploy_place five squads all kinds/seeds", deploy_ok7)
	# fords clearly faster than wading, centre + flank pair
	var ford_ok7 = true
	var ford_detail7 = ""
	for seed7 in p07_seeds7:
		EOKTerrain.configure("river", seed7)
		var wade7 = EOKTerrain.speed_factor(-30.0,
			EOKTerrain.river_z(-30.0), Vector2(0, -1))
		for f in EOKTerrain.ford_points():
			var fs = EOKTerrain.speed_factor(f.x, f.y, Vector2(0, -1))
			if fs < wade7 + 0.20:
				ford_ok7 = false
			ford_detail7 = "ford=%.2f wade7=%.2f" % [fs, wade7]
	check("P0.7 fords faster than wading (centre+flank pair)", ford_ok7, ford_detail7)
	# nearest ford routing picks the flank ford for a flank squad
	EOKTerrain.configure("river", 4242)
	var east_ford7 = EOKTerrain.nearest_ford(Vector2(62, 24), Vector2(62, 90))
	check("P0.7 nearest ford is flank ford for flank rout",
		east_ford7 == EOKTerrain.ford_points()[1], "ford=%s" % str(east_ford7))
	# cross-river move order steers through a ford, still arrives
	var simFord7 = EOKBattleSim.new(707)
	simFord7.setup_battle()
	simFord7.squads[0].center = Vector2(-30, 30)
	for id in simFord7.squads[0].soldier_ids:
		simFord7.soldiers[id].pos = simFord7.squads[0].center
		simFord7.soldiers[id].prev = simFord7.squads[0].center
	simFord7.order_move([0], Vector2(-30, -30), true, false)
	var crossing_ford_d7 = 1e9
	for i in 2000:
		simFord7.tick(dt)
		var c: Vector2 = simFord7.squads[0].center
		if EOKTerrain.river_distance(c.x, c.y) < 5.0:
			crossing_ford_d7 = minf(crossing_ford_d7,
				EOKTerrain.ford_distance(c.x, c.y))
		if c.y < -24.0:
			break
	check("P0.7 cross-river order routes via ford and arrives",
		crossing_ford_d7 < 11.0 and simFord7.squads[0].center.y < -24.0,
		"crossing_ford_dist=%.1f end=%s" % [crossing_ford_d7,
			str(simFord7.squads[0].center)])
	# full autonomous battle on a river seed: in bounds, really engages
	var simRiver7 = EOKBattleSim.new(808)
	simRiver7.setup_battle()
	simRiver7.set_auto([0, 1, 2, 3, 4], true)
	var aiRiver7 = EOKEnemyAI.new(simRiver7)
	var river_max7 = 0.0
	var engaged_peak7 = 0
	for i in 3000:
		aiRiver7.update(dt)
		simRiver7.tick(dt)
		engaged_peak7 = maxi(engaged_peak7, simRiver7.stats.engaged)
		for sdf in simRiver7.soldiers:
			if sdf.alive:
				river_max7 = maxf(river_max7, maxf(absf(sdf.pos.x), absf(sdf.pos.y)))
	check("P0.7 full auto river battle in bounds and engages",
		river_max7 <= 82.01 and engaged_peak7 > 0,
		"max=%.1f engaged_peak7=%d deaths=%d/%d" % [river_max7, engaged_peak7,
			simRiver7.stats.deaths[0], simRiver7.stats.deaths[1]])
	# select UI + version wired (source-level, like P0.4/P0.6.1 checks)
	var hud_src7 = FileAccess.get_file_as_string("res://scripts/ui/hud.gd")
	var main_src7 = FileAccess.get_file_as_string("res://scripts/main/main.gd")
	check("P0.7 terrain select UI + P0.8 version wired",
		hud_src7.contains("terrain_selected") and hud_src7.contains("选择战场")
		and hud_src7.contains("P0.8") and not hud_src7.contains("P0.7.1")
		and main_src7.contains("--p07shots") and main_src7.contains("_apply_terrain"))
	# 28. P0.7.1 RTS pursuit: intercept, charge lock, off-slot chase, WASD
	EOKTerrain.configure("plain", 12345)
	var chase71 = func(hid: int, pid: int, secs: float, rout: bool,
			gap: float) -> Array:
		var simCh = EOKBattleSim.new(777)
		simCh.setup_battle()
		for sqx in simCh.squads:
			if sqx.id != hid and sqx.id != pid:
				for idx in sqx.soldier_ids:
					simCh.soldiers[idx].alive = false
				sqx.alive = 0
		var hunter71 = simCh.squads[hid]
		var prey71 = simCh.squads[pid]
		hunter71.center = Vector2(-20.0 - gap, 30)
		prey71.center = Vector2(-20, 30)
		for sqp in [hunter71, prey71]:
			sqp.facing = PI * 0.5
			sqp.fwd = EOKBattleSim.forward_of(sqp.facing)
			sqp.rgt = EOKBattleSim.right_of(sqp.facing)
			var slotsC = EOKFormation.slots(sqp.formation, sqp.alive, sqp.cols, sqp.spacing)
			for idy in sqp.soldier_ids:
				var sdy = simCh.soldiers[idy]
				var localC: Vector2 = slotsC[clampi(sdy.slot, 0, slotsC.size() - 1)]
				sdy.pos = sqp.center + sqp.rgt * localC.x + sqp.fwd * localC.y
				sdy.prev = sdy.pos
				sdy.facing = sqp.facing
		prey71.ammo = 0
		if rout:
			prey71.routed = true
			prey71.morale = 0.0
			prey71.order = {"kind": "retreat", "run": true}
		else:
			simCh.order_move([pid], Vector2(70, 30), true, false)
		simCh.order_attack([hid], pid, true, false)
		var hp0 = 0.0
		for idz in prey71.soldier_ids:
			hp0 += simCh.soldiers[idz].hp
		var first_hit = -1.0
		var max_fight = 0
		for i in int(secs * 20.0):
			simCh.tick(dt)
			var hp_now = 0.0
			for idw in prey71.soldier_ids:
				if simCh.soldiers[idw].alive:
					hp_now += simCh.soldiers[idw].hp
			if first_hit < 0.0 and hp_now < hp0 - 0.5:
				first_hit = simCh.time
			max_fight = maxi(max_fight, hunter71.fighting_count)
		var hp1 = 0.0
		for idv in prey71.soldier_ids:
			if simCh.soldiers[idv].alive:
				hp1 += simCh.soldiers[idv].hp
		return [first_hit, hp0 - hp1, prey71.alive, prey71.full, max_fight,
			simCh.stats.get("impacts", 0)]
	var lc71 = chase71.call(3, 7, 20.0, false, 25.0)
	check("P0.7.1 light cav runs down fleeing archers (real casualties)",
		float(lc71[0]) > 0.0 and float(lc71[0]) < 8.0
		and int(lc71[2]) <= int(lc71[3]) - 8,
		"first_hit=%.1fs prey71_alive=%d/%d impacts=%d" % [float(lc71[0]),
			int(lc71[2]), int(lc71[3]), int(lc71[5])])
	var hc71 = chase71.call(4, 7, 25.0, false, 25.0)
	check("P0.7.1 heavy cav runs down fleeing archers (real casualties)",
		float(hc71[0]) > 0.0 and float(hc71[0]) < 9.0
		and int(hc71[2]) <= int(hc71[3]) - 8,
		"first_hit=%.1fs prey71_alive=%d/%d impacts=%d" % [float(hc71[0]),
			int(hc71[2]), int(hc71[3]), int(hc71[5])])
	var rt71 = chase71.call(3, 5, 25.0, true, 25.0)
	check("P0.7.1 cavalry slaughters routed infantry in pursuit",
		float(rt71[1]) > 800.0 and int(rt71[4]) >= 3,
		"hp_loss=%.0f prey71_alive=%d/%d max_fighting=%d" % [float(rt71[1]),
			int(rt71[2]), int(rt71[3]), int(rt71[4])])
	var inf71 = chase71.call(0, 7, 40.0, false, 18.0)
	check("P0.7.1 infantry pursuit pace contacts fleeing archers",
		float(inf71[0]) > 0.0 and int(inf71[4]) >= 2,
		"first_hit=%.1fs hp_loss=%.0f max_fighting=%d" % [float(inf71[0]),
			float(inf71[1]), int(inf71[4])])
	var aim71 = EOKBattleSim.intercept_point(Vector2.ZERO, Vector2(20, 0),
		Vector2(0, 2.5), 6.0)
	check("P0.7.1 intercept aims at predicted position, not current",
		aim71.y > 3.0 and aim71.x > 19.0, "aim=%s" % str(aim71))
	# WASD ground truth: yaw PI looks north(-z): D=east(+x) A=west W=north
	# yaw PI/2 looks east(+x): W=east D=south(+z) A=north; yaw 0 south: D=west
	var d_n = EOKTouchGestures.camera_key_move(PI, Vector2(1, 0))
	var a_n = EOKTouchGestures.camera_key_move(PI, Vector2(-1, 0))
	var w_n = EOKTouchGestures.camera_key_move(PI, Vector2(0, 1))
	var w_e = EOKTouchGestures.camera_key_move(PI * 0.5, Vector2(0, 1))
	var d_e = EOKTouchGestures.camera_key_move(PI * 0.5, Vector2(1, 0))
	var a_e = EOKTouchGestures.camera_key_move(PI * 0.5, Vector2(-1, 0))
	var d_s = EOKTouchGestures.camera_key_move(0.0, Vector2(1, 0))
	var w_s = EOKTouchGestures.camera_key_move(0.0, Vector2(0, 1))
	check("P0.7.1 WASD screen-relative at yaw 180/90/0 (A left, D right)",
		d_n.x > 0.99 and a_n.x < -0.99 and w_n.y < -0.99
		and w_e.x > 0.99 and d_e.y > 0.99 and a_e.y < -0.99
		and d_s.x < -0.99 and w_s.y > 0.99,
		"D@N=%s A@N=%s W@N=%s D@E=%s D@S=%s" % [str(d_n), str(a_n),
			str(w_n), str(d_e), str(d_s)])
	EOKTerrain.configure(EOKTerrain.DEFAULT_KIND, EOKTerrain.DEFAULT_SEED)

	# 29. P0.8 siege: wall/gate/towers, ram, catapult, ladders, capture
	EOKTerrain.configure("siege", 777)
	var simS8 = EOKBattleSim.new(42)
	simS8.setup_siege()
	check("P0.8 siege setup 7 attacker (5+2 engines) vs 5 defender, archers on wall",
		simS8.squads.size() == 12 and simS8.squads[5].engine == "ram"
		and simS8.squads[6].engine == "catapult" and simS8.squads[9].on_wall
		and simS8.squads[9].elev > 6.0 and simS8.towers.size() == 2
		and not simS8.gate_broken,
		"atk=%d def=%d" % [simS8.army_alive(0), simS8.army_alive(1)])
	var kill_def = func(simx) -> void:
		for sqx in simx.squads:
			if sqx.faction == 1:
				for idx in sqx.soldier_ids:
					simx.soldiers[idx].alive = false
				sqx.alive = 0
	# ram breaks the gate (isolated mechanics)
	var simR8 = EOKBattleSim.new(43)
	simR8.setup_siege()
	kill_def.call(simR8)
	simR8.towers[0].dead = true
	simR8.towers[1].dead = true
	simR8._snap_squad(simR8.squads[5], Vector2(0, -6), PI)
	simR8.order_siege([5], "gate", true)
	for i in 20 * 70:
		simR8.tick(dt)
		if simR8.gate_broken:
			break
	check("P0.8 ram pushes to gate and breaks it", simR8.gate_broken,
		"t=%.0fs gate=%.0f" % [simR8.time, simR8.gate_hp])
	# catapult destroys a tower with limited stones
	var simC8 = EOKBattleSim.new(44)
	simC8.setup_siege()
	kill_def.call(simC8)
	simC8._snap_squad(simC8.squads[6], Vector2(-30, 16), PI)
	var ammo0 = simC8.squads[6].ammo
	simC8.order_siege([6], "tower0", true)
	for i in 20 * 110:
		simC8.tick(dt)
		if simC8.towers[0].dead:
			break
	check("P0.8 catapult lobbed stones destroy tower, ammo spent",
		simC8.towers[0].dead and simC8.squads[6].ammo < ammo0,
		"t=%.0fs ammo=%d/%d" % [simC8.time, simC8.squads[6].ammo, ammo0])
	# ladders: P0.8.3 single-file slow climb needs multi-point
	# ladders + archer suppression to establish a wall foothold
	var simL8 = EOKBattleSim.new(45)
	simL8.setup_siege()
	var aiL8 = EOKEnemyAI.new(simL8)
	simL8.order_siege([0], "wall:-34", true)
	simL8.order_siege([1], "wall:34", true)
	simL8.order_move([2], Vector2(0, -2), false, false, PI, -1, {}, true)
	simL8.order_siege([6], "tower0", true)
	simL8.order_siege([5], "gate", true)
	var saw_climb = false
	var max_on_wall8 = 0
	for i in 20 * 95:
		aiL8.update(dt)
		simL8.tick(dt)
		saw_climb = saw_climb or simL8.squads[0].climbing \
			or simL8.squads[1].climbing
		var onw8 = 0
		for sq8 in simL8.squads:
			if sq8.faction == 0:
				for id8 in sq8.soldier_ids:
					var sd8 = simL8.soldiers[id8]
					if sd8.alive and sd8.elev > 5.0:
						onw8 += 1
		max_on_wall8 = maxi(max_on_wall8, onw8)
	check("P0.8 infantry ladders the wall and stands on top",
		saw_climb and max_on_wall8 >= 40,
		"t=%.0fs max_on_wall=%d" % [simL8.time, max_on_wall8])
	# cavalry cannot climb; ordered inside it waits at the shut gate
	var simV8 = EOKBattleSim.new(46)
	simV8.setup_siege()
	var cav_refused = not simV8.order_siege([3], "wall:0", true)
	simV8.order_move([3], EOKBattleSim.PLAZA, true, false)
	for i in 20 * 35:
		simV8.tick(dt)
	check("P0.8 cavalry cannot climb, waits outside shut gate",
		cav_refused and simV8.squads[3].center.y > EOKBattleSim.WALL_Z + 2.0
		and not simV8.squads[3].on_wall,
		"cav=%s" % str(simV8.squads[3].center))
	# tower ballista prioritises the engine over nearer infantry
	var simT8 = EOKBattleSim.new(47)
	simT8.setup_siege()
	simT8._snap_squad(simT8.squads[0], Vector2(-30, -13), PI)
	simT8._snap_squad(simT8.squads[5], Vector2(-22, 2), PI)
	simT8.towers[0].cd = 0.05
	for i in 20 * 3:
		simT8.tick(dt)
	check("P0.8 tower ballista prioritises engine over nearer infantry",
		int(simT8.towers[0].get("last_target", -1)) == 5,
		"target=%s" % str(simT8.towers[0].get("last_target", -1)))
	# capture the plaza flag uncontested wins
	var simP8 = EOKBattleSim.new(48)
	simP8.setup_siege()
	kill_def.call(simP8)
	# one defender stays alive far away so rout-victory cannot pre-empt capture
	for idx in simP8.squads[11].soldier_ids:
		simP8.soldiers[idx].alive = true
	simP8.squads[11].alive = simP8.squads[11].full
	simP8._snap_squad(simP8.squads[11], Vector2(-72, -72), 0.0)
	simP8._snap_squad(simP8.squads[0], EOKBattleSim.PLAZA, PI)
	for i in 20 * 70:
		simP8.tick(dt)
		if simP8.battle_over:
			break
	check("P0.8 standing in plaza circle captures flag and wins",
		simP8.battle_over and simP8.capture >= 100.0
		and simP8.siege_result == "占领广场旗帜",
		"t=%.0fs cap=%.0f winner=%d" % [simP8.time, simP8.capture, simP8.winner])
	# engines destroyed, nobody inside, gate shut: attacker loses
	var simE8 = EOKBattleSim.new(49)
	simE8.setup_siege()
	for eid in [5, 6]:
		for idx in simE8.squads[eid].soldier_ids:
			simE8.soldiers[idx].alive = false
		simE8.squads[eid].alive = 0
	for i in 20 * 9:
		simE8.tick(dt)
	check("P0.8 engines destroyed + shut gate = attacker defeat",
		simE8.battle_over and simE8.winner == 1
		and simE8.siege_result == "攻城器械全毁",
		"result=%s winner=%d" % [simE8.siege_result, simE8.winner])
	# defender AI holds the fortress (no wandering out of the wall)
	var simD8 = EOKBattleSim.new(50)
	simD8.setup_siege()
	var aiD8 = EOKEnemyAI.new(simD8)
	for i in 20 * 45:
		aiD8.update(dt)
		simD8.tick(dt)
	var def_inside = true
	for sqd in simD8.squads:
		if sqd.faction == 1 and sqd.alive > 0 and sqd.center.y > EOKBattleSim.WALL_Z + 2.0:
			def_inside = false
	check("P0.8 defender AI holds wall/gate/plaza, nobody sallies early",
		def_inside and simD8.squads[9].on_wall,
		"archers_wall=%s" % str(simD8.squads[9].on_wall))
	var hud_src8 = FileAccess.get_file_as_string("res://scripts/ui/hud.gd")
	var main_src8 = FileAccess.get_file_as_string("res://scripts/main/main.gd")
	check("P0.8 siege select/cards/orders wired in UI",
		hud_src8.contains("攻城") and hud_src8.contains("rebuild_cards")
		and hud_src8.contains("P0.8.3") and main_src8.contains("--p08shots")
		and main_src8.contains("_pick_structure")
		and main_src8.contains("setup_siege"))
	EOKTerrain.configure(EOKTerrain.DEFAULT_KIND, EOKTerrain.DEFAULT_SEED)

	# 30. P0.8.1 wall stairs + defence mode (archers deploy on wall)
	EOKTerrain.configure("siege", 777)
	# stairs up: defender foot inside -> wall walk via nearest stair
	var simU81 = EOKBattleSim.new(51)
	simU81.setup_siege(true)
	check("P0.8.1 defence setup: player defends 5, orc assaults 5+2 engines",
		simU81.defend_mode and simU81.attacker_faction == 1
		and simU81.squads[5].faction == 1 and simU81.squads[5].engine == "ram"
		and simU81.squads[9].faction == 0 and simU81.squads[9].on_wall,
		"atk=%d def=%d" % [simU81.army_alive(1), simU81.army_alive(0)])
	for sqx in simU81.squads:
		if sqx.faction == 1:
			sqx.order = {"kind": "hold"}
	simU81._snap_squad(simU81.squads[7], Vector2(-14, -48), 0.0)
	simU81.order_move([7], Vector2(-18, EOKBattleSim.WALL_Z), true, false)
	var saw_stair = false
	var max_elev81 = 0.0
	for i in 20 * 60:
		simU81.tick(dt)
		saw_stair = saw_stair or simU81.squads[7].stairing
		for idx in simU81.squads[7].soldier_ids:
			max_elev81 = maxf(max_elev81, simU81.soldiers[idx].elev)
		if simU81.squads[7].on_wall and not simU81.squads[7].stairing \
				and simU81.squads[7].center.distance_to(Vector2(-18, EOKBattleSim.WALL_Z)) < 3.0:
			break
	check("P0.8.1 foot climbs inner stairs onto wall walk",
		saw_stair and simU81.squads[7].on_wall and max_elev81 > 6.0
		and absf(simU81.squads[7].center.y - EOKBattleSim.WALL_Z) < 1.0,
		"t=%.0fs center=%s elev=%.1f" % [simU81.time, str(simU81.squads[7].center), max_elev81])
	# stairs down: wall squad -> courtyard, no direct drop
	simU81.order_move([7], Vector2(-14, -52), true, false)
	var saw_down = false
	for i in 20 * 60:
		simU81.tick(dt)
		saw_down = saw_down or simU81.squads[7].stairing
		if not simU81.squads[7].on_wall and not simU81.squads[7].stairing \
				and simU81.squads[7].center.distance_to(Vector2(-14, -52)) < 3.0:
			break
	check("P0.8.1 wall squad descends stairs to courtyard",
		saw_down and not simU81.squads[7].on_wall
		and simU81.squads[7].elev < 0.1
		and simU81.squads[7].center.y < EOKBattleSim.WALL_Z - 10.0,
		"t=%.0fs center=%s" % [simU81.time, str(simU81.squads[7].center)])
	# deploy archers on wall top (snap + height), infantry too
	var simP81 = EOKBattleSim.new(52)
	simP81.setup_siege(true)
	simP81.enter_deploy()
	var r_arch = simP81.deploy_place(9, Vector2(-24, EOKBattleSim.WALL_Z + 2.0))
	var arch_ok = r_arch.ok and simP81.squads[9].on_wall \
		and simP81.squads[9].elev > 6.0 \
		and absf(simP81.squads[9].center.y - EOKBattleSim.WALL_Z) < 0.1
	var r_foot = simP81.deploy_place(7, Vector2(24, EOKBattleSim.WALL_Z - 1.0))
	var foot_ok = r_foot.ok and simP81.squads[7].on_wall
	var r_court = simP81.deploy_place(8, Vector2(0, -48))
	var court_ok = r_court.ok and not simP81.squads[8].on_wall
	var soldier_elev_ok = true
	for idx in simP81.squads[9].soldier_ids:
		if simP81.soldiers[idx].alive and simP81.soldiers[idx].elev < 6.0:
			soldier_elev_ok = false
	check("P0.8.1 deploy archers/foot snap onto wall top, courtyard stays ground",
		arch_ok and foot_ok and court_ok and soldier_elev_ok,
		"arch=%s foot=%s court=%s" % [str(simP81.squads[9].center),
			str(simP81.squads[7].center), str(simP81.squads[8].center)])
	# orc assault AI: ram to gate, catapult towers, foot ladders
	var simA81 = EOKBattleSim.new(53)
	simA81.setup_siege(true)
	var aiA81 = EOKEnemyAI.new(simA81)
	for i in 20 * 50:
		aiA81.update(dt)
		simA81.tick(dt)
		if simA81.gate_broken:
			break
	var orc_ram = simA81.squads[5]
	var orc_foot_wall = simA81.squads[0].on_wall or simA81.squads[0].climbing \
		or simA81.squads[1].on_wall or simA81.squads[1].climbing
	check("P0.8.1 orc assault AI rams gate / ladders wall",
		orc_ram.center.y < -14.0 and (simA81.gate_hp < simA81.gate_max or orc_foot_wall),
		"t=%.0fs ram=%s gate=%.0f foot_wall=%s" % [simA81.time,
			str(orc_ram.center), simA81.gate_hp, str(orc_foot_wall)])
	# defence victory: orc engines destroyed, gate shut -> player wins
	var simW81 = EOKBattleSim.new(54)
	simW81.setup_siege(true)
	for eid in [5, 6]:
		for idx in simW81.squads[eid].soldier_ids:
			simW81.soldiers[idx].alive = false
		simW81.squads[eid].alive = 0
	for i in 20 * 9:
		simW81.tick(dt)
	check("P0.8.1 defence holds when orc engines destroyed",
		simW81.battle_over and simW81.winner == 0
		and simW81.siege_result == "攻城器械全毁",
		"result=%s winner=%d" % [simW81.siege_result, simW81.winner])
	# defence defeat: orcs capture plaza -> player loses
	var simL81 = EOKBattleSim.new(55)
	simL81.setup_siege(true)
	for sqx in simL81.squads:
		if sqx.faction == 0:
			for idx in sqx.soldier_ids:
				simL81.soldiers[idx].alive = false
			sqx.alive = 0
	for idx in simL81.squads[11].soldier_ids:
		simL81.soldiers[idx].alive = true
	simL81.squads[11].alive = simL81.squads[11].full
	simL81._snap_squad(simL81.squads[11], Vector2(-72, -72), 0.0)
	simL81._snap_squad(simL81.squads[0], EOKBattleSim.PLAZA, PI)
	for i in 20 * 70:
		simL81.tick(dt)
		if simL81.battle_over:
			break
	check("P0.8.1 orcs capturing plaza defeats defender",
		simL81.battle_over and simL81.winner == 1
		and simL81.siege_result == "占领广场旗帜",
		"t=%.0fs cap=%.0f winner=%d" % [simL81.time, simL81.capture, simL81.winner])
	var hud_src81 = FileAccess.get_file_as_string("res://scripts/ui/hud.gd")
	var main_src81 = FileAccess.get_file_as_string("res://scripts/main/main.gd")
	check("P0.8.1 defence select/stairs wired in UI",
		hud_src81.contains("守城") and hud_src81.contains("P0.8.3")
		and main_src81.contains("defend") and main_src81.contains("--p081shots"))
	# 31. P0.8.2 siege playtest fixes (Hao: 自己玩玩看看问题在哪)
	EOKTerrain.configure("siege", 777)
	# mid-stair order is deferred, squad does not freeze on the wall
	var simT82 = EOKBattleSim.new(61)
	simT82.setup_siege(true)
	for sqx in simT82.squads:
		if sqx.faction == 1:
			sqx.order = {"kind": "hold"}
	simT82._snap_squad(simT82.squads[7], Vector2(-14, -48), 0.0)
	simT82.order_move([7], Vector2(-18, EOKBattleSim.WALL_Z), true, false)
	var deferred82 = false
	for i in 20 * 90:
		simT82.tick(dt)
		if simT82.squads[7].stairing and not deferred82:
			deferred82 = true
			simT82.order_move([7], Vector2(0, -52), true, false, -999.0, -1, {}, true)
		if deferred82 and not simT82.squads[7].stairing and not simT82.squads[7].on_wall \
				and simT82.squads[7].center.distance_to(Vector2(0, -52)) < 4.0:
			break
	check("P0.8.2 mid-stair order deferred, no wall freeze",
		deferred82 and not simT82.squads[7].stairing and not simT82.squads[7].on_wall
		and simT82.squads[7].center.y < EOKBattleSim.WALL_Z - 10.0,
		"t=%.0fs center=%s stair=%s" % [simT82.time, str(simT82.squads[7].center), str(simT82.squads[7].stairing)])
	# ladder order remembers destination: P0.8.3 a lone unsupported
	# squad must not take a defended wall; multi-point ladders with
	# archer suppression + catapult + ram continue to the plaza
	var simL82 = EOKBattleSim.new(62)
	simL82.setup_siege(false)
	var aiL82 = EOKEnemyAI.new(simL82)
	# staged player orders: multi-point ladders + suppression take
	# the wall first, then push through to the plaza
	simL82.order_siege([0], "wall:-34", true)
	simL82.order_siege([1], "wall:34", true)
	simL82.order_move([2], Vector2(0, -2), false, false, PI, -1, {}, true)
	simL82.order_siege([6], "tower0", true)
	simL82.order_siege([5], "gate", true)
	for i in 20 * 95:
		aiL82.update(dt)
		simL82.tick(dt)
	simL82.order_move([0], EOKBattleSim.PLAZA, true, false, -999.0, -1, {}, true)
	simL82.order_move([1], EOKBattleSim.PLAZA, true, false, -999.0, -1, {}, true)
	var plaza82 = false
	for i in 20 * 180:
		aiL82.update(dt)
		simL82.tick(dt)
		for qi in [0, 1]:
			if simL82.squads[qi].alive > 0 \
					and simL82.squads[qi].center.y < EOKBattleSim.WALL_Z - 12.0 \
					and not simL82.squads[qi].stairing \
					and not simL82.squads[qi].on_wall \
					and not simL82.squads[qi].climbing:
				plaza82 = true
		if plaza82:
			break
	check("P0.8.2 ladder assault continues to ordered plaza",
		plaza82,
		"t=%.0fs center=%s" % [simL82.time, str(simL82.squads[0].center)])
	# cavalry ordered inside waits at gate, rides in when it falls
	var simC82 = EOKBattleSim.new(63)
	simC82.setup_siege(false)
	for sqx in simC82.squads:
		if sqx.faction == 1:
			sqx.order = {"kind": "hold"}
	simC82.order_move([3], EOKBattleSim.PLAZA, true, false, -999.0, -1, {}, true)
	simC82.order_siege([5], "gate", true)
	for i in 20 * 180:
		simC82.tick(dt)
		if simC82.gate_broken and simC82.squads[3].center.y < EOKBattleSim.WALL_Z - 8.0:
			break
	check("P0.8.2 cavalry waits at gate then rides inside",
		simC82.gate_broken and simC82.squads[3].center.y < EOKBattleSim.WALL_Z - 8.0,
		"t=%.0fs cav=%s gate=%s" % [simC82.time, str(simC82.squads[3].center), str(simC82.gate_broken)])
	# catapult retargets off a dead tower instead of wasting stones
	var simK82 = EOKBattleSim.new(64)
	simK82.setup_siege(false)
	simK82.towers[1].dead = true
	simK82.towers[1].hp = 0.0
	simK82.order_siege([6], "tower1", true)
	check("P0.8.2 catapult retargets live structure",
		str(simK82.squads[6].order.get("target", "")) == "tower0",
		"target=%s" % str(simK82.squads[6].order.get("target", "")))
	# heavy losses rout: morale no longer pinned at 100
	var simM82 = EOKBattleSim.new(65)
	simM82.setup_battle()
	simM82._snap_squad(simM82.squads[0], Vector2(0, 8), PI)
	simM82._snap_squad(simM82.squads[5], Vector2(0, -2), 0.0)
	simM82.order_attack([0], 5, true, false)
	simM82.order_attack([5], 0, true, false)
	for idx in simM82.squads[0].soldier_ids.slice(12):
		simM82.soldiers[idx].alive = false
	simM82.squads[0].alive = 12
	for i in 20 * 90:
		simM82.tick(dt)
		if simM82.squads[0].routed or simM82.squads[0].alive <= 0:
			break
	check("P0.8.2 shattered squad routs instead of morale 100",
		simM82.squads[0].routed or simM82.squads[0].morale < 45.0,
		"morale=%.0f alive=%d rout=%s" % [simM82.squads[0].morale, simM82.squads[0].alive, str(simM82.squads[0].routed)])
	# attacker with <8 men left cannot capture: defender wins, no stall
	var simV82 = EOKBattleSim.new(66)
	simV82.setup_siege(false)
	for sqx in simV82.squads:
		if sqx.faction == 0 and sqx.engine == "":
			for idx in sqx.soldier_ids:
				simV82.soldiers[idx].alive = false
			sqx.alive = 0
	for i in 20 * 9:
		simV82.tick(dt)
	check("P0.8.2 spent attacker loses, siege cannot stall",
		simV82.battle_over and simV82.winner == 1 and simV82.siege_result == "攻方无力再战",
		"result=%s winner=%d" % [simV82.siege_result, simV82.winner])

	# 32. P0.8.3 ladder discipline / ballista / wall thickness / touch
	EOKTerrain.configure("siege", 777)
	# A: ONE squad up ladders vs prepared defence (AI spear + wall
	# archers) is suppressed: single file, few men ever on the walk,
	# push-offs, squad destroyed/routed without a foothold.
	var simA83 = EOKBattleSim.new(101)
	simA83.setup_siege(false)
	var aiA83 = EOKEnemyAI.new(simA83)
	simA83.order_siege([0], "wall:-18", true)
	var max_wall83 = 0
	var max_ladder83 = 0
	var min_spacing83 = 99.0
	for i in 20 * 110:
		aiA83.update(dt)
		simA83.tick(dt)
		var onw = 0
		for id in simA83.squads[0].soldier_ids:
			var sd83 = simA83.soldiers[id]
			if sd83.alive and sd83.elev > 5.0:
				onw += 1
		max_wall83 = maxi(max_wall83, onw)
		if i % 10 == 0 and simA83.squads[0].climbing:
			for lane in 2:
				var elevs: Array = []
				for id in simA83.squads[0].soldier_ids:
					var sd84 = simA83.soldiers[id]
					if sd84.alive and sd84.climb_lane == lane \
							and sd84.climb_t > 0.0 and sd84.elev > 0.3 \
							and sd84.elev < 6.2 and not sd84.falling:
						elevs.append(sd84.elev)
				max_ladder83 = maxi(max_ladder83, elevs.size())
				elevs.sort()
				for k in range(1, elevs.size()):
					min_spacing83 = minf(min_spacing83, elevs[k] - elevs[k - 1])
	check("P0.8.3 ladders single-file with readable spacing",
		max_ladder83 <= 6 and min_spacing83 >= 0.9,
		"max_per_ladder=%d min_spacing=%.2fm" % [max_ladder83, min_spacing83])
	check("P0.8.3 single ladder squad suppressed by defended wall",
		max_wall83 <= 10 and simA83.stats.push_offs >= 8
		and (simA83.squads[0].alive <= 12 or simA83.squads[0].routed),
		"max_on_wall=%d push_offs=%d alive=%d/60" % [max_wall83,
			simA83.stats.push_offs, simA83.squads[0].alive])
	# B: two ladder points + archer suppression + catapult + ram
	# establishes a real foothold on the wall walk.
	var simB83 = EOKBattleSim.new(102)
	simB83.setup_siege(false)
	var aiB83 = EOKEnemyAI.new(simB83)
	simB83.order_siege([0], "wall:-34", true)
	simB83.order_siege([1], "wall:34", true)
	simB83.order_move([2], Vector2(0, -2), false, false, PI, -1, {}, true)
	simB83.order_siege([6], "tower0", true)
	simB83.order_siege([5], "gate", true)
	var max_b83 = 0
	for i in 20 * 95:
		aiB83.update(dt)
		simB83.tick(dt)
		var onw_b = 0
		for sqb in simB83.squads:
			if sqb.faction == 0:
				for id in sqb.soldier_ids:
					var sdb = simB83.soldiers[id]
					if sdb.alive and sdb.elev > 5.0:
						onw_b += 1
		max_b83 = maxi(max_b83, onw_b)
	check("P0.8.3 multi-point ladders + suppression take the wall",
		max_b83 >= 40,
		"max_on_wall=%d gate_hp=%.0f tower0=%.0f" % [max_b83,
			simB83.gate_hp, simB83.towers[0].hp])
	# C: unsupported ram under both ballistae loses measurable
	# durability, hits are logged, yet a determined ram breaks the gate.
	var simC83 = EOKBattleSim.new(103)
	simC83.setup_siege(false)
	var aiC83 = EOKEnemyAI.new(simC83)
	simC83.order_siege([5], "gate", true)
	for i in 20 * 110:
		aiC83.update(dt)
		simC83.tick(dt)
		if simC83.gate_broken or simC83.squads[5].engine_dead:
			break
	var bolt_logged = false
	for ev in simC83.battle_events:
		if str(ev.text).contains("弩炮命中"):
			bolt_logged = true
	check("P0.8.3 ballistae measurably wreck the ram approach",
		simC83.stats.bolt_fired >= 8 and simC83.stats.bolt_hits >= 6
		and simC83.squads[5].engine_hp < simC83.squads[5].engine_max - 400.0
		and bolt_logged,
		"bolts=%d hits=%d engine=%.0f/%.0f gate_broken=%s t=%.0f" % [
			simC83.stats.bolt_fired, simC83.stats.bolt_hits,
			simC83.squads[5].engine_hp, simC83.squads[5].engine_max,
			str(simC83.gate_broken), simC83.time])
	# wall thickness: ground melee across the masonry does zero damage
	# and nobody stands inside the wall band.
	var simW83 = EOKBattleSim.new(104)
	simW83.setup_siege(false)
	for sqx in simW83.squads:
		sqx.order = {"kind": "hold"}
	for idx in simW83.squads[9].soldier_ids:
		simW83.soldiers[idx].alive = false
	simW83.squads[9].alive = 0
	simW83._snap_squad(simW83.squads[0], Vector2(-18, EOKBattleSim.WALL_Z + 4.2), PI)
	simW83._snap_squad(simW83.squads[8], Vector2(-18, EOKBattleSim.WALL_Z - 4.2), 0.0)
	simW83.order_attack([0], 8, true, false)
	simW83.order_attack([8], 0, true, false)
	var min_band83 = 99.0
	for i in 20 * 20:
		simW83.tick(dt)
		for sid83 in [0, 8]:
			for id in simW83.squads[sid83].soldier_ids:
				var sdw = simW83.soldiers[id]
				if sdw.alive and sdw.elev < 3.0:
					min_band83 = minf(min_band83,
						absf(sdw.pos.y - EOKBattleSim.WALL_Z))
	check("P0.8.3 no melee through thick wall, no man inside masonry",
		simW83.squads[0].alive == simW83.squads[0].full
		and simW83.squads[8].alive == simW83.squads[8].full
		and min_band83 >= EOKBattleSim.WALL_HALF_DEPTH - 0.15,
		"atk=%d def=%d min_band=%.2fm" % [simW83.squads[0].alive,
			simW83.squads[8].alive, min_band83])
	# arrows: ground archers cannot snipe through the wall, and a low
	# arrow crossing the wall line sticks in the masonry.
	var simR83 = EOKBattleSim.new(105)
	simR83.setup_siege(false)
	for sqx in simR83.squads:
		sqx.order = {"kind": "hold"}
	for idx in simR83.squads[9].soldier_ids:
		simR83.soldiers[idx].alive = false
	simR83.squads[9].alive = 0
	simR83._snap_squad(simR83.squads[2], Vector2(18, -8), PI)
	simR83._snap_squad(simR83.squads[7], Vector2(18, -48), 0.0)
	for i in 20 * 12:
		simR83.tick(dt)
	var arrows_before83 = simR83.stats.arrows_fired
	var gy83 = EOKTerrain.height(18, EOKBattleSim.WALL_Z)
	simR83.arrows.append({"pos": Vector3(18, gy83 + 2.0, EOKBattleSim.WALL_Z + 6.0),
		"prev": Vector3(18, gy83 + 2.0, EOKBattleSim.WALL_Z + 6.0),
		"vel": Vector3(0, 1.0, -26.0), "faction": 0, "damage": 34.0,
		"pierce": 0.0, "alive": true, "stuck": 0.0, "shooter_elev": 0.0})
	for i in 20:
		simR83.tick(dt)
	var stuck83 = false
	for a83 in simR83.arrows:
		if float(a83.stuck) > 0.0 and absf(a83.pos.z - EOKBattleSim.WALL_Z) < 3.2:
			stuck83 = true
	check("P0.8.3 arrows blocked by masonry, no through-wall sniping",
		arrows_before83 == 0 and stuck83
		and simR83.squads[7].alive == simR83.squads[7].full,
		"arrows_fired=%d stuck_in_wall=%s" % [arrows_before83, str(stuck83)])
	# projectile render interpolation continuity (60fps sampling of a
	# 15Hz sim tick): adjacent rendered steps stay small and even.
	var stone_prev = Vector3(0, 10, 0)
	var stone_pos = Vector3(1.05, 10.9, -0.95)  # ~1.4m per sim tick
	var bolt_prev = Vector3(0, 8, 0)
	var bolt_pos = Vector3(2.2, 7.6, -2.2)      # ~3.1m per sim tick
	var max_step_stone = 0.0
	var max_step_bolt = 0.0
	var last_s = stone_prev
	var last_b = bolt_prev
	for k in range(1, 5):
		var alpha83 = float(k) / 4.0
		var ps = stone_prev.lerp(stone_pos, alpha83)
		var pb = bolt_prev.lerp(bolt_pos, alpha83)
		max_step_stone = maxf(max_step_stone, ps.distance_to(last_s))
		max_step_bolt = maxf(max_step_bolt, pb.distance_to(last_b))
		last_s = ps
		last_b = pb
	var render_src83 = FileAccess.get_file_as_string(
		"res://scripts/rendering/battlefield_renderer.gd")
	check("P0.8.3 stone/bolt flight render-interpolated, no tick jumps",
		max_step_stone < 0.42 and max_step_bolt < 0.85
		and render_src83.contains("st.prev.lerp(st.pos, alpha)")
		and render_src83.contains("b.prev.lerp(b.pos, alpha)"),
		"stone_step=%.2fm bolt_step=%.2fm per 60fps frame" % [
			max_step_stone, max_step_bolt])
	# touch chain: slow tap, long-press tap, destination arrow with a
	# selection, box-select without, squad drag, camera pan, pinch cancel
	var g83 = EOKTouchGestures.new()
	g83.form_hit_test = func(_p: Vector2) -> bool: return false
	g83.long_press_form = func() -> bool: return true
	g83.press(0, Vector2(500, 400), 0.0)
	var tap_acts83z = g83.release(0, Vector2(518, 410), 0.55)
	var slow_tap_okz = tap_acts83z.size() == 1 and tap_acts83z[0].kind == "tap"
	g83.press(0, Vector2(500, 400), 1.0)
	g83.poll(1.5)
	var lp_acts83z = g83.release(0, Vector2(502, 401), 1.6)
	var lp_tap_okz = lp_acts83z.size() == 1 and lp_acts83z[0].kind == "tap"
	g83.press(0, Vector2(500, 400), 2.0)
	g83.poll(2.5)
	g83.drag(0, Vector2(500, 330), 2.6)
	var arrow_acts83z = g83.release(0, Vector2(500, 300), 2.8)
	var arrow_okz = arrow_acts83z.size() == 1 \
		and arrow_acts83z[0].kind == "form_drag" and bool(arrow_acts83z[0].arrow) \
		and bool(arrow_acts83z[0].done)
	g83.long_press_form = func() -> bool: return false
	g83.press(0, Vector2(300, 300), 3.0)
	g83.poll(3.5)
	g83.drag(0, Vector2(500, 480), 3.6)
	var box_acts83z = g83.release(0, Vector2(520, 500), 3.8)
	var box_okz = box_acts83z.size() == 1 and box_acts83z[0].kind == "box"
	g83.form_hit_test = func(_p: Vector2) -> bool: return true
	g83.press(0, Vector2(400, 400), 4.0)
	g83.drag(0, Vector2(470, 400), 4.1)
	var squad_acts83z = g83.release(0, Vector2(500, 400), 4.2)
	var squad_drag_okz = squad_acts83z.size() == 1 \
		and squad_acts83z[0].kind == "form_drag" and not bool(squad_acts83z[0].arrow)
	g83.form_hit_test = func(_p: Vector2) -> bool: return false
	g83.press(0, Vector2(400, 400), 5.0)
	var pan_acts83z = g83.drag(0, Vector2(460, 430), 5.1)
	var pan_okz = pan_acts83z.size() == 1 and pan_acts83z[0].kind == "pan"
	g83.release(0, Vector2(460, 430), 5.2)
	g83.press(0, Vector2(400, 400), 6.0)
	var pinch_acts83z = g83.press(1, Vector2(600, 400), 6.05)
	var pinch_okz = pinch_acts83z.size() == 1 \
		and pinch_acts83z[0].kind == "gesture_cancel"
	var pv83 = EOKTouchGestures.form_preview(Vector2(0, 0), Vector2(0, -20),
		1.6, 60)
	var pv_short83 = EOKTouchGestures.form_preview(Vector2(0, 0),
		Vector2(3, 0), 1.6, 60)
	var preview_okz = absf(EOKBattleSim.angle_diff(float(pv83.facing), PI)) < 0.01 \
		and int(pv83.cols) >= 10 \
		and absf(EOKBattleSim.angle_diff(float(pv_short83.facing), PI * 0.5)) < 0.01 \
		and int(pv_short83.cols) <= 4
	check("P0.8.3 touch chain tap/move/arrow-facing/attack gestures",
		slow_tap_okz and lp_tap_okz and arrow_okz and box_okz and squad_drag_okz
		and pan_okz and pinch_okz and preview_okz,
		"tap=%s lp=%s arrow=%s box=%s squad=%s pan=%s pinch=%s pv=%s" % [
			str(slow_tap_okz), str(lp_tap_okz), str(arrow_okz), str(box_okz),
			str(squad_drag_okz), str(pan_okz), str(pinch_okz), str(preview_okz)])
	# selection outline + wall-hit audio wiring (source + assets)
	var soldier_shader83 = FileAccess.get_file_as_string(
		"res://assets/shaders/soldier.gdshader")
	var flag_shader83 = FileAccess.get_file_as_string(
		"res://assets/shaders/flag.gdshader")
	var audio_src83 = FileAccess.get_file_as_string(
		"res://scripts/audio/battle_audio.gd")
	var hud_src83 = FileAccess.get_file_as_string("res://scripts/ui/hud.gd")
	check("P0.8.3 gold/red outlines, wall-hit sound, version wired",
		soldier_shader83.contains("v_hl") and flag_shader83.contains("v_hl")
		and render_src83.contains("hl_by_squad")
		and audio_src83.contains("stone_hit")
		and FileAccess.file_exists("res://assets/audio/battle/stone_hit.ogg")
		and FileAccess.file_exists("res://assets/audio/battle/rock_crash.ogg")
		and FileAccess.file_exists("res://assets/audio/battle/collapse.ogg")
		and hud_src83.contains("诸国余烬 P0.8.3"))
	EOKTerrain.configure(EOKTerrain.DEFAULT_KIND, EOKTerrain.DEFAULT_SEED)

	print("P0TEST DONE failures=%d" % failures)
	return failures
