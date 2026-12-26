class_name EOKEnemyAI
extends RefCounted
## Battlefield AI with a readable battle plan (P0.2, Hao: "毫无逻辑"):
##  Phase 0 DEPLOY  (0-10s): hold the far bank, archers shoot, cavalry waits.
##  Phase 1 ADVANCE: infantry line crosses at the ford/shallows in line,
##                   spearmen guard the flanks of the line, archers follow
##                   behind at shooting range, cavalry screens the wings.
##  Phase 2 ENGAGE:  infantry attacks the nearest enemy infantry; wolf
##                   riders swing wide only once the lines are locked and
##                   hunt missile troops; heavy wolf riders charge a flank
##                   that is already engaged, never a fresh spear front.
##  Fallback: a squad below 35% strength or morale < 30 pulls back toward
##            its own archers to regroup instead of feeding itself in.
## Same movement/combat rules as the player, no cheats. Decisions ~1 Hz.

var sim: EOKBattleSim
var timer = 0.0
var phase = 0

const DEPLOY_SECONDS := 10.0

func _init(p_sim: EOKBattleSim) -> void:
	sim = p_sim

func update(dt: float) -> void:
	if sim.phase == "deploy":
		return  # P0.3: nobody moves until Hao presses 开始战斗
	timer -= dt
	if timer > 0.0:
		return
	timer = 1.0
	if phase == 0 and sim.time >= DEPLOY_SECONDS:
		phase = 1
	for sq in sim.squads:
		# enemy army always AI; player squads only with autonomous battle
		# on and not manually taken over (same rules both sides)
		var controlled = sq.faction == 1 or (sq.auto and not sq.auto_paused)
		if not controlled or sq.alive <= 0 or sq.routed:
			continue
		if sim.siege:
			_siege(sq)
			continue
		# fallback / regroup beats every other plan
		if sq.alive < sq.full * 0.35 or sq.morale < 30.0:
			if not sq.engaged and sq.order.kind != "move":
				var home = Vector2(sq.center.x * 0.6, 38.0 if sq.faction == 0 else -38.0)
				if sq.center.distance_to(home) > 8.0:
					sim.order_move([sq.id], home, true, false, 0.0)
			elif sq.engaged and sq.morale < 22.0:
				sim.order_retreat([sq.id])
			continue
		# general inspires when nearby friends waver
		if sq.is_general and sq.inspire_cd <= 0.0:
			for osq in sim.squads:
				if osq.faction == sq.faction and osq.alive > 0 \
						and osq.morale < 45.0 \
						and sq.center.distance_to(osq.center) < 38.0:
					sim.order_inspire(sq.faction)
					break
		match sq.type:
			"archer", "crossbow":
				_missile(sq)  # P0.4: keeping distance is passive now
			"light_cav", "heavy_cav":
				_cavalry(sq)
			_:
				_infantry(sq)


## P0.8 siege AI. Defender: archers hold the wall, spear plugs the
## gate, sword + heavy wolves guard the plaza, light wolves sally
## through their own gate at the engines once the ram is close (or
## counter-charge through a broken gate). Attacker (autonomous):
## ram to gate, catapult on towers, foot ladders, cavalry waits for
## the breach then rides for the plaza. Nobody wanders out of role.
func _siege(sq) -> void:
	if sq.faction == sim.defender_faction():
		match sq.type:
			"archer", "crossbow":
				var wall_foe_a = _attacker_on_wall()
				if sq.on_wall and wall_foe_a != null \
						and _attacker_men_on_wall() >= 26 \
						and sq.center.distance_to(wall_foe_a.center) < 20.0:
					# P0.8.3: archers hold the parapet and shoot climbers;
					# only a real foothold (26+ men up) drives them down
					if sq.order.kind not in ["stairs", "move"]:
						sim.order_move([sq.id], Vector2(sq.center.x, -52.0), true, false)
				elif sq.on_wall:
					if sq.order.kind != "hold":
						sim.order_hold([sq.id])
				elif wall_foe_a == null and sq.order.kind not in ["stairs", "move"]:
					# P0.8.1: climb the inner stairs back onto the wall
					sim.order_move([sq.id],
						Vector2(clampf(sq.center.x, -48.0, 48.0),
						EOKBattleSim.WALL_Z), true, false)
			"spear":
				# P0.8.2 endgame sally: nothing inside/on wall, gate open,
				# only engines/archers outside -> go finish them (no stall)
				if sim.gate_broken and _attacker_inside() == null and _attacker_on_wall() == null:
					var prey2 = _nearest_engine()
					if prey2 == null:
						for osq in sim.squads:
							if osq.faction == sim.attacker_faction and osq.alive > 0 and not osq.routed:
								prey2 = osq
								break
					if prey2 != null:
						if not (sq.order.kind == "attack" and int(sq.order.target_squad) == prey2.id):
							sim.order_attack([sq.id], prey2.id, true, false)
						return
				# P0.8.3: ladders up -> spearmen man the wall walk above
				# them and meet climbers at the parapet many-on-one
				var climber = _attacker_climbing()
				if climber != null:
					if not sq.on_wall:
						if sq.order.kind != "stairs":
							sim.order_move([sq.id],
								Vector2(clampf(climber.ladder_x, -56.0, 56.0),
								EOKBattleSim.WALL_Z), true, false)
						return
					if absf(sq.center.x - climber.ladder_x) > 5.0 \
							and sq.order.kind != "move":
						sim.order_move([sq.id],
							Vector2(clampf(climber.ladder_x, -56.0, 56.0),
							EOKBattleSim.WALL_Z), true, false)
					elif sq.order.kind == "move" \
							and absf(sq.center.x - climber.ladder_x) <= 5.0:
						sim.order_hold([sq.id])
					return
				var wall_foe = _attacker_on_wall()
				if wall_foe != null and not sq.on_wall:
					if not (sq.order.kind == "attack" and int(sq.order.target_squad) == wall_foe.id) \
							and sq.order.kind != "stairs":
						sim.order_attack([sq.id], wall_foe.id, true, false)
					return
				if wall_foe != null and sq.on_wall:
					if not (sq.order.kind == "attack" and int(sq.order.target_squad) == wall_foe.id):
						sim.order_attack([sq.id], wall_foe.id, true, false)
					return
				var inside = _attacker_inside()
				if inside != null and sq.center.distance_to(inside.center) < 30.0:
					if not (sq.order.kind == "attack" and int(sq.order.target_squad) == inside.id):
						sim.order_attack([sq.id], inside.id, true, false)
				elif sq.center.distance_to(Vector2(0, -41)) > 5.0 and sq.order.kind != "move":
					sim.order_move([sq.id], Vector2(0, -41), false, false, 0.0)
				elif sq.order.kind == "move":
					sim.order_hold([sq.id])
			"light_cav":
				var engine = _nearest_engine()
				# P0.8.2 endgame sally: no attacker inside/on wall and
				# only engines/archers left outside -> ride out and finish
				if _attacker_inside() == null and _attacker_on_wall() == null:
					var prey = engine
					if prey == null:
						for osq in sim.squads:
							if osq.faction == sim.attacker_faction and osq.alive > 0 and not osq.routed:
								prey = osq
								break
					if prey != null and sim.gate_broken:
						if not (sq.order.kind == "attack" and int(sq.order.target_squad) == prey.id):
							sim.order_attack([sq.id], prey.id, true, false)
						return
				var ram_close = engine != null and engine.center.y < -16.0 and sim.gate_hp < sim.gate_max * 0.30
				if sim.gate_broken or ram_close:
					var tgt = engine if engine != null else _nearest_player_squad(sq)
					if tgt != null and not (sq.order.kind == "attack" and int(sq.order.target_squad) == tgt.id):
						sim.order_attack([sq.id], tgt.id, true, false)
				elif sq.order.kind not in ["hold", "idle"]:
					sim.order_hold([sq.id])
			_:  # sword + heavy wolves: plaza guard / counterattack inside
				var wall_foe2 = _attacker_on_wall()
				# P0.8.3: a second ladder point or a growing foothold pulls
				# the sword reserve up to the wall; one ladder is the
				# spearmen's fight, the plaza stays guarded otherwise
				if wall_foe2 != null and sq.engine == "" and not sq.mounted \
						and (_attacker_men_on_wall() >= 16
						or _attacker_climbing() != null
						and absf(_attacker_climbing().ladder_x - wall_foe2.ladder_x) > 14.0):
					if not (sq.order.kind == "attack" and int(sq.order.target_squad) == wall_foe2.id) \
							and sq.order.kind != "stairs":
						sim.order_attack([sq.id], wall_foe2.id, true, false)
					return
				var inside2 = _attacker_inside()
				if inside2 != null:
					if not (sq.order.kind == "attack" and int(sq.order.target_squad) == inside2.id):
						sim.order_attack([sq.id], inside2.id, true, false)
				elif sq.center.distance_to(EOKBattleSim.PLAZA) > 16.0 and sq.order.kind != "move":
					sim.order_move([sq.id], EOKBattleSim.PLAZA + Vector2(10.0 if sq.mounted else -10.0, 2.0), false, false, 0.0)
				elif sq.order.kind == "move":
					sim.order_hold([sq.id])
		return
	# autonomous attacker
	if sq.engine == "ram":
		if sq.engine_dead:
			return
		if not sim.gate_broken and sq.order.kind != "siege":
			sim.order_siege([sq.id], "gate")
		return
	if sq.engine == "catapult":
		if sq.engine_dead:
			return
		# P0.8.2: never re-order a dry catapult (event spam) or a dead
		# tower; walk the target list tower -> tower -> gate.
		if sq.ammo > 0 and sq.order.kind != "siege":
			var tw = ""
			if not sim.towers[0].dead:
				tw = "tower0"
			elif not sim.towers[1].dead:
				tw = "tower1"
			elif not sim.gate_broken:
				tw = "gate"
			if tw != "":
				sim.order_siege([sq.id], tw)
		return
	if sq.mounted:
		if sim.gate_broken:
			if sq.center.distance_to(EOKBattleSim.PLAZA) > 13.0 and sq.order.kind != "move":
				sim.order_move([sq.id], EOKBattleSim.PLAZA, true, false)
		elif sq.order.kind not in ["hold", "idle", "move"]:
			sim.order_hold([sq.id])
		return
	if sq.type in ["archer", "crossbow"]:
		if sq.ammo <= 0 and not sq.on_wall:
			# P0.8.2: dry archers join the assault instead of idling
			if sq.order.kind != "move":
				sim.order_move([sq.id], EOKBattleSim.PLAZA, true, false)
			return
		# shoot the wall from outside tower range edge
		var stand = Vector2(sq.center.x, -2.0)
		if sq.center.y > 4.0 and sq.order.kind != "move":
			sim.order_move([sq.id], stand, false, false, PI)
		elif sq.order.kind == "move" and sq.center.y <= 4.0:
			sim.order_hold([sq.id])
		return
	# foot: ladder the wall, then fight for the plaza
	if sq.on_wall:
		var foe = _nearest_player_squad(sq)
		if foe != null and foe.on_wall:
			if not (sq.order.kind == "attack" and int(sq.order.target_squad) == foe.id):
				sim.order_attack([sq.id], foe.id, true, false)
		elif sq.order.kind != "move":
			sim.order_move([sq.id], EOKBattleSim.PLAZA, true, false)
	elif not sq.climbing and sq.order.kind != "siege":
		if sim.gate_broken:
			sim.order_move([sq.id], EOKBattleSim.PLAZA, true, false)
		else:
			sim.order_siege([sq.id], "wall:%d" % int(clampf(sq.center.x, -48.0, 48.0)))

## P0.8.3: squad with ladders up against the wall (defenders must man
## the parapet above it before the first men top out).
func _attacker_climbing():
	for osq in sim.squads:
		if osq.faction == sim.attacker_faction and osq.alive > 0 \
				and not osq.routed and osq.climbing:
			return osq
	return null

## Attacker men actually standing on the wall walk right now.
func _attacker_men_on_wall() -> int:
	var n = 0
	for osq in sim.squads:
		if osq.faction != sim.attacker_faction or osq.alive <= 0:
			continue
		for id in osq.soldier_ids:
			var sd = sim.soldiers[id]
			if sd.alive and sd.elev > 5.0:
				n += 1
	return n

func _attacker_on_wall():
	for osq in sim.squads:
		if osq.faction == sim.attacker_faction and osq.alive > 0 \
				and not osq.routed and osq.on_wall:
			return osq
	return null

func _attacker_inside():
	var best = null
	var best_d = 1e9
	for osq in sim.squads:
		if osq.faction != sim.attacker_faction or osq.alive <= 0 or osq.routed:
			continue
		if osq.center.y < EOKBattleSim.WALL_Z - 2.0 and not osq.on_wall:
			var d = osq.center.distance_to(EOKBattleSim.PLAZA)
			if d < best_d:
				best_d = d
				best = osq
	return best

func _nearest_engine():
	var best = null
	var best_d = 1e9
	for osq in sim.squads:
		if osq.faction == sim.attacker_faction and osq.engine != "" and osq.alive > 0 and not osq.routed:
			var d = osq.center.distance_to(Vector2(0, EOKBattleSim.WALL_Z))
			if d < best_d:
				best_d = d
				best = osq
	return best

func _infantry(sq) -> void:
	# P0.4: spear anti-cavalry brace is passive, no mode toggle
	var nearest = _nearest_player_infantry(sq)
	if nearest == null:
		return
	var dist: float = sq.center.distance_to(nearest.center)
	if phase == 0 and sq.faction == 1:
		if sq.order.kind != "hold":
			sim.order_hold([sq.id])
		return
	# P0.5 flank: if a friend already pins the target frontally and we
	# are not engaged, swing to its side instead of queueing behind.
	if nearest.engaged and not sq.engaged and dist < 42.0:
		var side = 1.0 if sq.center.x >= nearest.center.x else -1.0
		var flank_pt = nearest.center + Vector2(side * (sim.squad_width(nearest) * 0.5 + 7.0), 0)
		if sq.center.distance_to(flank_pt) > 9.0 and sq.order.kind != "attack":
			sim.order_move([sq.id], flank_pt, true, false)
			return
	if sq.order.kind == "attack" and int(sq.order.target_squad) == int(nearest.id):
		return
	if dist > 34.0:
		# advance in line: keep own x lane, stop short, dress the line,
		# then attack. Spearmen stay on their flank lane (guard duty).
		var lane_x = sq.center.x
		var home_sign = 1.0 if sq.faction == 0 else -1.0
		var stop = Vector2(lane_x, nearest.center.y + home_sign * 30.0)
		if sq.center.distance_to(stop) > 5.0:
			if sq.order.kind != "move":
				sim.order_move([sq.id], stop, false, false, PI if sq.faction == 0 else 0.0)
			return
	sim.order_attack([sq.id], int(nearest.id), dist > 22.0, false)

func _missile(sq) -> void:
	sim.set_free_fire([sq.id], true)
	var nearest = _nearest_player_squad(sq)
	if nearest == null:
		return
	var dist: float = sq.center.distance_to(nearest.center)
	if phase == 0 and sq.faction == 1:
		if sq.order.kind != "hold":
			sim.order_hold([sq.id])
		return
	# stay behind the infantry line at shooting range
	var hs = 1.0 if sq.faction == 0 else -1.0
	var line_z = sq.center.y
	var found_line = false
	for osq in sim.squads:
		if osq.faction == sq.faction and osq.type in ["sword", "spear"] and osq.alive > 0:
			# front-most infantry = smallest home-sign z
			if not found_line or osq.center.y * hs < line_z * hs:
				line_z = osq.center.y
				found_line = true
	var desired = Vector2(sq.center.x,  # keep deployed lane, don't pull back
		hs * maxf((line_z + hs * 15.0) * hs, 6.0))
	if dist < 18.0:
		desired = sq.center + (sq.center - nearest.center).normalized() * 16.0
		sim.order_move([sq.id], desired, true, false)
	elif sq.center.distance_to(desired) > 9.0:
		sim.order_move([sq.id], desired, false, false, PI if sq.faction == 0 else 0.0)
	elif sq.order.kind == "move":
		sim.order_hold([sq.id])

func _cavalry(sq) -> void:
	var prey = _missile_prey(sq)
	var nearest = _nearest_player_squad(sq)
	if nearest == null:
		return
	if phase == 0 and sq.faction == 1:
		if sq.order.kind != "hold":
			sim.order_hold([sq.id])
		return
	# wait on the wing until the infantry lines are locked, then strike
	var lines_locked = false
	for osq in sim.squads:
		if osq.faction == sq.faction and osq.type in ["sword", "spear"] and osq.engaged:
			lines_locked = true
	var side = 1.0 if sq.center.x >= 0.0 else -1.0
	var chs = 1.0 if sq.faction == 0 else -1.0
	if not lines_locked:
		# screen from the deployed wing position (respect manual layout)
		var screen = Vector2(sq.center.x, chs * 14.0)
		if sq.center.distance_to(screen) > 8.0 and sq.order.kind != "move":
			sim.order_move([sq.id], screen, false, false, PI if sq.faction == 0 else 0.0)
		return
	var target = prey if prey != null else nearest
	# heavy wolf riders: charge an engaged flank, never a fresh spear front
	if sq.type == "heavy_cav":
		var flank = _engaged_flank_target(sq)
		if flank != null:
			target = flank
	if sq.order.kind == "attack" and int(sq.order.target_squad) == int(target.id):
		return
	var td: float = sq.center.distance_to(target.center)
	if td > 36.0 and not sq.engaged:
		var wp = Vector2(side * 54.0, target.center.y + chs * 4.0)
		if sq.center.distance_to(wp) > 11.0:
			sim.order_move([sq.id], wp, true, false)
			return
	sim.order_attack([sq.id], int(target.id), true, false)

func _engaged_flank_target(sq):
	var best = null
	var best_d = 1e9
	for osq in sim.squads:
		if osq.faction == sq.faction or osq.alive <= 0 or not osq.engaged:
			continue
		if osq.type == "spear":
			continue  # never charge a spear front head-on
		var d: float = sq.center.distance_to(osq.center)
		if d < best_d:
			best_d = d
			best = osq
	return best

func _nearest_player_infantry(sq):
	var best = null
	var best_d = 1e9
	for osq in sim.squads:
		if osq.faction == sq.faction or osq.alive <= 0:
			continue
		if osq.hidden and sq.center.distance_to(osq.center) > 19.0:
			continue  # concealed in forest: AI does not know they are there
		var d: float = sq.center.distance_to(osq.center)
		if osq.type in ["archer", "crossbow"]:
			d += 26.0
		elif osq.mounted:
			d += 14.0
		if d < best_d:
			best_d = d
			best = osq
	return best

func _nearest_player_squad(sq):
	var best = null
	var best_d = 1e9
	for osq in sim.squads:
		if osq.faction == sq.faction or osq.alive <= 0:
			continue
		if osq.hidden and sq.center.distance_to(osq.center) > 19.0:
			continue
		var d: float = sq.center.distance_to(osq.center)
		if d < best_d:
			best_d = d
			best = osq
	return best

func _missile_prey(sq):
	var best = null
	var best_d = 1e9
	for osq in sim.squads:
		if osq.faction == sq.faction or osq.alive <= 0:
			continue
		if osq.type not in ["archer", "crossbow"]:
			continue
		var d: float = sq.center.distance_to(osq.center)
		if d < best_d:
			best_d = d
			best = osq
	return best
