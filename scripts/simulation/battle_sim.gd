class_name EOKBattleSim
extends RefCounted
## Fixed-timestep battle simulation. Logic only: no rendering, no nodes.
## Soldiers are lightweight dictionaries; squads are the command unit.
## World: Vector2(x, z) metres. Facing angle a -> forward = (sin a, cos a).

const ST_IDLE := 0
const ST_MOVE := 1
const ST_COMBAT := 2
const ST_ATTACK := 3
const ST_BLOCK := 4
const ST_HIT := 5
const ST_FALL := 6
const ST_DEAD := 7
const ST_SHOOT := 8
const ST_FLEE := 9


class Soldier:
	var id: int
	var squad: int
	var faction: int
	var type: String
	var variant: int
	var pos: Vector2
	var prev: Vector2
	var facing: float
	var hp: float
	var alive: bool = true
	var state: int = 0
	var slot: int
	var target: int = -1
	var timer: float
	var cooldown: float
	var anim: float
	var pose: int = 0
	var speed_jitter: float = 1.0
	var attack_variant: int = 0
	var hit_done: bool = false
	var search_timer: float
	var shoot_timer: float
	var captain: bool = false
	var escaped: bool = false  # routed off the field edge: gone, not dead
	var captured: bool = false # surrendered while routed and pursued
	var exit_x: float = 0.0    # personal rout exit lane (spread along edge)
	var t: Dictionary
	var walk_speed: float
	var run_speed: float
	var reach: float
	var attack_power: float
	var armor: float
	var shield_chance: float
	var mounted: bool = false
	var impact_cd: float = 0.0
	var death_time: float = -1.0  # P0.5 corpse stays on field
	var corpse_facing: float = 0.0  # P0.6 random lying orientation
	var knock: Vector2 = Vector2.ZERO  # P0.6 charge knockback velocity
	var vel: Vector2 = Vector2.ZERO  # P0.7.1 measured velocity (pursuit prediction)
	var elev: float = 0.0      # P0.8 height above terrain (wall top / climbing)
	var climb_t: float = -1.0  # P0.8 ladder climb clock, -1 = not climbing
	var climb_from: Vector2 = Vector2.ZERO
	# P0.8.3 single-file ladders: lane, just-topped vulnerability, push-off fall
	var climb_lane: int = 0
	var top_timer: float = 0.0  # >0: just topped the parapet, cannot fight well
	var falling: bool = false   # pushed off the ladder, dropping to the base
	var fall_v: float = 0.0
	# P0.8.1 wall-stair transit (file up/down the inner stairs)
	var transit_t: float = -100.0
	var transit_from: Vector2 = Vector2.ZERO
	var transit_mid1: Vector2 = Vector2.ZERO
	var transit_mid2: Vector2 = Vector2.ZERO
	var transit_to: Vector2 = Vector2.ZERO
	var transit_elev: Vector3 = Vector3.ZERO  # entry / exit / end elevation

class Squad:
	var id: int
	var faction: int
	var type: String
	var name: String
	var center: Vector2
	var facing: float
	var formation: String
	var cols: int
	var spacing: float
	var alive: int
	var full: int
	var ammo: int
	var free_fire: bool = true
	var morale: float = 100.0
	var fatigue: float = 0.0
	var order: Dictionary = {"kind": "idle"}
	var queue: Array = []
	var engaged: bool = false
	var enemy_near: bool = false
	var enemy_shootable: bool = false
	var captain_alive: bool = true
	var routed: bool = false
	var rout_timer: float = 0.0  # morale must stay broken this long to rout
	var escaped_count: int = 0
	var fighting_count: int = 0   # men actually in melee this tick (truthful status)
	var shooting_count: int = 0
	var under_fire_timer: float = 0.0
	var auto: bool = false        # autonomous battle AI controls this squad
	var auto_paused: bool = false # manual order temporarily takes over
	var casualty_timer: float = 0.0
	var recent_losses: int = 0
	var soldier_ids: Array = []
	var t: Dictionary
	var slots_cache: Array = []
	var slots_key: String = ""
	var width_cache: float = 8.0
	var lag: float = 0.0
	var order_kind: int = 0  # 0 idle 1 move 2 attack 3 hold 4 retreat
	var order_run: bool = false
	var fwd: Vector2 = Vector2(0, 1)
	var speed_now: float = 0.0  # anchor speed (cavalry accelerates)
	var charge_cd: float = 0.0  # >0: must disengage/regroup before next impact
	var mounted: bool = false
	var rgt: Vector2 = Vector2(1, 0)
	var stuck_timer: float = 0.0    # watchdog: time with order but no anchor motion
	var stuck_anchor: Vector2 = Vector2.ZERO
	var stuck_order_key: String = ""
	var default_center: Vector2 = Vector2.ZERO
	var default_facing: float = 0.0
	var default_formation: String = "block"
	var default_cols: int = 1
	var deployed_manually: bool = false
	# P0.3 Total-War-style systems
	var kills: int = 0
	var captured_count: int = 0
	var guard_mode: bool = false
	var skirmish_mode: bool = false
	var loose: bool = false
	var braced: bool = false
	var hidden: bool = false
	var reveal_timer: float = 0.0
	var is_general: bool = false
	var inspire_cd: float = 0.0
	var rally_buff: float = 0.0
	var routed_count: int = 0
	var shattered: bool = false
	var withdrawn: bool = false
	var morale_reasons: Array = []
	var flank_timer: float = 0.0
	var back_timer: float = 0.0
	var charge_timer: float = 0.0
	var spacing_base: float = 1.6
	var face_target: float = -999.0  # P0.5 explicit facing order
	var dust_timer: float = 0.0
	# P0.7.1 RTS pursuit / charge lock
	var vel: Vector2 = Vector2.ZERO        # measured anchor velocity
	var prev_center: Vector2 = Vector2.ZERO
	var pursuing: bool = false             # target fleeing/routed: intercept + off-slot chase
	var pursuit_target: int = -1
	var charging: bool = false             # TW charge state, locked on target
	var charge_speed: float = 0.0          # speed banked during run-up
	# P0.8 siege
	var engine: String = ""        # "" | "ram" | "catapult" (crew squad)
	var on_wall: bool = false      # standing on the wall walk
	var climbing: bool = false     # ladders up, men going over
	var ladder_x: float = 0.0
	var ladder_next: Array = [0.0, 0.0]  # next free climb-start time/lane
	var ladder_placed: bool = false
	var stairing: bool = false     # P0.8.1 men filing up/down wall stairs
	var transit_dest: Vector2 = Vector2.ZERO  # P0.8.2 stair transit truth,
	var transit_to_wall: bool = false         # independent of sq.order so a
	var transit_stair_x: float = 0.0          # mid-transit order cannot break it
	var default_on_wall: bool = false
	var elev: float = 0.0
	var engine_cd: float = 0.0     # ram swing / catapult reload clock
	var engine_anim: float = 0.0   # renderer animation phase 0..1
	# P0.8.3 engine durability: ballista bolts chew the machine itself,
	# not just the crew; at 0 the engine is a wreck and the crew flees.
	var engine_hp: float = 0.0
	var engine_max: float = 0.0
	var engine_dead: bool = false

var cfg: Dictionary
var rng = RandomNumberGenerator.new()
## P0.3 opening deployment phase. setup_battle() alone stays in "battle"
## (headless tests / bench); the game entry calls enter_deploy().
var phase: String = "battle"
var battle_over: bool = false
var winner: int = -1
# P0.8 siege state (only live when siege == true)
var siege: bool = false
var defend_mode: bool = false   # P0.8.1 player holds the fortress
var attacker_faction: int = 0   # siege attacker (0 assault / 1 defence)
const WALL_Z := -28.0
const STAIR_XS := [-38.0, -11.0, 11.0, 38.0]  # inner wall stairs
const STAIR_FOOT_Z := -40.5     # stair foot inside the fortress
const WALL_HALF_X := 72.0
const GATE_HALF := 6.0
const WALL_H := 6.5
const WALL_HALF_DEPTH := 2.55  # P0.8.3 collision band = visual thickness
const PLAZA := Vector2(0, -58)
const PLAZA_R := 11.0
# P0.8.3 ladder discipline: two ladders per squad, ONE man at a time on
# each (single file, ~1.2m vertical spacing), slow climb, vulnerable
# the moment he tops the parapet. Wall-top defenders meet him many-on-one.
const LADDER_LANES := 2
const LADDER_LANE_DX := 2.6
const CLIMB_TIME := 8.0        # seconds foot-to-parapet (slow, exposed)
const CLIMB_HEADWAY := 1.5     # seconds between men starting up one ladder
const TOP_VULN_TIME := 1.4     # seconds of helplessness on the parapet
# P0.8.3 ballista: real bolts, engine-killing damage, covers the whole
# engine deployment area (catapult spawn included).
const BALLISTA_RANGE := 82.0
const BALLISTA_CD := 6.8
const BOLT_ENGINE_DMG := 46.0
var gate_hp: float = 520.0
var gate_max: float = 520.0
var gate_broken: bool = false
var towers: Array = []       # {x, hp, max, cd, dead, smoke_t}
var wall_segs: Array = []    # {x, hp, max, breached} 12m segments
var capture: float = 0.0     # 0..100 plaza capture progress
var capture_atk: int = 0
var capture_def: int = 0
var siege_result: String = ""
var stones: Array = []       # catapult projectiles
var bolts: Array = []        # P0.8.3 ballista bolts {pos,prev,vel,...}
var last_wall_hit_pos := Vector2.ZERO  # for impact audio attenuation
const FIELD_HALF := 82.0  # P0.6 hard battlefield boundary (terrain 170m)
const DEPLOY_X_MIN := -66.0
const DEPLOY_X_MAX := 66.0
const DEPLOY_Z_MIN := 12.0   # south of the river (river z ~ -6..6)
const DEPLOY_Z_MAX := 66.0
var soldiers: Array = []      # Array[Dictionary]
var squads: Array = []        # Array[Dictionary]
var arrows: Array = []        # Array[Dictionary]
var events: Array = []        # transient fx events for renderer {pos:Vector3,kind:String}
var battle_events: Array = [] # key readable events {t:float, text:String} for HUD log
var _event_throttle: Dictionary = {}

func log_event(key: String, text: String, throttle: float = 0.0) -> void:
	if throttle > 0.0 and time - float(_event_throttle.get(key, -999.0)) < throttle:
		return
	_event_throttle[key] = time
	battle_events.append({"t": time, "text": text})
	if battle_events.size() > 40:
		battle_events.pop_front()
var time = 0.0
var tick_count = 0
var hash_grid: Dictionary = {}
const CELL := 2.0
var stats = {"engaged": 0, "deaths": [0, 0], "arrows_fired": 0}
var prof = {"hash": 0, "anchor": 0, "soldier": 0, "arrow": 0, "morale": 0, "search": 0, "sep": 0}

func _init(seed_value: int = 20261225) -> void:
	cfg = EOKConfig.load_config()
	rng.seed = seed_value

static func forward_of(a: float) -> Vector2:
	return Vector2(sin(a), cos(a))

static func right_of(a: float) -> Vector2:
	var f = forward_of(a)
	return Vector2(f.y, -f.x)

static func angle_to(from: Vector2, to: Vector2) -> float:
	var d = to - from
	return atan2(d.x, d.y)

static func angle_diff(a: float, b: float) -> float:
	return wrapf(a - b, -PI, PI)

## P0.6: nothing leaves the field except routed/withdrawn men through
## their home-edge exit. Every anchor, slot, target and knockback is
## clamped here (root cause: anchors/orders were never clamped at all).
static func clamp_field(pos: Vector2, margin: float = 0.0) -> Vector2:
	var lim = FIELD_HALF - margin
	return Vector2(clampf(pos.x, -lim, lim), clampf(pos.y, -lim, lim))

func clamp_center(sq: Squad, pos: Vector2) -> Vector2:
	var hw = squad_width(sq) * 0.5
	var hd = squad_depth(sq) * 0.5
	var fwd = forward_of(sq.facing)
	var rgt = right_of(sq.facing)
	var ex = absf(rgt.x) * hw + absf(fwd.x) * hd + 0.6
	var ez = absf(rgt.y) * hw + absf(fwd.y) * hd + 0.6
	return Vector2(clampf(pos.x, -FIELD_HALF + ex, FIELD_HALF - ex),
		clampf(pos.y, -FIELD_HALF + ez, FIELD_HALF - ez))

# ---------------------------------------------------------------- setup
func defender_faction() -> int:
	return 1 - attacker_faction

func setup_battle() -> void:
	siege = false
	defend_mode = false
	attacker_faction = 0
	soldiers.clear(); squads.clear(); arrows.clear(); events.clear(); stones.clear(); bolts.clear()
	battle_events.clear(); _event_throttle.clear()
	time = 0.0; tick_count = 0
	battle_over = false; winner = -1; phase = "battle"
	stats = {"engaged": 0, "deaths": [0, 0], "arrows_fired": 0, "impacts": 0, "knockbacks": 0,
		"watchdog": 0, "escaped": [0, 0], "captured": [0, 0],
		"wall_hits": 0, "gate_hits": 0, "bolt_fired": 0, "bolt_hits": 0,
		"structure_down": 0, "push_offs": 0}
	var comp: Array = cfg.get("army_composition", [])
	# role deployment across the river (P0.2 readable battle line):
	# sword+spear infantry centre, archers behind them, cavalry on both
	# flanks slightly refused. Armies start ~56m apart: time to deploy.
	var deploy = [
		Vector2(-12, 28), Vector2(12, 28), Vector2(0, 43),
		Vector2(-42, 36), Vector2(42, 38),
	]
	for faction in 2:
		for i in comp.size():
			var type_id: String = comp[i]
			var pos: Vector2 = deploy[i % deploy.size()]
			if faction == 1:
				pos = Vector2(-pos.x, -pos.y)
			var facing = PI if faction == 0 else 0.0  # face each other
			_create_squad(faction, type_id, pos, facing)

## P0.8 siege / P0.8.1 defence: attacker south of the wall with ram +
## catapult, defender inside with archers on the wall walk. In defence
## mode the player (faction 0) holds the fortress and the orcs assault.
func setup_siege(defend: bool = false) -> void:
	soldiers.clear(); squads.clear(); arrows.clear(); events.clear(); stones.clear(); bolts.clear()
	battle_events.clear(); _event_throttle.clear()
	time = 0.0; tick_count = 0
	battle_over = false; winner = -1; phase = "battle"
	siege = true
	defend_mode = defend
	attacker_faction = 1 if defend else 0
	gate_max = 620.0; gate_hp = gate_max; gate_broken = false
	towers = [
		{"x": -30.0, "hp": 460.0, "max": 460.0, "cd": 2.0, "dead": false, "smoke_t": 0.0, "aim": Vector2(-30, 10), "recoil": 0.0, "last_target": -1},
		{"x": 30.0, "hp": 460.0, "max": 460.0, "cd": 3.2, "dead": false, "smoke_t": 0.0, "aim": Vector2(30, 10), "recoil": 0.0, "last_target": -1},
	]
	wall_segs.clear()
	for i in 12:
		wall_segs.append({"x": -66.0 + float(i) * 12.0, "hp": 900.0,
			"max": 900.0, "breached": false})
	capture = 0.0; capture_atk = 0; capture_def = 0; siege_result = ""
	stats = {"engaged": 0, "deaths": [0, 0], "arrows_fired": 0, "impacts": 0,
		"knockbacks": 0, "watchdog": 0, "escaped": [0, 0], "captured": [0, 0],
		"wall_hits": 0, "gate_hits": 0, "bolt_fired": 0, "bolt_hits": 0,
		"structure_down": 0, "push_offs": 0}
	var atk = [["sword", Vector2(-16, 16)], ["spear", Vector2(16, 16)],
		["archer", Vector2(-2, 36)], ["light_cav", Vector2(-46, 24)],
		["heavy_cav", Vector2(46, 26)], ["ram", Vector2(-10, 0)],
		["catapult", Vector2(20, 40)]]
	for spec in atk:
		_create_squad(attacker_faction, spec[0], spec[1], PI)
	var def = [["sword", Vector2(-12, -52)], ["spear", Vector2(0, -41)],
		["archer", Vector2(0, WALL_Z)], ["light_cav", Vector2(-42, -50)],
		["heavy_cav", Vector2(18, -56)]]
	for spec in def:
		_create_squad(defender_faction(), spec[0], spec[1], 0.0)
	# defender archers man the wall walk
	var wall_archers: Squad = squads[9]
	wall_archers.on_wall = true
	wall_archers.default_on_wall = true
	wall_archers.elev = WALL_H
	wall_archers.cols = 16
	wall_archers.default_cols = 16
	wall_archers.slots_key = ""
	_snap_squad(wall_archers, Vector2(0, WALL_Z), 0.0)

func deploy_bounds() -> Rect2:
	if siege and defend_mode:
		# fortress interior + wall walk strip (wall deploy snaps to top)
		return Rect2(DEPLOY_X_MIN, -74.0, DEPLOY_X_MAX - DEPLOY_X_MIN, 50.0)
	if siege:
		return Rect2(DEPLOY_X_MIN, -14.0, DEPLOY_X_MAX - DEPLOY_X_MIN,
			DEPLOY_Z_MAX + 14.0)
	return Rect2(DEPLOY_X_MIN, DEPLOY_Z_MIN, DEPLOY_X_MAX - DEPLOY_X_MIN,
		DEPLOY_Z_MAX - DEPLOY_Z_MIN)

func _create_squad(faction: int, type_id: String, center: Vector2, facing: float) -> void:
	var t = EOKConfig.unit_type(type_id)
	var count = int(t.get("size", 30))
	var kind = "line" if type_id in ["archer", "crossbow"] else ("wedge" if type_id == "heavy_cav" else "block")
	var cols = EOKFormation.default_cols(kind, count)
	var sid = squads.size()
	var squad = Squad.new()
	squad.id = sid
	squad.faction = faction
	squad.type = type_id
	var base_name = str(t.get("name_orc", type_id)) if faction == 1 else str(t.get("name_zh", type_id))
	squad.engine = str(t.get("engine", ""))
	if squad.engine == "ram":
		squad.engine_max = 1150.0
	elif squad.engine == "catapult":
		squad.engine_max = 720.0
	squad.engine_hp = squad.engine_max
	squad.name = base_name if squad.engine != "" else "%s %d" % [base_name, sid % 5 + 1]
	squad.mounted = bool(t.get("mounted", false))
	squad.center = center
	squad.facing = facing
	squad.formation = kind
	squad.cols = cols
	squad.spacing = float(t.get("spacing", 1.15))
	squad.spacing_base = squad.spacing
	squad.is_general = type_id == "heavy_cav"
	if type_id in ["archer", "crossbow"]:
		squad.skirmish_mode = true
		squad.loose = true
		squad.spacing = squad.spacing_base * 1.45
	squad.alive = count
	squad.full = count
	# arrows per man x men; a catapult's ammo is whole stones
	squad.ammo = int(t.get("ammo", 0)) if squad.engine == "catapult" \
		else int(t.get("ammo", 0)) * count
	squad.t = t
	squad.default_center = center
	squad.default_facing = facing
	squad.default_formation = kind
	squad.default_cols = cols
	squad.fwd = forward_of(facing)
	squad.rgt = right_of(facing)
	squads.append(squad)
	var slots = _squad_slots(squad, count, cols)
	for i in count:
		var local: Vector2 = slots[i]
		var pos = center + squad.rgt * local.x + squad.fwd * local.y
		var s = Soldier.new()
		s.id = soldiers.size()
		s.squad = sid
		s.faction = faction
		s.type = type_id
		s.variant = (i * 7 + sid * 3) % 3 if i > 0 else 2
		s.pos = pos
		s.prev = pos
		s.facing = facing
		s.hp = float(t.get("hp", 100))
		s.slot = i
		s.timer = rng.randf_range(0.0, 0.5)
		s.cooldown = rng.randf_range(0.2, 1.2)
		s.anim = rng.randf_range(0.0, 6.28)
		s.speed_jitter = rng.randf_range(0.92, 1.08)
		s.search_timer = rng.randf_range(0.0, 0.3)
		s.shoot_timer = rng.randf_range(0.0, 2.0)
		s.captain = i == 0
		s.t = t
		s.walk_speed = float(t.get("walk", 2.3))
		s.run_speed = float(t.get("run", 4.3))
		s.reach = float(t.get("range", 1.25))
		s.attack_power = float(t.get("attack", 24))
		s.armor = float(t.get("armor", 0.2))
		s.shield_chance = float(t.get("shield", 0.0))
		s.mounted = squad.mounted
		if faction == 1 and s.mounted:
			s.run_speed += 0.5  # wolves are faster than horses
		squad.soldier_ids.append(s.id)
		soldiers.append(s)

# ---------------------------------------------------------------- deployment
## P0.3: free opening deployment inside the south-bank zone. Placement is
## instant (men snap to slots), clamped so the whole formation footprint
## stays in the zone, and auto-shifted so friendly squads never stack.
func enter_deploy() -> void:
	phase = "deploy"
	time = 0.0
	for sq in squads:
		sq.order = {"kind": "idle"}
		sq.queue.clear()
		_sync_order_kind(sq)
		for id in sq.soldier_ids:
			soldiers[id].target = -1

func start_battle() -> void:
	if phase != "deploy":
		return
	phase = "battle"
	time = 0.0
	for sq in squads:
		if sq.order.kind not in ["idle", "hold"]:
			sq.order = {"kind": "idle"}
			sq.queue.clear()
			_sync_order_kind(sq)
	log_event("start", "战斗开始!")

func reset_deploy() -> void:
	for sq in squads:
		if sq.faction != 0:
			continue
		sq.formation = sq.default_formation
		sq.cols = sq.default_cols
		sq.deployed_manually = false
		sq.on_wall = sq.default_on_wall
		sq.elev = WALL_H if sq.on_wall else 0.0
		_snap_squad(sq, sq.default_center, sq.default_facing)


## Formation slots, with engine crews at their push stations.
func _squad_slots(sq: Squad, count: int = -1, cols: int = -1) -> Array:
	var n = maxi(1, sq.alive) if count < 0 else count
	if sq.engine != "":
		return EOKFormation.engine_crew_slots(sq.engine, n)
	var use_cols = sq.cols if cols <= 0 else cols
	if siege and sq.on_wall:
		use_cols = maxi(use_cols, 16)  # shallow ranks fit the wall walk
	return EOKFormation.slots(sq.formation, n, use_cols, sq.spacing)

func _footprint_aabb(sq: Squad, center: Vector2, facing: float, cols: int) -> Rect2:
	var slots = _squad_slots(sq, -1, cols)
	var rgt = right_of(facing)
	var fwd = forward_of(facing)
	var lo = Vector2(1e9, 1e9)
	var hi = Vector2(-1e9, -1e9)
	for local in slots:
		var p: Vector2 = center + rgt * local.x + fwd * local.y
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	return Rect2(lo, hi - lo)

func _clamp_deploy_center(sq: Squad, pos: Vector2, facing: float, cols: int) -> Vector2:
	var box = _footprint_aabb(sq, pos, facing, cols)
	var bounds = deploy_bounds()
	var dx = 0.0
	var dz = 0.0
	if box.position.x < bounds.position.x:
		dx = bounds.position.x - box.position.x
	elif box.end.x > bounds.end.x:
		dx = bounds.end.x - box.end.x
	if box.position.y < bounds.position.y:
		dz = bounds.position.y - box.position.y
	elif box.end.y > bounds.end.y:
		dz = bounds.end.y - box.end.y
	return pos + Vector2(dx, dz)

func _deploy_overlaps(sq: Squad, center: Vector2, facing: float, cols: int,
		on_wall: bool = false) -> bool:
	var box = _footprint_aabb(sq, center, facing, cols).grow(1.2)
	for osq in squads:
		if osq.faction != 0 or osq.id == sq.id or osq.alive <= 0:
			continue
		if siege and osq.on_wall != on_wall:
			continue  # wall walk and courtyard are different floors
		if box.intersects(_footprint_aabb(osq, osq.center, osq.facing, osq.cols)):
			return true
	return false

func _snap_squad(sq: Squad, center: Vector2, facing: float) -> void:
	sq.center = center
	sq.facing = facing
	sq.fwd = forward_of(facing)
	sq.rgt = right_of(facing)
	sq.order = {"kind": "idle"}
	sq.queue.clear()
	_sync_order_kind(sq)
	sq.slots_key = ""
	var slots = _squad_slots(sq)
	for id in sq.soldier_ids:
		var s: Soldier = soldiers[id]
		if not s.alive:
			continue
		var local: Vector2 = slots[clampi(s.slot, 0, slots.size() - 1)]
		s.pos = center + sq.rgt * local.x + sq.fwd * local.y
		s.prev = s.pos
		s.elev = sq.elev
		s.climb_t = -100.0
		s.falling = false
		s.top_timer = 0.0
		s.transit_t = -100.0
		s.facing = facing
		s.state = ST_IDLE
		s.pose = 0
		s.target = -1

## Place one friendly squad in the deploy zone. Returns
## {ok, pos, clamped, adjusted, reason}. Out-of-zone requests are clamped
## (never silently accepted); stacking requests are auto-shifted to the
## nearest free spot, or rejected if the zone corner is full.
func deploy_place(sid: int, pos: Vector2, facing: float = -999.0,
		cols: int = -1) -> Dictionary:
	if phase != "deploy":
		return {"ok": false, "pos": pos, "clamped": false, "adjusted": false,
			"reason": "不在部署阶段"}
	var sq: Squad = squads[sid]
	if sq.faction != 0 or sq.alive <= 0:
		return {"ok": false, "pos": sq.center, "clamped": false, "adjusted": false,
			"reason": "只能部署己方部队"}
	var use_facing = sq.facing if facing < -900.0 else facing
	var use_cols = sq.cols if cols <= 0 else clampi(cols, 1, maxi(1, sq.alive))
	# P0.8.1 defence: foot squads dropped on the wall strip snap onto
	# the wall walk (archers default there); courtyard drops stay inside.
	var want_wall = false
	if siege and defend_mode and sq.engine == "" and not sq.mounted \
			and absf(pos.y - WALL_Z) <= 5.5:
		want_wall = true
		pos = Vector2(clampf(pos.x, -60.0, 60.0), WALL_Z)
		use_facing = 0.0  # face the assault, south over the parapet
		if sq.type in ["archer", "crossbow"]:
			use_cols = maxi(use_cols, 14)
	elif siege and defend_mode:
		pos.y = minf(pos.y, WALL_Z - 6.0)  # never deploy outside the wall
	var clamped_pos = _clamp_deploy_center(sq, pos, use_facing, use_cols)
	if want_wall:
		clamped_pos.y = WALL_Z
	var was_clamped = clamped_pos.distance_to(pos) > 0.05
	var candidates: Array = [clamped_pos]
	for radius in [3.0, 6.0, 9.0, 13.0, 18.0, 24.0]:
		for k in 8:
			var dir = Vector2(sin(float(k) * PI * 0.25), cos(float(k) * PI * 0.25))
			if want_wall:
				dir = Vector2(signf(dir.x) if dir.x != 0.0 else 1.0, 0.0)
			var cand0 = _clamp_deploy_center(
				sq, clamped_pos + dir * radius, use_facing, use_cols)
			if want_wall:
				cand0.y = WALL_Z
			candidates.append(cand0)
	for cand in candidates:
		if not _deploy_overlaps(sq, cand, use_facing, use_cols, want_wall):
			sq.cols = use_cols
			sq.on_wall = want_wall
			sq.elev = WALL_H if want_wall else 0.0
			_snap_squad(sq, cand, use_facing)
			sq.deployed_manually = true
			return {"ok": true, "pos": cand, "clamped": was_clamped,
				"adjusted": cand.distance_to(clamped_pos) > 0.05, "reason": ""}
	return {"ok": false, "pos": sq.center, "clamped": was_clamped,
		"adjusted": false, "reason": "该位置太拥挤，换个空地"}

# ---------------------------------------------------------------- orders
## P0.8.2 playtest root fix: an order issued while men are filing up
## the stairs / climbing ladders must NOT overwrite the transit order
## (that left stairing=true forever, _finish_stairs reading a missing
## dest, squads frozen on the wall). It is deferred and executed the
## moment the transit completes.
func _defer_transit_order(sq: Squad, pending: Dictionary) -> bool:
	if not sq.stairing and not sq.climbing:
		return false
	sq.queue = [pending]
	return true

func _execute_pending(sq: Squad) -> bool:
	if sq.queue.is_empty():
		return false
	var p: Dictionary = sq.queue.pop_front()
	match str(p.get("kind", "")):
		"move":
			order_move([sq.id], p.pos, bool(p.get("run", true)), false,
				float(p.get("facing", -999.0)), int(p.get("cols", -1)), {},
				bool(p.get("manual", false)))
		"attack":
			order_attack([sq.id], int(p.target_squad),
				bool(p.get("run", true)), false, bool(p.get("manual", false)))
		"siege":
			order_siege([sq.id], str(p.target), bool(p.get("manual", false)),
				p.get("then_dest", Vector2(9999, 9999)))
		"hold":
			order_hold([sq.id], bool(p.get("manual", false)))
		"retreat":
			order_retreat([sq.id], bool(p.get("manual", false)))
		_:
			return false
	return true

func _structure_dead(target: String) -> bool:
	if target == "gate":
		return gate_broken
	if target.begins_with("tower"):
		return bool(towers[int(target.substr(5))].dead)
	if target.begins_with("wall:"):
		return _wall_breached_at(float(target.substr(5)))
	return false

## Next live structure for a catapult whose target just fell.
func _next_structure_target() -> String:
	for i in towers.size():
		if not towers[i].dead:
			return "tower%d" % i
	if not gate_broken:
		return "gate"
	return ""

func order_move(squad_ids: Array, dest: Vector2, run: bool, queue: bool,
		final_facing: float = -999.0, final_cols: int = -1, offsets: Dictionary = {},
		manual: bool = false) -> void:
	for sid in squad_ids:
		var sq: Squad = squads[sid]
		if sq.routed or sq.alive <= 0:
			continue
		if manual and sq.auto:
			sq.auto_paused = true
		var want: Vector2 = dest + offsets.get(sid, Vector2.ZERO)
		if _defer_transit_order(sq, {"kind": "move", "pos": want, "run": run,
				"facing": final_facing, "cols": final_cols, "manual": manual}):
			continue
		if siege and not sq.climbing and not sq.stairing:
			var foot = sq.engine == "" and not sq.mounted
			var dest_wall = foot and absf(want.y - WALL_Z) <= 4.0 \
				and absf(want.x) <= 68.0
			if foot and sq.on_wall and dest_wall:
				want.y = WALL_Z  # walk the wall walk
			elif foot and sq.on_wall:
				# P0.8.1: down the inner stairs, then to the destination
				_order_stairs(sq, want, run, manual, -1, final_facing, final_cols)
				continue
			elif foot and sq.center.y < WALL_Z - 2.0 and dest_wall:
				# P0.8.1: up the inner stairs onto the wall walk
				_order_stairs(sq, Vector2(want.x, WALL_Z), run, manual, -1,
					final_facing, final_cols)
				continue
			elif sq.faction == attacker_faction and not sq.on_wall \
					and want.y < WALL_Z - 2.0 and sq.center.y > WALL_Z:
				# ordered inside a shut fortress: infantry ladders the wall,
				# cavalry/engines wait at the gate front (they cannot climb)
				if foot and not gate_broken and not _wall_breached_at(want.x):
					# ladders, then on to the ordered destination (P0.8.2:
					# the destination used to be forgotten on the wall top)
					order_siege([sid], "wall:%d" % int(clampf(want.x, -60.0, 60.0)), manual, want)
					continue
				if not gate_broken and not _wall_breached_at(want.x):
					# P0.8.2: wait at the gate front, remember the real
					# destination, ride in the moment the gate falls
					sq.set_meta("wait_dest", want)
					want = Vector2(clampf(want.x, -10.0, 10.0), WALL_Z + 11.0)
			elif foot and sq.faction == attacker_faction and dest_wall \
					and sq.center.y > WALL_Z:
				order_siege([sid], "wall:%d" % int(clampf(want.x, -60.0, 60.0)), manual)
				continue
		var d = clamp_center(sq, want)
		var o = {"kind": "move", "pos": d, "run": run,
			"facing": final_facing, "cols": final_cols}
		if final_cols > 0:
			sq.cols = clampi(final_cols, 1, maxi(1, sq.alive))
		if queue and sq.order.kind not in ["idle", "hold"]:
			sq.queue.append(o)
		else:
			sq.order = o
			if not queue:
				sq.queue.clear()

func order_attack(squad_ids: Array, target_squad: int, run: bool, queue: bool, manual: bool = false) -> void:
	for sid in squad_ids:
		var sq: Squad = squads[sid]
		if sq.routed or sq.alive <= 0 or sid == target_squad:
			continue
		if manual and sq.auto:
			sq.auto_paused = true
		if _defer_transit_order(sq, {"kind": "attack",
				"target_squad": target_squad, "run": run, "manual": manual}):
			continue
		# P0.8.1 melee foot crosses between wall walk and courtyard by
		# the inner stairs, then attacks (archers stay and shoot).
		if siege and sq.engine == "" and not sq.mounted \
				and sq.type not in ["archer", "crossbow"] \
				and not sq.climbing and not sq.stairing:
			var tsq0: Squad = squads[target_squad]
			if tsq0.on_wall and not sq.on_wall and sq.center.y < WALL_Z - 2.0:
				_order_stairs(sq, Vector2(tsq0.center.x, WALL_Z), run, manual,
					target_squad)
				continue
			if sq.on_wall and not tsq0.on_wall:
				_order_stairs(sq, tsq0.center, run, manual, target_squad)
				continue
			if tsq0.on_wall and not sq.on_wall and sq.center.y > WALL_Z \
					and sq.faction == attacker_faction and not gate_broken:
				order_siege([sid], "wall:%d" % int(clampf(tsq0.center.x, -60.0, 60.0)), manual, tsq0.center)
				sq.queue = [{"kind": "attack", "target_squad": target_squad,
					"run": run, "manual": manual}]
				continue
		var o = {"kind": "attack", "target_squad": target_squad, "run": run}
		if queue and sq.order.kind not in ["idle", "hold"]:
			sq.queue.append(o)
		else:
			sq.order = o
			if not queue:
				sq.queue.clear()

## P0.8 structure order. target: "gate" | "tower0" | "tower1" |
## "wall:<x>". Ram only takes the gate; catapult bombards any
## structure; foot ladders wall/tower or hews at the gate; cavalry
## cannot climb and is refused while the gate stands. Returns true
## if at least one squad accepted.
func order_siege(squad_ids: Array, target: String, manual: bool = false,
		then_dest: Vector2 = Vector2(9999, 9999)) -> bool:
	if not siege:
		return false
	var accepted = false
	for sid in squad_ids:
		var sq: Squad = squads[sid]
		if sq.routed or sq.alive <= 0 or sq.faction != attacker_faction \
				or sq.engine_dead:
			continue
		if sq.engine == "ram" and target != "gate":
			continue
		if sq.mounted and not gate_broken:
			continue  # horses do not climb ladders
		if manual and sq.auto:
			sq.auto_paused = true
		if _defer_transit_order(sq, {"kind": "siege", "target": target,
				"manual": manual, "then_dest": then_dest}):
			accepted = true
			continue
		var use_target = target
		if sq.engine == "catapult" and _structure_dead(use_target):
			use_target = _next_structure_target()
			if use_target == "":
				sq.order = {"kind": "hold"}
				_sync_order_kind(sq)
				accepted = true
				continue
		sq.order = {"kind": "siege", "target": use_target, "run": true,
			"then_dest": then_dest}
		sq.queue.clear()
		_sync_order_kind(sq)
		accepted = true
	return accepted

func structure_pos(target: String) -> Vector2:
	if target == "gate":
		return Vector2(0, WALL_Z)
	if target.begins_with("tower"):
		return Vector2(float(towers[int(target.substr(5))].x), WALL_Z)
	if target.begins_with("wall:"):
		return Vector2(float(target.substr(5)), WALL_Z)
	return PLAZA

## P0.8.3: is the masonry between two ground positions? (Gate/breach
## openings and men up on the wall/ladder are exempt.)
func wall_between(a: Vector2, b: Vector2) -> bool:
	if not siege:
		return false
	var sa = signf(a.y - WALL_Z)
	var sb = signf(b.y - WALL_Z)
	if sa == 0.0 or sb == 0.0 or sa == sb:
		return false
	var t = (WALL_Z - a.y) / (b.y - a.y)
	var cx = lerpf(a.x, b.x, t)
	if absf(cx) > WALL_HALF_X:
		return false
	if absf(cx) < GATE_HALF and gate_broken:
		return false
	return not _wall_breached_at(cx)

func _wall_breached_at(x: float) -> bool:
	for seg in wall_segs:
		if seg.breached and absf(x - float(seg.x)) < 6.0:
			return true
	return false

## Can this squad pass the wall line at x right now?
func _wall_passable(sq: Squad, x: float) -> bool:
	if absf(x) > WALL_HALF_X:
		return true  # around the wall ends (long flank march)
	if absf(x) < GATE_HALF and (gate_broken or sq.faction == defender_faction()):
		return true  # broken gate, or defenders sallying through their gate
	return _wall_breached_at(x)

## Steer across the wall through the gate/breach when one is open.
func wall_waypoint(sq: Squad, dest: Vector2) -> Vector2:
	if not siege or sq.on_wall or sq.climbing or sq.stairing or sq.engaged:
		return dest
	var my_side = signf(sq.center.y - WALL_Z)
	var dest_side = signf(dest.y - WALL_Z)
	if my_side == 0.0 or dest_side == 0.0 or my_side == dest_side:
		return dest
	if absf(sq.center.x) > WALL_HALF_X + 4.0:
		return dest  # already marching around the flank
	var gap_x = 1e9
	if gate_broken or sq.faction == defender_faction():
		gap_x = 0.0
	for seg in wall_segs:
		if seg.breached and absf(float(seg.x)) < absf(gap_x):
			gap_x = float(seg.x)
	if gap_x > 1e8:
		return dest  # shut fortress: barrier will hold them at the wall
	if absf(sq.center.x - gap_x) < 5.0 and absf(sq.center.y - WALL_Z) < 9.0:
		return dest  # at the gap: go straight through
	return Vector2(gap_x, WALL_Z + dest_side * 6.0)

## Hard wall barrier for anchors: crossing the wall line anywhere but
## a passable gap is clamped back to the side the squad came from.
func _apply_wall_barrier(sq: Squad, prev: Vector2) -> void:
	if not siege or sq.climbing or sq.stairing:
		return
	if sq.routed and sq.on_wall:
		sq.on_wall = false  # P0.8.2: routers leave the wall walk
		sq.elev = 0.0
		return
	if sq.on_wall:
		# wall walk: stay on the line; leaving is by stairs/ladders only
		if absf(sq.center.y - WALL_Z) > 4.5:
			sq.center.y = WALL_Z
		else:
			sq.center.y = WALL_Z
			sq.center.x = clampf(sq.center.x, -WALL_HALF_X + 4.0, WALL_HALF_X - 4.0)
		return
	# P0.8.3 thick wall: the anchor may not enter the masonry band
	if absf(sq.center.y - WALL_Z) >= WALL_HALF_DEPTH + 0.35:
		return
	if _wall_passable(sq, sq.center.x):
		return
	sq.center.y = WALL_Z + (WALL_HALF_DEPTH + 0.35 if prev.y >= WALL_Z
		else -(WALL_HALF_DEPTH + 0.35))

## P0.8.1 wall stairs: foot squads cross between courtyard and wall
## walk through the nearest inner stair (gatehouse sides + tower sides).
## Approach the stair mouth, file up/down in staggered lanes, reform.
func nearest_stair_x(x: float) -> float:
	var best = STAIR_XS[0]
	for sx in STAIR_XS:
		if absf(float(sx) - x) < absf(best - x):
			best = float(sx)
	return best

func _order_stairs(sq: Squad, dest: Vector2, run: bool, manual: bool,
		then_attack: int = -1, final_facing: float = -999.0,
		final_cols: int = -1) -> void:
	if manual and sq.auto:
		sq.auto_paused = true
	var to_wall = absf(dest.y - WALL_Z) <= 4.0 and not sq.on_wall
	sq.order = {"kind": "stairs", "dest": dest, "run": run,
		"stair_x": nearest_stair_x(sq.center.x), "to_wall": to_wall,
		"then_attack": then_attack, "facing": final_facing, "cols": final_cols}
	sq.queue.clear()
	_sync_order_kind(sq)

func _update_stairs(sq: Squad, dt: float) -> void:
	if sq.stairing:
		return  # soldiers drive the transit; anchor waits mid-stair
	var o: Dictionary = sq.order
	var dest: Vector2 = o.dest
	var to_wall: bool = bool(o.to_wall)
	var sx = float(o.stair_x)
	var entry = Vector2(sx, STAIR_FOOT_Z) if to_wall else Vector2(sx, WALL_Z)
	if sq.center.distance_to(entry) > 1.7:
		var to = entry - sq.center
		sq.facing = _turn_toward(sq.facing, atan2(to.x, to.y), 1.6 * dt)
		var speed = _anchor_speed(sq, bool(o.get("run", false)),
			to.normalized(), dt) * clampf(1.11 - sq.lag * 0.06, 0.45, 1.0)
		sq.center += to.normalized() * minf(to.length(), speed * dt)
		sq.fatigue = clampf(sq.fatigue + dt * 0.8, 0.0, 100.0)
		return
	# begin file transit: staggered lanes so men do not overlap in a blob
	sq.stairing = true
	sq.transit_dest = dest
	sq.transit_to_wall = to_wall
	sq.transit_stair_x = sx
	var end_center = Vector2(sx, WALL_Z) if to_wall \
		else Vector2(sx, STAIR_FOOT_Z - 2.5)
	var end_facing = (0.0 if sq.faction == defender_faction() else PI) \
		if to_wall else angle_to(end_center, dest)
	if float(o.get("facing", -999.0)) > -900.0 and to_wall:
		end_facing = float(o.facing)
	if int(o.get("cols", -1)) > 0:
		sq.cols = clampi(int(o.cols), 1, maxi(1, sq.alive))
	sq.center = Vector2(sx, (WALL_Z + STAIR_FOOT_Z) * 0.5)
	sq.elev = WALL_H * 0.5
	sq.facing = end_facing
	sq.fwd = forward_of(end_facing)
	sq.rgt = right_of(end_facing)
	sq.slots_key = ""
	var slots = _squad_slots(sq)
	var row = 0
	for id in sq.soldier_ids:
		var sd: Soldier = soldiers[id]
		if not sd.alive:
			continue
		var lane = float(row % 3 - 1) * 1.15
		var local: Vector2 = slots[clampi(sd.slot, 0, slots.size() - 1)]
		sd.transit_from = sd.pos
		sd.transit_mid1 = Vector2(sx + lane,
			STAIR_FOOT_Z if to_wall else WALL_Z)
		sd.transit_mid2 = Vector2(sx + lane,
			WALL_Z if to_wall else STAIR_FOOT_Z)
		sd.transit_to = end_center + sq.rgt * local.x + sq.fwd * local.y
		sd.transit_elev = Vector3(0.0 if to_wall else WALL_H,
			WALL_H if to_wall else 0.0, WALL_H if to_wall else 0.0)
		sd.transit_t = -float(row / 3) * 0.55 - float(row % 3) * 0.18
		sd.target = -1
		row += 1
	log_event("stairs%d" % sq.id, "%s %s" % [sq.name,
		"登上城墙" if to_wall else "走下城墙"], 6.0)

func _finish_stairs(sq: Squad) -> void:
	# P0.8.2: read transit truth from the squad, not sq.order — a
	# mid-transit order used to crash here and freeze the squad.
	var o: Dictionary = sq.order if sq.order.kind == "stairs" else {}
	var dest: Vector2 = o.get("dest", sq.transit_dest)
	var to_wall: bool = bool(o.get("to_wall", sq.transit_to_wall))
	var sx = float(o.get("stair_x", sq.transit_stair_x))
	var then_attack = int(o.get("then_attack", -1))
	sq.stairing = false
	sq.on_wall = to_wall
	sq.elev = WALL_H if to_wall else 0.0
	sq.center = Vector2(sx, WALL_Z) if to_wall \
		else Vector2(sx, STAIR_FOOT_Z - 2.5)
	for id in sq.soldier_ids:
		if soldiers[id].alive:
			soldiers[id].elev = sq.elev
	sq.order = {"kind": "idle"}
	if _execute_pending(sq):
		return
	if then_attack >= 0 and squads[then_attack].alive > 0:
		sq.order = {"kind": "idle"}
		order_attack([sq.id], then_attack, true, false)
	elif to_wall and absf(dest.x - sx) > 2.0:
		sq.order = {"kind": "idle"}
		order_move([sq.id], Vector2(dest.x, WALL_Z), true, false,
			float(o.get("facing", -999.0)), int(o.get("cols", -1)))
	elif not to_wall and sq.center.distance_to(dest) > 2.0:
		sq.order = {"kind": "idle"}
		order_move([sq.id], dest, bool(o.get("run", true)), false,
			float(o.get("facing", -999.0)), int(o.get("cols", -1)))
	else:
		sq.order = {"kind": "hold"}
		_sync_order_kind(sq)


func order_hold(squad_ids: Array, manual: bool = false) -> void:
	for sid in squad_ids:
		var sq: Squad = squads[sid]
		if manual and sq.auto:
			sq.auto_paused = true
		if _defer_transit_order(sq, {"kind": "hold", "manual": manual}):
			continue
		sq.order = {"kind": "hold"}
		sq.queue.clear()

func order_retreat(squad_ids: Array, manual: bool = false) -> void:
	for sid in squad_ids:
		var sq: Squad = squads[sid]
		if _defer_transit_order(sq, {"kind": "retreat", "manual": manual}):
			continue
		var home_z = 62.0 if sq.faction == 0 else -62.0
		sq.order = {"kind": "move", "pos": Vector2(sq.center.x, home_z), "run": true,
			"facing": -999.0, "cols": -1, "retreat": true}
		sq.queue.clear()
		for id in sq.soldier_ids:
			soldiers[id].target = -1  # break contact at once

func set_formation(squad_ids: Array, kind: String) -> void:
	for sid in squad_ids:
		var sq: Squad = squads[sid]
		sq.formation = kind
		sq.cols = EOKFormation.default_cols(kind, maxi(1, sq.alive))
		if phase == "deploy" and sq.faction == 0:
			deploy_place(sid, sq.center, sq.facing, sq.cols)

func set_run(squad_ids: Array, run: bool) -> void:
	for sid in squad_ids:
		var sq: Squad = squads[sid]
		if sq.order.has("run"):
			sq.order.run = run

func set_free_fire(squad_ids: Array, on: bool) -> void:
	for sid in squad_ids:
		squads[sid].free_fire = on

func army_alive(faction: int) -> int:
	var n = 0
	for sq in squads:
		if sq.faction == faction:
			n += sq.alive
	return n

func squad_width(sq: Squad) -> float:
	if sq.engine == "ram":
		return 8.4
	if sq.engine == "catapult":
		return 6.4
	if sq.slots_key == "":
		return EOKFormation.width_of(sq.formation, maxi(1, sq.alive), sq.cols, sq.spacing)
	return sq.width_cache

# ---------------------------------------------------------------- spatial hash
## P0.4 banner glyph per unit type: sword / spear / bow / horse.
static func banner_glyph(type_id: String) -> String:
	match type_id:
		"ram": return "ram"
		"catapult": return "catapult"
		"spear": return "spear"
		"archer", "crossbow": return "bow"
		"light_cav", "heavy_cav": return "horse"
		_: return "sword"

## P0.4 strength bar colour is fixed by faction: friendly green, enemy red.
static func hp_bar_color(faction: int) -> Color:
	return Color(0.30, 0.78, 0.32, 0.95) if faction == 0 else Color(0.85, 0.22, 0.16, 0.95)

## P0.5 one-line unit role (light vs heavy cavalry must read clearly).
static func role_text(sq: Squad) -> String:
	var key = "role_orc" if sq.faction == 1 else "role_zh"
	return str(sq.t.get(key, ""))

## P0.5 attack angle of attacker relative to defender facing.
## Returns "正面"/"侧翼"/"背后": facing is a real tactical resource.
static func attack_angle_label(attacker: Squad, defender: Squad) -> String:
	var rel = absf(angle_diff(defender.facing,
		angle_to(defender.center, attacker.center)))
	if rel > 2.1: return "背后"
	if rel > 1.05: return "侧翼"
	return "正面"

static func flank_multiplier(rel_angle: float) -> float:
	# P0.6 position decides: flank/rear hits land much harder
	if rel_angle > 2.1: return 2.0
	if rel_angle > 1.05: return 1.85  # P0.7: flank must beat ford-front
	return 1.0

## Explicit facing order: squad turns in place (takes time, cavalry
## slower). Works in deploy (instant snap via deploy_place) and battle.
func order_face(squad_ids: Array, facing: float, manual: bool = false) -> void:
	for sid in squad_ids:
		var sq: Squad = squads[sid]
		if sq.alive <= 0 or sq.routed:
			continue
		if manual and sq.auto:
			sq.auto_paused = true
		if phase == "deploy" and sq.faction == 0:
			deploy_place(sid, sq.center, facing, sq.cols)
		else:
			sq.face_target = facing

func corpse_count() -> int:
	var n = 0
	for s in soldiers:
		if not s.alive and s.death_time >= 0.0 and not s.escaped and not s.captured:
			n += 1
	return n

## Formation depth (front-to-back) of a squad at current strength.
func squad_depth(sq: Squad) -> float:
	if sq.engine == "ram":
		return 9.6
	if sq.engine == "catapult":
		return 6.0
	var rows = int(ceil(float(maxi(1, sq.alive)) / float(maxi(1, sq.cols))))
	return float(maxi(0, rows - 1)) * sq.spacing

## Centre distance at which two squads' front ranks meet weapon-to-weapon.
func contact_distance(a: Squad, b: Squad) -> float:
	return squad_depth(a) * 0.5 + squad_depth(b) * 0.5 + 0.95

## P0.7.1 Pursue steering (Reynolds): aim at where the target WILL be.
## Solves |target + vel*t - from| = speed*t for the earliest t >= 0.
static func intercept_point(from: Vector2, target_pos: Vector2,
		target_vel: Vector2, speed: float) -> Vector2:
	var rel = target_pos - from
	var a = target_vel.length_squared() - speed * speed
	var b = 2.0 * rel.dot(target_vel)
	var c = rel.length_squared()
	var t = -1.0
	if absf(a) < 0.001:
		if absf(b) > 0.001:
			t = -c / b
	else:
		var disc = b * b - 4.0 * a * c
		if disc >= 0.0:
			var sq = sqrt(disc)
			var t1 = (-b - sq) / (2.0 * a)
			var t2 = (-b + sq) / (2.0 * a)
			if t1 >= 0.0 and t2 >= 0.0:
				t = minf(t1, t2)
			elif t1 >= 0.0:
				t = t1
			elif t2 >= 0.0:
				t = t2
	if t < 0.0:
		# cannot truly intercept (target faster): lead by capped lookahead
		t = clampf(rel.length() / maxf(1.0, speed), 0.0, 2.5)
	return target_pos + target_vel * clampf(t, 0.0, 4.0)

## P0.7.1 pursuit = target is running away from us (or routed/retreating).
## A formed enemy advancing or standing keeps the P0.4 line lock.
func _is_pursuit(sq: Squad, tsq: Squad) -> bool:
	if tsq.routed or tsq.order.kind in ["retreat", "withdraw"]:
		return true
	var dir = tsq.center - sq.center
	if dir.length() < 0.1:
		return false
	var away = tsq.vel.dot(dir.normalized())
	var thresh = 0.35 if tsq.type in ["archer", "crossbow"] else 0.55
	return away > thresh and tsq.vel.length() > 0.9

func _rebuild_hash() -> void:
	hash_grid.clear()
	for s in soldiers:
		if not s.alive:
			continue
		var key = Vector2i(floori(s.pos.x / CELL), floori(s.pos.y / CELL))
		if hash_grid.has(key):
			hash_grid[key].append(s.id)
		else:
			hash_grid[key] = [s.id]

func _neighbors(pos: Vector2, radius: float) -> Array:
	var out: Array = []
	var c = Vector2i(floori(pos.x / CELL), floori(pos.y / CELL))
	var r = int(ceil(radius / CELL))
	for dx in range(-r, r + 1):
		for dy in range(-r, r + 1):
			var key = Vector2i(c.x + dx, c.y + dy)
			if hash_grid.has(key):
				out.append_array(hash_grid[key])
	return out

func _nearest_enemy(s: Soldier, radius: float, only_squad: int = -1) -> int:
	var best = -1
	var best_d = radius * radius
	var spos: Vector2 = s.pos
	var cx = floori(spos.x / CELL)
	var cy = floori(spos.y / CELL)
	var r = int(ceil(radius / CELL))
	for dx in range(-r, r + 1):
		for dy in range(-r, r + 1):
			var key = Vector2i(cx + dx, cy + dy)
			if not hash_grid.has(key):
				continue
			for nid in hash_grid[key]:
				var o: Soldier = soldiers[nid]
				if not o.alive or o.faction == s.faction:
					continue
				if only_squad >= 0 and o.squad != only_squad:
					continue
				var d = spos.distance_squared_to(o.pos)
				if d < best_d:
					best_d = d
					best = nid
	return best

# ---------------------------------------------------------------- main tick
func _nearest_enemy_to_point(point: Vector2, faction: int, radius: float,
		only_squad: int = -1) -> int:
	var best = -1
	var best_d = radius
	for nid in _neighbors(point, radius + CELL):
		var o: Soldier = soldiers[nid]
		if not o.alive or o.faction == faction:
			continue
		if siege and o.elev < 3.0 and wall_between(point, o.pos):
			continue  # P0.8.3 cannot fight through the wall
		if only_squad >= 0 and o.squad != only_squad:
			continue
		var d = point.distance_to(o.pos)
		# P0.7.1 finish the wounded: front ranks converge on hurt men
		# instead of spreading scratches evenly across the enemy line.
		var wound = 1.0 - clampf(o.hp / maxf(1.0, float(o.t.get("hp", 100.0))), 0.0, 1.0)
		var score = d - wound * 1.1
		if score < best_d:
			best_d = score
			best = nid
	return best

func tick(dt: float) -> void:
	if phase == "deploy":
		# frozen battlefield: no clock, no movement, no combat (P0.3)
		for s in soldiers:
			s.prev = s.pos
		stats.engaged = 0
		return
	time += dt
	tick_count += 1
	for s in soldiers:
		s.prev = s.pos
	_rebuild_hash()
	for sq in squads:
		var key = "%s|%d|%d|%s" % [sq.formation, sq.alive, sq.cols,
			str(sq.on_wall)]
		if key != sq.slots_key:
			sq.slots_key = key
			sq.slots_cache = _squad_slots(sq)
			sq.width_cache = EOKFormation.width_of(sq.formation, maxi(1, sq.alive), sq.cols, sq.spacing)
		if tick_count % 4 == 0:
			sq.lag = _avg_slot_lag(sq)
		sq.prev_center = sq.center
		_update_squad_anchor(sq, dt)
		# measured anchor velocity feeds Pursue prediction (P0.7.1)
		var inst_vel = (sq.center - sq.prev_center) / maxf(dt, 0.001)
		sq.vel = sq.vel.lerp(inst_vel, 0.55)
		sq.fwd = forward_of(sq.facing)
		sq.rgt = right_of(sq.facing)
	stats.engaged = 0
	for sq in squads:
		if sq.climbing and sq.alive <= 0:
			sq.climbing = false  # wiped on the ladders: no ghost ladders
		sq.fighting_count = 0
		sq.shooting_count = 0
		sq.under_fire_timer = maxf(0.0, sq.under_fire_timer - dt)
	for s in soldiers:
		_update_soldier(s, dt)
	_update_arrows(dt)
	for sq in squads:
		_update_morale(sq, dt)
		sq.inspire_cd = maxf(0.0, sq.inspire_cd - dt)
		sq.rally_buff = maxf(0.0, sq.rally_buff - dt)
		sq.flank_timer = maxf(0.0, sq.flank_timer - dt)
		sq.back_timer = maxf(0.0, sq.back_timer - dt)
		sq.charge_timer = maxf(0.0, sq.charge_timer - dt)
		sq.reveal_timer = maxf(0.0, sq.reveal_timer - dt)
		_update_hidden(sq)
		# P0.5 battle dust: marching/charge/melee kicks up visible dust
		sq.dust_timer -= dt
		if sq.alive > 0 and sq.dust_timer <= 0.0 and \
				(sq.speed_now > 2.1 or sq.fighting_count >= 4):
			# P0.6 cavalry charge dust trail: fast mounted = dense wake
			sq.dust_timer = (0.10 if sq.speed_now > 3.4 else 0.22) if sq.mounted else 0.5
			var alive_ids: Array = []
			for id in sq.soldier_ids:
				if soldiers[id].alive:
					alive_ids.append(id)
			for k in (6 if sq.mounted and sq.speed_now > 3.4 else 2):
				if alive_ids.is_empty():
					break
				var sd: Soldier = soldiers[alive_ids[rng.randi_range(0, alive_ids.size() - 1)]]
				events.append({"pos": Vector3(sd.pos.x,
					EOKTerrain.height(sd.pos.x, sd.pos.y) + 0.35, sd.pos.y),
					"kind": "dust"})
	_update_siege(dt)
	_check_victory()

## Anchor speed with cavalry acceleration + terrain (slope/river) factor.
func _anchor_speed(sq: Squad, run: bool, dir: Vector2, dt: float) -> float:
	var target = _squad_speed(sq, run)
	var tf = EOKTerrain.speed_factor(sq.center.x, sq.center.y, dir)
	if sq.mounted and EOKTerrain.in_river(sq.center.x, sq.center.y):
		tf = lerpf(tf, 1.0, 0.45)  # P0.7: horses/wolves ford easier than foot
	target *= tf
	if sq.mounted:
		var accel = 3.8 if sq.type == "light_cav" else 2.9
		if sq.engaged and not sq.pursuing and not sq.charging:
			target = minf(target, float(sq.t.get("walk", 3.2)) * 0.8)  # bogged in melee
		sq.speed_now = move_toward(sq.speed_now, target, accel * dt)
	else:
		sq.speed_now = target
	return sq.speed_now

func _squad_speed(sq: Squad, run: bool) -> float:
	var t: Dictionary = sq.t
	var v = float(t.get("run" if run else "walk", 2.3))
	v *= fatigue_mult(sq)
	if sq.pursuing and not sq.mounted and run:
		v *= 1.26  # P0.7.1 infantry pursuit pace: foot can run down archers
	if sq.formation == "shieldwall":
		v *= 0.72
	return v

func sim_order_move_internal(sq: Squad, dest: Vector2) -> void:
	sq.order = {"kind": "move", "pos": clamp_center(sq, dest), "run": true, "facing": -999.0, "cols": -1}
	sq.queue.clear()
	_sync_order_kind(sq)

## P0.7 ford routing: a squad ordered across a real river steers via
## the nearest ford instead of wading the deep channel. Direct when the
## destination is in/near the river itself (fighting for the bank), when
## already at a ford, or on dry/shallow-stream terrain kinds. Applies to
## AI, autonomous and manual orders alike; target points never change.
func river_waypoint(sq: Squad, dest: Vector2) -> Vector2:
	if EOKTerrain.river_strength() <= 0.6 or sq.engaged:
		return dest
	if EOKTerrain.river_distance(dest.x, dest.y) < 7.0:
		return dest
	var my_side = signf(sq.center.y - EOKTerrain.river_z(sq.center.x))
	var dest_side = signf(dest.y - EOKTerrain.river_z(dest.x))
	if my_side == 0.0 or dest_side == 0.0 or my_side == dest_side:
		return dest
	if EOKTerrain.ford_distance(sq.center.x, sq.center.y) < 8.0:
		return dest  # at a ford: cross straight to the objective
	var ford = EOKTerrain.nearest_ford(sq.center, dest)
	# aim just past the ford on the far bank so the crossing completes
	return ford + Vector2(0.0, dest_side * 7.0)

func _update_squad_anchor(sq: Squad, dt: float) -> void:
	if sq.alive <= 0:
		sq.engaged = false
		return
	var prev_center0: Vector2 = sq.center
	var o: Dictionary = sq.order
	if o.kind != "attack":
		sq.pursuing = false
		sq.pursuit_target = -1
		sq.charging = false
		sq.charge_speed = 0.0
	sq.order_kind = {"idle": 0, "move": 1, "attack": 2, "hold": 3, "retreat": 4, "withdraw": 5, "siege": 6, "stairs": 1}.get(o.kind, 0)
	sq.order_run = bool(o.get("run", false)) or bool(o.get("retreat", false))
	# proximity probe only; sq.engaged is set from real melee contact
	# (fighting_count, previous tick) so status never lies (P0.2).
	sq.engaged = sq.fighting_count >= 3
	sq.enemy_near = false
	sq.enemy_shootable = false
	for osq in squads:
		if osq.faction != sq.faction and osq.alive > 0:
			var cd: float = sq.center.distance_to(osq.center)
			if cd < 20.0:
				sq.enemy_near = true
			if cd < 50.0:
				sq.enemy_shootable = true
	# charge regroup rule: momentum bleeds off in melee; once bogged down
	# the squad must disengage and regroup before it can impact again
	if sq.engaged and sq.mounted and not sq.pursuing and not sq.charging:
		sq.speed_now = move_toward(sq.speed_now, float(sq.t.get("walk", 3.2)) * 0.7, 2.4 * dt)
	if sq.engaged and sq.speed_now < 3.0 and not sq.pursuing:
		sq.charge_cd = maxf(sq.charge_cd, 6.0)
	elif not sq.engaged and sq.charge_cd > 0.0:
		sq.charge_cd -= dt
	# skirmish mode: missile troops keep their distance automatically
	if sq.type in ["archer", "crossbow"] and not sq.routed and not sq.on_wall and not sq.stairing \
			and o.kind in ["idle", "hold"]:
		for osq in squads:
			if osq.faction != sq.faction and osq.alive > 0 and not osq.routed \
					and sq.center.distance_to(osq.center) < 19.0:
				var away = sq.center + (sq.center - osq.center).normalized() * 17.0
				sim_order_move_internal(sq, away)
				break
	match o.kind:
		"withdraw":
			var home_w = Vector2(sq.center.x, 90.0 if sq.faction == 0 else -90.0)
			var wto = river_waypoint(sq, home_w) - sq.center
			if wto.length() > 1.0:
				sq.facing = _turn_toward(sq.facing, atan2(wto.x, wto.y), 1.4 * dt)
				var wspeed = _anchor_speed(sq, false, wto.normalized(), dt)
				sq.center += wto.normalized() * minf(wto.length(), wspeed * dt)
			if (sq.faction == 0 and sq.center.y > 84.0) or \
					(sq.faction == 1 and sq.center.y < -84.0):
				sq.withdrawn = true
				for id in sq.soldier_ids:
					var sd: Soldier = soldiers[id]
					if sd.alive:
						sd.escaped = true
						sd.alive = false
						sd.state = ST_DEAD
						sd.pose = 11
						sq.escaped_count += 1
						stats.escaped[sq.faction] += 1
				sq.alive = 0
		"move":
			var dest: Vector2 = o.pos
			var steer: Vector2 = wall_waypoint(sq, river_waypoint(sq, dest))
			var to = steer - sq.center
			var dist = to.length()
			var run: bool = o.get("run", false)
			if sq.center.distance_to(dest) < 0.6:
				if sq.has_meta("wait_dest"):
					var wd: Vector2 = sq.get_meta("wait_dest")
					if gate_broken or _wall_breached_at(wd.x):
						sq.remove_meta("wait_dest")
						order_move([sq.id], wd, true, false)
					else:
						sq.facing = _turn_toward(sq.facing, PI, 1.2 * dt)
					return
				if float(o.get("facing", -999.0)) > -900.0:
					sq.facing = _turn_toward(sq.facing, float(o.facing), 1.6 * dt)
					if absf(angle_diff(sq.facing, float(o.facing))) < 0.03:
						_next_order(sq)
				else:
					_next_order(sq)
			else:
				var desired = atan2(to.x, to.y)
				if float(o.get("facing", -999.0)) > -900.0 and dist < 9.0:
					desired = float(o.facing)
				var turn_rate = (0.85 if sq.mounted else 1.5) * (1.0 - 0.35 * clampf(sq.speed_now / 8.0, 0.0, 1.0))
				sq.facing = _turn_toward(sq.facing, desired, turn_rate * dt)
				# anchor waits if the men are strung out
				var lag: float = sq.lag
				var speed = _anchor_speed(sq, run, to.normalized(), dt) * clampf(1.11 - lag * 0.06, 0.45, 1.0)  # P0.7 anchor waits for stragglers
				sq.center += to.normalized() * minf(dist, speed * dt)
				sq.fatigue = clampf(sq.fatigue + dt * ((2.3 if sq.type == "heavy_cav" else 1.5) if run else 0.35), 0.0, 100.0)
		"attack":
			var tsq: Squad = squads[int(o.target_squad)]
			if tsq.alive <= 0:
				sq.pursuing = false
				sq.charging = false
				_next_order(sq)
				return
			if sq.engine == "catapult":
				# bombard the enemy squad from range, never close in
				if sq.ammo <= 0:
					sq.order = {"kind": "hold"}
					_sync_order_kind(sq)
					return
				var cdist = sq.center.distance_to(tsq.center)
				if cdist > 66.0:
					_siege_move_toward(sq, tsq.center + (sq.center - tsq.center).normalized() * 56.0, dt)
					return
				sq.facing = _turn_toward(sq.facing, angle_to(sq.center, tsq.center), 0.8 * dt)
				sq.engine_cd -= dt
				sq.engine_anim = clampf(1.0 - sq.engine_cd / 9.0, 0.0, 1.0)
				if sq.engine_cd <= 0.0 and sq.fighting_count < 3:
					sq.engine_cd = 9.0
					sq.ammo -= 1
					_launch_stone(sq, tsq.center, "plaza")
				return
			# P0.8.2: melee foot cannot fight across the wall face; if
			# the target changed elevation after the order, route via
			# stairs (inside) or ladders (attacker outside) instead of
			# grinding against the wall forever.
			if siege and sq.engine == "" and not sq.mounted \
					and sq.type not in ["archer", "crossbow"] \
					and not sq.climbing and not sq.stairing \
					and sq.on_wall != tsq.on_wall:
				if sq.on_wall:
					_order_stairs(sq, tsq.center, true, false, tsq.id)
				elif sq.center.y < WALL_Z - 2.0:
					_order_stairs(sq, Vector2(tsq.center.x, WALL_Z), true, false, tsq.id)
				elif sq.faction == attacker_faction and not gate_broken:
					order_siege([sq.id], "wall:%d" % int(clampf(tsq.center.x, -60.0, 60.0)), false, tsq.center)
					sq.queue = [{"kind": "attack", "target_squad": tsq.id, "run": true}]
				return
			var to: Vector2 = tsq.center - sq.center
			var dist = to.length()
			var contact = contact_distance(sq, tsq)
			# P0.7.1 pursuit state: fleeing/routed target -> intercept chase,
			# no contact-distance stop, no lag brake, no engaged brake.
			sq.pursuing = _is_pursuit(sq, tsq)
			sq.pursuit_target = tsq.id if sq.pursuing else -1
			# TW charge lock: run-up inside 30m banks charge state; a
			# skirmishing target pulling back cannot cancel it.
			if sq.mounted and sq.charge_cd <= 0.0 and not sq.charging \
					and dist < 30.0 and dist > contact * 0.65 \
					and (bool(o.get("run", false)) or dist > 13.0):
				sq.charging = true
				sq.charge_speed = sq.speed_now
			if sq.charging:
				sq.charge_speed = maxf(sq.charge_speed, sq.speed_now)
				if dist > 44.0:
					sq.charging = false  # target escaped the charge window
					sq.charge_speed = 0.0
			var run: bool = o.get("run", false) or dist > 18.0 or sq.pursuing or sq.charging
			# Pursue: aim at the predicted intercept point, not current pos.
			var my_speed = maxf(1.5, _squad_speed(sq, true))
			var aim: Vector2 = intercept_point(sq.center, tsq.center, tsq.vel, my_speed)
			var steer_to: Vector2 = aim - sq.center
			if dist > maxf(contact + 6.0, 26.0) and not sq.pursuing:
				# P0.7: long crossings route via a ford; close combat
				# across the bank stays direct (line lock preserved)
				steer_to = wall_waypoint(sq, river_waypoint(sq, tsq.center)) - sq.center
			if steer_to.length() > 0.1:
				sq.facing = _turn_toward(sq.facing, atan2(steer_to.x, steer_to.y),
					(1.15 if sq.mounted else 1.8) * dt)
			# NOTE: never gate on sq.engaged (any enemy near): an attack order
			# on a far squad must keep marching even if another enemy is close.
			if sq.pursuing:
				# ride/run THROUGH the predicted position: anchor does not
				# stop at contact distance while the prey keeps fleeing.
				var pspeed = _anchor_speed(sq, true, steer_to.normalized(), dt)
				if steer_to.length() > 0.4:
					sq.center += steer_to.normalized() * minf(steer_to.length(), pspeed * dt)
				sq.fatigue = clampf(sq.fatigue + dt * ((2.2 if sq.type == "heavy_cav" else 1.4) if run else 0.35), 0.0, 100.0)
			elif dist > contact:
				var lag: float = sq.lag
				var brake = 1.0 if sq.charging else clampf(1.11 - lag * 0.06, 0.45, 1.0)
				var speed = _anchor_speed(sq, run, steer_to.normalized(), dt) * brake
				var step_cap = dist - contact
				if steer_to.length() < dist - 0.01:
					step_cap = steer_to.length()  # ford waypoint leg
				if steer_to.length() > 0.1:
					sq.center += steer_to.normalized() * minf(step_cap, speed * dt)
				sq.fatigue = clampf(sq.fatigue + dt * ((2.2 if sq.type == "heavy_cav" else 1.4) if run else 0.35), 0.0, 100.0)
			elif sq.charging and dist > contact * 0.70 and \
					(absf(angle_diff(tsq.facing, angle_to(tsq.center, sq.center))) > 1.05
					or tsq.type in ["archer", "crossbow"] or tsq.routed):
				# charge penetration: momentum carries the anchor into the
				# enemy formation instead of halting at the front rank.
				# A formed frontal line stops the horses (no penetration).
				var cspeed = _anchor_speed(sq, true, steer_to.normalized(), dt)
				sq.center += steer_to.normalized() * minf(dist - contact * 0.70, cspeed * dt)
			# momentum spent in contact: charge speed bleeds off unless
			# still pursuing fleeing prey (no infinite banked impacts)
			if sq.charging and not sq.pursuing and dist <= contact * 1.05:
				sq.speed_now = move_toward(sq.speed_now,
					float(sq.t.get("walk", 3.2)) * 0.7, 2.6 * dt)
			# charge spent once bogged at low speed in contact (not pursuing)
			if sq.charging and not sq.pursuing and dist <= contact * 1.02 \
					and sq.speed_now < 3.0:
				sq.charging = false
				sq.charge_speed = 0.0
				sq.charge_cd = maxf(sq.charge_cd, 6.0)
		"siege":
			_update_siege_order(sq, dt)
		"stairs":
			_update_stairs(sq, dt)
		"retreat":
			# routed: anchor runs for the home edge and off the field.
			# (P0.1 bug: target z=+-66 sat inside the +-82 soldier clamp and
			# men piled into a mutually-blocking heap at the screen edge.)
			var home = Vector2(sq.center.x, 92.0 if sq.faction == 0 else -92.0)
			var rto = home - sq.center
			if rto.length() > 1.0:
				sq.facing = _turn_toward(sq.facing, atan2(rto.x, rto.y), 1.6 * dt)
				var rspeed = _anchor_speed(sq, true, rto.normalized(), dt)
				sq.center += rto.normalized() * minf(rto.length(), rspeed * dt)
		_:
			pass
	if not sq.routed and o.kind not in ["retreat", "withdraw"]:
		sq.center = clamp_center(sq, sq.center)
	# P0.5 explicit facing: turn in place at a real turn rate
	if sq.face_target > -900.0 and o.kind in ["idle", "hold", "move"]:
		var frate = 0.75 if sq.mounted else 1.35
		sq.facing = _turn_toward(sq.facing, sq.face_target, frate * dt)
		if absf(angle_diff(sq.facing, sq.face_target)) < 0.02:
			sq.face_target = -999.0
	elif sq.engaged and o.kind in ["idle", "hold"]:
		#被绕侧时转身应对: face the nearest engaged enemy
		var foe: Squad = null
		var bd = 1e9
		for osq in squads:
			if osq.faction != sq.faction and osq.alive > 0 and not osq.routed:
				var dd: float = sq.center.distance_to(osq.center)
				if dd < bd:
					bd = dd
					foe = osq
		if foe != null and bd < contact_distance(sq, foe) + 5.0:
			var want = angle_to(sq.center, foe.center)
			if absf(angle_diff(sq.facing, want)) > 0.55:
				sq.facing = _turn_toward(sq.facing, want,
					(0.65 if sq.mounted else 1.1) * dt)
	_line_push(sq, dt)
	_apply_wall_barrier(sq, prev_center0)
	_watchdog(sq, dt)
	if sq.order.kind == "idle" or sq.order.kind == "hold":
		sq.fatigue = clampf(sq.fatigue - dt * 1.6, 0.0, 100.0)
		sq.speed_now = move_toward(sq.speed_now, 0.0, 3.0 * dt)


## P0.8 siege order execution: ram to the gate, catapult bombardment,
## foot ladders. Movement reuses the anchor; contact work is timed
## cycles with real structure damage. Crew in melee abandons the
## engine (TW rule) until the fight clears.
func _update_siege_order(sq: Squad, dt: float) -> void:
	if sq.engine_dead:
		sq.order = {"kind": "hold"}
		_sync_order_kind(sq)
		return
	var target: String = str(sq.order.get("target", "gate"))
	var tp = structure_pos(target)
	if sq.engine == "ram":
		if gate_broken:
			sq.order = {"kind": "hold"}
			_sync_order_kind(sq)
			return
		var stand = Vector2(0, WALL_Z + 7.4)
		if sq.center.distance_to(stand) > 1.0:
			_siege_move_toward(sq, stand, dt)
			sq.engine_anim = 0.0
			return
		sq.facing = _turn_toward(sq.facing, PI, 1.2 * dt)
		if sq.fighting_count >= 3:
			sq.engine_anim = 0.0  # crew dropped the ram to fight
			return
		sq.engine_cd -= dt
		sq.engine_anim = clampf(1.0 - sq.engine_cd / 3.2, 0.0, 1.0)
		if sq.engine_cd <= 0.0:
			sq.engine_cd = 3.2
			var efrac = clampf(sq.engine_hp / maxf(1.0, sq.engine_max), 0.0, 1.0)
			_damage_structure("gate", 62.0 * clampf(float(sq.alive) / float(sq.full), 0.35, 1.0)
				* (0.35 + 0.65 * efrac))
			stats.gate_hits += 1
			last_wall_hit_pos = Vector2(0, WALL_Z)
			events.append({"pos": Vector3(rng.randf_range(-2.5, 2.5),
				EOKTerrain.height(0, WALL_Z) + 2.2, WALL_Z + 1.8), "kind": "splinter"})
			events.append({"pos": Vector3(0, EOKTerrain.height(0, WALL_Z) + 2.6,
				WALL_Z + 2.0), "kind": "wall_dust"})
			for k in 8:
				events.append({"pos": Vector3(rng.randf_range(-3.0, 3.0),
					EOKTerrain.height(0, WALL_Z) + 0.5, WALL_Z + rng.randf_range(0.5, 3.0)),
					"kind": "dust"})
			log_event("ramhit", "冲车撞击城门!", 9.0)
		return
	if sq.engine == "catapult":
		if sq.ammo <= 0:
			sq.order = {"kind": "hold"}
			_sync_order_kind(sq)
			log_event("catammo%d" % sq.id, "投石车弹药耗尽", 9999.0)
			return
		if _structure_dead(target):
			var nxt = _next_structure_target()
			if nxt == "":
				sq.order = {"kind": "hold"}
				_sync_order_kind(sq)
				return
			sq.order = {"kind": "siege", "target": nxt, "run": true}
			return
		var dist = sq.center.distance_to(tp)
		if dist > 66.0:
			_siege_move_toward(sq, tp + (sq.center - tp).normalized() * 58.0, dt)
			return
		sq.facing = _turn_toward(sq.facing, angle_to(sq.center, tp), 0.8 * dt)
		if sq.fighting_count >= 3:
			return  # crew fighting, no shots
		sq.engine_cd -= dt
		sq.engine_anim = clampf(1.0 - sq.engine_cd / 9.0, 0.0, 1.0)
		if sq.engine_cd <= 0.0 and absf(angle_diff(sq.facing, angle_to(sq.center, tp))) < 0.25:
			sq.engine_cd = 9.0
			sq.ammo -= 1
			_launch_stone(sq, tp, target)
			log_event("catfire", "投石车抛射!", 9.0)
		return
	# foot: gate = hew at the doors, wall/tower = ladders
	if target == "gate":
		if gate_broken:
			sim_order_move_internal(sq, PLAZA)
			return
		var gstand = Vector2(clampf(sq.center.x, -4.5, 4.5), WALL_Z + 4.6)
		if sq.center.distance_to(gstand) > 1.2:
			_siege_move_toward(sq, gstand, dt)
			return
		sq.facing = _turn_toward(sq.facing, PI, 1.6 * dt)
		sq.engine_cd -= dt
		if sq.engine_cd <= 0.0:
			sq.engine_cd = 2.6
			_damage_structure("gate", 7.0 * clampf(float(sq.alive) / 30.0, 0.3, 1.6))
			events.append({"pos": Vector3(rng.randf_range(-3.0, 3.0),
				EOKTerrain.height(0, WALL_Z) + 1.6, WALL_Z), "kind": "splinter"})
		return
	var lx = clampf(tp.x, -62.0, 62.0)
	if absf(lx) < 9.0:
		lx = 11.0 if lx >= 0.0 else -11.0  # ladders beside the gatehouse
	sq.ladder_x = lx
	if sq.on_wall:
		sq.order = {"kind": "hold"}
		_sync_order_kind(sq)
		return
	if sq.climbing:
		return  # soldiers drive the climb; anchor waits on the wall line
	var base = Vector2(lx, WALL_Z + 6.2)
	if sq.center.distance_to(base) > 1.4:
		_siege_move_toward(sq, base, dt)
		return
	# P0.8.3 ladders up: TWO ladders, men file up ONE at a time per
	# ladder (headway CLIMB_HEADWAY, climb CLIMB_TIME). The rest queue
	# in single file behind their ladder foot, exposed. No more whole
	# squad pouring over the parapet at once (Hao playtest defect).
	sq.climbing = true
	sq.ladder_placed = true
	sq.center = Vector2(lx, WALL_Z)
	sq.facing = PI
	sq.fwd = forward_of(PI)
	sq.rgt = right_of(PI)
	var lane_count = [0, 0]
	for id in sq.soldier_ids:
		var sd: Soldier = soldiers[id]
		if sd.alive:
			var lane = 0 if lane_count[0] <= lane_count[1] else 1
			sd.climb_lane = lane
			sd.climb_t = -float(lane_count[lane]) * CLIMB_HEADWAY
			sd.climb_from = sd.pos
			sd.falling = false
			sd.top_timer = 0.0
			sd.target = -1
			lane_count[lane] += 1
	# reserve start slots so pushed-off men rejoining later can never
	# bunch up against a man who just started (spacing guarantee)
	sq.ladder_next = [time + float(lane_count[0]) * CLIMB_HEADWAY,
		time + float(lane_count[1]) * CLIMB_HEADWAY]
	log_event("ladder%d" % sq.id, "%s 架云梯攀墙!" % sq.name, 6.0)

func _siege_move_toward(sq: Squad, dest: Vector2, dt: float) -> void:
	var steer = wall_waypoint(sq, dest)
	var to = steer - sq.center
	if to.length() < 0.1:
		return
	sq.facing = _turn_toward(sq.facing, atan2(to.x, to.y),
		(0.8 if sq.engine != "" else 1.5) * dt)
	var speed = _anchor_speed(sq, sq.engine == "", to.normalized(), dt)
	speed *= clampf(1.11 - sq.lag * 0.06, 0.45, 1.0)
	sq.center += to.normalized() * minf(to.length(), speed * dt)
	sq.fatigue = clampf(sq.fatigue + dt * 0.8, 0.0, 100.0)

func _damage_structure(target: String, dmg: float) -> void:
	if target == "gate":
		if gate_broken:
			return
		gate_hp = maxf(0.0, gate_hp - dmg)
		if gate_hp <= 0.0:
			gate_broken = true
			stats.structure_down += 1
			last_wall_hit_pos = Vector2(0, WALL_Z)
			events.append({"pos": Vector3(0, EOKTerrain.height(0, WALL_Z) + 3.2,
				WALL_Z + 1.6), "kind": "wall_dust"})
			log_event("gatebreak", "城门被攻破!")
			for sq in squads:
				if sq.alive > 0 and not sq.routed:
					sq.morale = clampf(sq.morale + (-13.0 if sq.faction == defender_faction() else 6.0), 0.0, 100.0)
			for k in 26:
				events.append({"pos": Vector3(rng.randf_range(-5.0, 5.0),
					EOKTerrain.height(0, WALL_Z) + rng.randf_range(0.4, 3.4),
					WALL_Z + rng.randf_range(-1.5, 2.5)),
					"kind": "splinter" if k % 2 == 0 else "dust"})
	elif target.begins_with("tower"):
		var tw: Dictionary = towers[int(target.substr(5))]
		if tw.dead:
			return
		tw.hp = maxf(0.0, float(tw.hp) - dmg)
		if float(tw.hp) <= 0.0:
			tw.dead = true
			stats.structure_down += 1
			last_wall_hit_pos = Vector2(float(tw.x), WALL_Z)
			events.append({"pos": Vector3(float(tw.x),
				EOKTerrain.height(float(tw.x), WALL_Z) + 6.0, WALL_Z),
				"kind": "wall_dust"})
			log_event("towerdown", "箭塔被摧毁!")
			for k in 22:
				events.append({"pos": Vector3(float(tw.x) + rng.randf_range(-3.0, 3.0),
					EOKTerrain.height(float(tw.x), WALL_Z) + rng.randf_range(1.0, 8.0),
					WALL_Z + rng.randf_range(-2.0, 2.0)),
					"kind": "rock" if k % 2 == 0 else "dust"})
	elif target.begins_with("wall:"):
		var wx = float(target.substr(5))
		var best: Dictionary = {}
		var bd = 1e9
		for seg in wall_segs:
			if not seg.breached and absf(float(seg.x) - wx) < bd:
				bd = absf(float(seg.x) - wx)
				best = seg
		if best.is_empty():
			return
		best.hp = maxf(0.0, float(best.hp) - dmg)
		if float(best.hp) <= 0.0:
			best.breached = true
			stats.structure_down += 1
			last_wall_hit_pos = Vector2(float(best.x), WALL_Z)
			events.append({"pos": Vector3(float(best.x),
				EOKTerrain.height(float(best.x), WALL_Z) + 3.4, WALL_Z + 1.4),
				"kind": "wall_dust"})
			log_event("wallbreach", "城墙被砸出缺口!")
			for k in 24:
				events.append({"pos": Vector3(float(best.x) + rng.randf_range(-5.0, 5.0),
					EOKTerrain.height(float(best.x), WALL_Z) + rng.randf_range(0.4, 6.0),
					WALL_Z + rng.randf_range(-2.0, 2.0)),
					"kind": "rock" if k % 2 == 0 else "dust"})

func _launch_stone(sq: Squad, tp: Vector2, target: String) -> void:
	var from = Vector3(sq.center.x, EOKTerrain.height(sq.center.x, sq.center.y) + 3.4,
		sq.center.y)
	var aim = tp + Vector2(rng.randfn(0.0, 2.6), rng.randfn(0.0, 1.8))
	var to_y = EOKTerrain.height(aim.x, aim.y) + (4.6 if target != "plaza" else 0.4)
	var flight = clampf(sq.center.distance_to(tp) / 21.0, 1.4, 3.0)
	var vel = (Vector3(aim.x, to_y, aim.y) - from) / flight
	vel.y += 0.5 * 14.0 * flight
	var efrac2 = clampf(sq.engine_hp / maxf(1.0, sq.engine_max), 0.0, 1.0) \
		if sq.engine != "" else 1.0
	stones.append({"pos": from, "prev": from, "vel": vel, "target": target,
		"aim": aim, "faction": sq.faction, "age": 0.0, "prev_age": 0.0,
		"power": 0.45 + 0.55 * efrac2})

func _update_stones(dt: float) -> void:
	var kept: Array = []
	for st in stones:
		st.prev = st.pos
		st.prev_age = float(st.get("age", 0.0))
		st.age = float(st.get("age", 0.0)) + dt
		st.vel.y -= 14.0 * dt
		st.pos += st.vel * dt
		var ground = EOKTerrain.height(st.pos.x, st.pos.z)
		var hit_y = ground + (4.6 if str(st.target) != "plaza" \
			and absf(st.pos.z - WALL_Z) < 3.2 else 0.35)
		if st.pos.y > hit_y:
			kept.append(st)
			continue
		# impact: structure damage + area damage to men
		var aim: Vector2 = st.aim
		var tgt: String = str(st.target)
		var power = float(st.get("power", 1.0))
		if tgt == "gate":
			_damage_structure("gate", 72.0 * power)
		elif tgt.begins_with("tower"):
			_damage_structure(tgt, 88.0 * power)
		elif tgt.begins_with("wall:"):
			_damage_structure(tgt, 96.0 * power)
		if tgt != "plaza":
			# P0.8.3 stone-on-masonry: dust burst + falling rubble + sound
			stats.wall_hits += 1
			last_wall_hit_pos = Vector2(st.pos.x, st.pos.z)
			events.append({"pos": Vector3(st.pos.x, hit_y + 0.6, st.pos.z + 1.2),
				"kind": "wall_dust"})
			for k in 7:
				events.append({"pos": Vector3(st.pos.x + rng.randf_range(-2.6, 2.6),
					hit_y + rng.randf_range(0.4, 2.6), st.pos.z + rng.randf_range(0.6, 2.4)),
					"kind": "rock"})
		for nid in _neighbors(Vector2(st.pos.x, st.pos.z), 5.5):
			var o: Soldier = soldiers[nid]
			if not o.alive:
				continue
			var d = Vector2(st.pos.x, st.pos.z).distance_to(o.pos)
			if d < 5.0:
				_apply_damage(o, 58.0 * power * clampf(1.1 - d * 0.18, 0.2, 1.0),
					Vector2(st.pos.x, st.pos.z), null, 18.0, true)
		events.append({"pos": Vector3(st.pos.x, hit_y + 0.4, st.pos.z), "kind": "impact"})
		for k in 10:
			events.append({"pos": Vector3(st.pos.x + rng.randf_range(-2.4, 2.4),
				hit_y + rng.randf_range(0.2, 1.4), st.pos.z + rng.randf_range(-2.4, 2.4)),
				"kind": "rock" if k % 3 == 0 else "dust"})
	stones = kept

## P0.8.3 engine durability: bolts chew the machine; at 0 it is a
## wreck, the crew abandons it and flees. Returns true if destroyed.
func _damage_engine(sq: Squad, dmg: float, hit_pos: Vector3) -> bool:
	if sq.engine == "" or sq.engine_dead:
		return false
	sq.engine_hp = maxf(0.0, sq.engine_hp - dmg)
	for k in 10:
		events.append({"pos": hit_pos + Vector3(rng.randf_range(-1.4, 1.4),
			rng.randf_range(-0.6, 1.2), rng.randf_range(-1.4, 1.4)),
			"kind": "splinter" if k % 2 == 0 else "dust"})
	events.append({"pos": hit_pos, "kind": "impact"})
	if sq.engine_hp > 0.0:
		return false
	sq.engine_dead = true
	stats.structure_down += 1
	last_wall_hit_pos = sq.center
	for k in 16:
		events.append({"pos": Vector3(sq.center.x + rng.randf_range(-2.6, 2.6),
			EOKTerrain.height(sq.center.x, sq.center.y) + rng.randf_range(0.4, 3.4),
			sq.center.y + rng.randf_range(-2.6, 2.6)),
			"kind": "splinter" if k % 3 == 0 else "dust"})
	log_event("enginedown%d" % sq.id, "%s 被弩炮摧毁!" % sq.name)
	sq.shattered = true
	_rout_squad(sq)  # crew abandons the wreck and flees
	return true

## P0.8.3 ballista bolts: thick, fast, flat trajectory. Hit engines
## for real durability damage, pierce infantry files with knockback,
## smash into masonry with dust when they strike the wall.
func _update_bolts(dt: float) -> void:
	var kept: Array = []
	for b in bolts:
		b.prev = b.pos
		b.prev_age = float(b.age)
		b.age = float(b.age) + dt
		b.vel.y -= 14.0 * dt
		b.pos += b.vel * dt
		var pos: Vector3 = b.pos
		var ground = EOKTerrain.height(pos.x, pos.z)
		var done = false
		# engine hit: footprint ellipse in the machine's local frame
		var tsq: Squad = squads[int(b.target_squad)] if int(b.target_squad) >= 0 else null
		if tsq != null and tsq.engine != "" and not tsq.engine_dead \
				and tsq.alive > 0:
			var rel = Vector2(pos.x, pos.z) - tsq.center
			var lx = rel.dot(tsq.rgt)
			var lz = rel.dot(tsq.fwd)
			var hx = 2.6 if tsq.engine == "ram" else 2.4
			var hz = 4.3 if tsq.engine == "ram" else 3.3
			if absf(lx) < hx and absf(lz) < hz and pos.y < ground + 5.0:
				stats.bolt_hits += 1
				last_wall_hit_pos = tsq.center
				var frac_before = tsq.engine_hp / maxf(1.0, tsq.engine_max)
				_damage_engine(tsq, BOLT_ENGINE_DMG, pos)
				# splinters wound the crew at their stations
				var crew_hit = 0
				for nid in _neighbors(Vector2(pos.x, pos.z), 4.0):
					var o: Soldier = soldiers[nid]
					if o.alive and o.squad == tsq.id and crew_hit < 1:
						_apply_damage(o, 44.0, Vector2(pos.x, pos.z), null, 10.0, true)
						crew_hit += 1
				log_event("bolthit%d" % tsq.id,
					"弩炮命中%s! 器械 %d%%" % [tsq.name,
					int(tsq.engine_hp / maxf(1.0, tsq.engine_max) * 100.0)], 4.0)
				done = true
		# infantry pierce: men along the bolt's path are hurled back
		if not done and pos.y < ground + 2.6:
			var dir2 = Vector2(b.vel.x, b.vel.z)
			if dir2.length() > 0.1:
				dir2 = dir2.normalized()
			var hits = 0
			for nid in _neighbors(Vector2(pos.x, pos.z), 2.6):
				var o: Soldier = soldiers[nid]
				if not o.alive or o.faction == int(b.faction):
					continue
				if absf((pos.y - ground) - (o.elev + 0.9)) > 1.9:
					continue
				if Vector2(pos.x, pos.z).distance_to(o.pos) < 1.05 and hits < 4:
					o.knock += dir2 * 6.5
					if o.state != ST_ATTACK:
						o.state = ST_HIT
						o.timer = rng.randf_range(0.5, 0.85)
						o.pose = 10
					_apply_damage(o, 88.0, Vector2(pos.x, pos.z) - dir2 * 2.0,
						null, 22.0, true)
					hits += 1
			if hits > 0:
				stats.bolt_hits += 1
				events.append({"pos": pos, "kind": "impact"})
				for k in 6:
					events.append({"pos": pos + Vector3(rng.randf_range(-0.8, 0.8),
						rng.randf_range(-0.3, 0.7), rng.randf_range(-0.8, 0.8)),
						"kind": "dust"})
				done = true
		# masonry: bolt strikes the wall face / parapet
		if not done and siege and b.vel.z < 0.0 and absf(pos.x) < WALL_HALF_X \
				and absf(pos.z - WALL_Z) < 2.1 \
				and pos.y > ground + 0.4 and pos.y < ground + WALL_H + 1.6 \
				and absf(pos.x) > GATE_HALF:
			stats.bolt_hits += 1
			stats.wall_hits += 1
			last_wall_hit_pos = Vector2(pos.x, WALL_Z)
			_damage_structure("wall:%d" % int(pos.x), 7.0)
			events.append({"pos": Vector3(pos.x, pos.y, WALL_Z + 2.0),
				"kind": "wall_dust"})
			for k in 6:
				events.append({"pos": Vector3(pos.x + rng.randf_range(-1.2, 1.2),
					pos.y + rng.randf_range(-0.8, 0.8), WALL_Z + rng.randf_range(1.4, 2.6)),
					"kind": "rock"})
			done = true
		if not done and pos.y <= ground + 0.12:
			events.append({"pos": Vector3(pos.x, ground + 0.35, pos.z),
				"kind": "impact"})
			for k in 5:
				events.append({"pos": Vector3(pos.x + rng.randf_range(-1.0, 1.0),
					ground + rng.randf_range(0.2, 0.9), pos.z + rng.randf_range(-1.0, 1.0)),
					"kind": "dust"})
			done = true
		if not done and float(b.age) < 4.0:
			kept.append(b)
	bolts = kept

## Tower ballistae + plaza capture, ticked with the battle.
func _update_siege(dt: float) -> void:
	if not siege or phase != "battle":
		return
	_update_stones(dt)
	_update_bolts(dt)
	# wrecked engines smoulder where they died
	for sq in squads:
		if sq.engine_dead and rng.randf() < dt * 1.6:
			events.append({"pos": Vector3(sq.center.x + rng.randf_range(-1.6, 1.6),
				EOKTerrain.height(sq.center.x, sq.center.y) + rng.randf_range(2.2, 3.6),
				sq.center.y + rng.randf_range(-1.6, 1.6)), "kind": "smoke"})
	for tw in towers:
		tw.recoil = maxf(0.0, float(tw.get("recoil", 0.0)) - dt * 2.4)
		if tw.dead:
			tw.smoke_t = float(tw.smoke_t) - dt
			if float(tw.smoke_t) <= 0.0:
				tw.smoke_t = 0.55
				events.append({"pos": Vector3(float(tw.x) + rng.randf_range(-1.6, 1.6),
					EOKTerrain.height(float(tw.x), WALL_Z) + 8.6,
					WALL_Z + rng.randf_range(-1.2, 1.2)), "kind": "smoke"})
			continue
		var tpos = Vector2(float(tw.x), WALL_Z)
		# P0.8.3 priority: ram first, then catapult, then climbers, then
		# nearest attacker; range covers the whole deployment area
		var best: Squad = null
		var best_score = 1e9
		for sq in squads:
			if sq.faction != attacker_faction or sq.alive <= 0 or sq.routed \
					or sq.engine_dead:
				continue
			var d = tpos.distance_to(sq.center)
			if d > BALLISTA_RANGE:
				continue
			var score = d
			if sq.engine == "ram":
				score += 0.0
			elif sq.engine == "catapult":
				score += 9.0
			elif sq.climbing:
				score += 400.0
			else:
				score += 800.0
			if score < best_score:
				best_score = score
				best = sq
		if best != null:
			tw.aim = best.center  # renderer tracks the machine onto it
		tw.cd = float(tw.cd) - dt
		if float(tw.cd) > 0.0:
			continue
		if best == null:
			tw.cd = 0.8
			continue
		tw.cd = BALLISTA_CD * rng.randf_range(0.92, 1.08)
		tw.recoil = 1.0
		tw.last_target = best.id
		stats.bolt_fired += 1
		var aim = best.center
		var aim_elev = 2.1
		if best.engine == "":
			# shoot a real man: highest climber, else a random soldier
			var targets: Array = []
			for id in best.soldier_ids:
				if soldiers[id].alive:
					targets.append(id)
			if targets.is_empty():
				continue
			var tg: Soldier = soldiers[targets[rng.randi_range(0, targets.size() - 1)]]
			if best.climbing:
				for id in targets:
					if soldiers[id].elev > tg.elev:
						tg = soldiers[id]
			aim = tg.pos + Vector2(rng.randfn(0.0, 1.15), rng.randfn(0.0, 1.15))
			aim_elev = tg.elev + 0.95
		else:
			# partial lead only: a moving engine is not a guaranteed hit
			aim = best.center + best.vel * 0.55 \
				+ Vector2(rng.randfn(0.0, 1.45), rng.randfn(0.0, 1.45))
		var from = Vector3(tpos.x, EOKTerrain.height(tpos.x, tpos.y) + WALL_H + 3.1, tpos.y)
		var to = Vector3(aim.x, EOKTerrain.height(aim.x, aim.y) + aim_elev, aim.y)
		var flight = clampf(from.distance_to(to) / 47.0, 0.35, 1.9)
		var vel = (to - from) / flight
		vel.y += 0.5 * 14.0 * flight
		bolts.append({"pos": from, "prev": from, "vel": vel,
			"faction": defender_faction(), "target_squad": best.id,
			"age": 0.0, "prev_age": 0.0})
		log_event("towerfire", "箭塔弩炮射击!", 11.0)
	# plaza capture: attackers standing in the circle, uncontested
	capture_atk = 0
	capture_def = 0
	for s in soldiers:
		if not s.alive or s.elev > 1.0:
			continue
		if s.pos.distance_to(PLAZA) < PLAZA_R and not squads[s.squad].routed:
			if s.faction == attacker_faction:
				capture_atk += 1
			else:
				capture_def += 1
	if capture_atk >= 8 and capture_def == 0:
		capture = clampf(capture + dt * (2.0 + float(capture_atk) * 0.035), 0.0, 100.0)
		log_event("capturing", "正在占领广场旗帜…", 8.0)
	elif capture_atk == 0:
		capture = clampf(capture - dt * 1.6, 0.0, 100.0)

## P0.4 whole-squad line lock: engaged squads shove the battle line
## forward or get pressed back by relative strength (numbers, melee
## quality, morale, fatigue). Cavalry impact adds a brief extra shove.
func _line_push(sq: Squad, dt: float) -> void:
	if not sq.engaged or sq.routed or sq.alive <= 0:
		return
	if sq.order.kind not in ["attack", "hold", "idle"]:
		return
	var foe: Squad = null
	var best_d = 1e9
	for osq in squads:
		if osq.faction != sq.faction and osq.alive > 0 and not osq.routed:
			var d: float = sq.center.distance_to(osq.center)
			if d < best_d:
				best_d = d
				foe = osq
	if foe == null or best_d > contact_distance(sq, foe) + 4.0:
		return
	var mine = float(sq.alive) * (0.7 + float(sq.t.get("melee_attack", 30)) / 100.0) \
		* (sq.morale / 100.0) * fatigue_mult(sq)
	var theirs = float(foe.alive) * (0.7 + float(foe.t.get("melee_attack", 30)) / 100.0) \
		* (foe.morale / 100.0) * fatigue_mult(foe)
	# P0.6 position is strength: height, flank angle, river, ambush
	var dh2 = EOKTerrain.height(sq.center.x, sq.center.y) \
		- EOKTerrain.height(foe.center.x, foe.center.y)
	mine *= 1.0 + clampf(dh2 * 0.055, -0.22, 0.30)
	var rel2 = absf(angle_diff(foe.facing, angle_to(foe.center, sq.center)))
	if rel2 > 2.1:
		mine *= 1.48
	elif rel2 > 1.05:
		mine *= 1.28
	if EOKTerrain.in_river(sq.center.x, sq.center.y):
		mine *= 0.72
	if sq.hidden:
		mine *= 1.25
	var push = clampf((mine / maxf(1.0, theirs) - 1.0) * 0.55, -0.38, 0.38)
	if sq.mounted and sq.charge_timer > 3.5:
		push += 0.55  # fresh charge impact shoves the line
	if absf(push) < 0.01:
		return
	var dir = (foe.center - sq.center).normalized()
	var next = clamp_center(sq, sq.center + dir * push * dt)
	# never let anchors interpenetrate past the contact line
	if next.distance_to(foe.center) >= contact_distance(sq, foe) * 0.88:
		sq.center = next

## Anti-stuck watchdog: a squad with a move/attack order whose anchor has
## not moved for watchdog_seconds (and is not legitimately in contact /
## arrived / turning) gets unstuck: stale soldier targets cleared and the
## anchor nudged toward its objective. Logged via stats.watchdog + print.
func _watchdog(sq: Squad, dt: float) -> void:
	var o: Dictionary = sq.order
	if o.kind not in ["move", "attack"] or sq.alive <= 0 or sq.routed \
			or sq.stairing or sq.climbing:
		sq.stuck_timer = 0.0
		return
	var key = str(o.kind) + "|" + str(o.get("pos", o.get("target_squad", "")))
	if key != sq.stuck_order_key:
		sq.stuck_order_key = key
		sq.stuck_timer = 0.0
		sq.stuck_anchor = sq.center
		return
	# legitimate standstill: arrived/turning, or in contact with attack target
	if o.kind == "move" and sq.center.distance_to(o.pos) < 1.4:
		sq.stuck_timer = 0.0
		sq.stuck_anchor = sq.center
		return
	if o.kind == "attack":
		var tsq: Squad = squads[int(o.target_squad)]
		if tsq.alive <= 0 or sq.center.distance_to(tsq.center) <= contact_distance(sq, tsq) + 1.2:
			sq.stuck_timer = 0.0
			sq.stuck_anchor = sq.center
			return
	if sq.center.distance_to(sq.stuck_anchor) > 0.6:
		sq.stuck_timer = 0.0
		sq.stuck_anchor = sq.center
		return
	sq.stuck_timer += dt
	var limit = float(cfg.get("combat", {}).get("watchdog_seconds", 3.0))
	if sq.stuck_timer < limit:
		return
	sq.stuck_timer = 0.0
	sq.stuck_anchor = sq.center
	stats.watchdog += 1
	print("WATCHDOG unstick squad=", sq.id, " order=", o.kind, " center=", sq.center)
	# clear stale melee targets that pin men away from their slots
	for id in sq.soldier_ids:
		var s: Soldier = soldiers[id]
		if s.alive and s.target >= 0:
			var tg: Soldier = soldiers[s.target]
			if not tg.alive or s.pos.distance_to(tg.pos) > s.reach * 1.6:
				s.target = -1
	# nudge anchor toward objective so slot tracking pulls the squad along
	var objective: Vector2 = o.pos if o.kind == "move" \
		else squads[int(o.target_squad)].center
	var dir = objective - sq.center
	if dir.length() > 0.1:
		sq.center = clamp_center(sq, sq.center + dir.normalized() * minf(2.0, dir.length() * 0.5))
		sq.lag = 0.0

func _sync_order_kind(sq: Squad) -> void:
	sq.order_kind = {"idle": 0, "move": 1, "attack": 2, "hold": 3,
		"retreat": 4, "withdraw": 5, "siege": 6, "stairs": 1}.get(sq.order.kind, 0)
	sq.order_run = bool(sq.order.get("run", false)) or bool(sq.order.get("retreat", false))

func _next_order(sq: Squad) -> void:
	if sq.queue.is_empty():
		sq.order = {"kind": "idle"}
		sq.auto_paused = false  # manual order done: autonomous AI resumes
	else:
		sq.order = sq.queue.pop_front()
	_sync_order_kind(sq)
	# apply dragged formation width on arrival orders
	if sq.order.kind == "move" and int(sq.order.get("cols", -1)) > 0:
		sq.cols = clampi(int(sq.order.cols), 1, maxi(1, sq.alive))

func _avg_slot_lag(sq: Squad) -> float:
	var slots: Array = sq.slots_cache
	if slots.is_empty():
		slots = _squad_slots(sq)
	var fwd = sq.fwd
	var rgt = sq.rgt
	var total = 0.0
	var n = 0
	for id in sq.soldier_ids:
		var s: Soldier = soldiers[id]
		if not s.alive or s.slot >= slots.size():
			continue
		var local: Vector2 = slots[s.slot]
		var wp: Vector2 = sq.center + rgt * local.x + fwd * local.y
		total += s.pos.distance_to(wp)
		n += 1
	return total / float(maxi(1, n))

func _turn_toward(a: float, target: float, max_step: float) -> float:
	var d = angle_diff(target, a)
	return a + clampf(d, -max_step, max_step)

func _slot_world(sq: Squad, s: Soldier, slots: Array) -> Vector2:
	var idx = clampi(s.slot, 0, slots.size() - 1)
	var local: Vector2 = slots[idx]
	return sq.center + sq.rgt * local.x + sq.fwd * local.y

# ---------------------------------------------------------------- soldier
func _update_soldier(s: Soldier, dt: float) -> void:
	if not s.alive:
		if s.state == ST_FALL:
			s.timer -= dt
			s.pose = 10
			if s.timer <= 0.0:
				s.state = ST_DEAD
				s.pose = 11
		else:
			s.pose = 11
		return
	var sq: Squad = squads[s.squad]
	var t: Dictionary = s.t
	s.cooldown -= dt
	s.impact_cd -= dt
	s.search_timer -= dt
	s.shoot_timer -= dt

	# timed states (climbers keep their file spacing through a flinch)
	if (s.state == ST_HIT or s.state == ST_BLOCK) \
			and not (sq.climbing and s.climb_t > -100.0):
		s.timer -= dt
		s.pose = 9 if s.state == ST_HIT else 8
		if s.timer > 0.0:
			return
		s.state = ST_COMBAT
	if s.state == ST_ATTACK and not (sq.climbing and s.climb_t > -100.0):
		s.timer += dt
		var dur = float(cfg.get("combat", {}).get("attack_duration", 1.05))
		s.pose = _attack_pose(s)
		# P0.7.1 pursuit swing: rider/runner keeps moving through the blow
		# instead of stopping dead behind fleeing prey every swing.
		if sq.pursuing and s.target >= 0 and soldiers[s.target].alive:
			var ptg: Soldier = soldiers[s.target]
			var pdir = (ptg.pos + ptg.vel * 0.35) - s.pos
			if pdir.length() > s.reach * 0.55:
				s.pos += pdir.normalized() * s.run_speed * 0.62 * dt
				s.pos.x = clampf(s.pos.x, -FIELD_HALF, FIELD_HALF)
				s.pos.y = clampf(s.pos.y, -FIELD_HALF, FIELD_HALF)
			s.facing = _turn_toward(s.facing, angle_to(s.pos, ptg.pos), 6.0 * dt)
		if not s.hit_done and s.timer >= dur * 0.55:
			s.hit_done = true
			_resolve_hit(s)
		if s.timer >= dur:
			s.state = ST_COMBAT
			var cb: Dictionary = cfg.get("combat", {})
			s.cooldown = rng.randf_range(float(cb.get("attack_cooldown_min", 0.7)),
				float(cb.get("attack_cooldown_max", 1.7))) * (1.0 + sq.fatigue / 160.0)
		return

	if sq.stairing and s.transit_t > -100.0:
		s.transit_t += dt
		var prog = clampf(s.transit_t / 6.5, 0.0, 1.0)
		var p0 = s.transit_from
		var p1 = s.transit_mid1
		var p2 = s.transit_mid2
		var p3 = s.transit_to
		var e0 = s.transit_elev.x
		var e1 = s.transit_elev.y
		var e2 = s.transit_elev.z
		if prog < 0.25:
			var u = prog / 0.25
			s.pos = p0.lerp(p1, u)
			s.elev = e0
		elif prog < 0.75:
			var u2 = (prog - 0.25) / 0.5
			s.pos = p1.lerp(p2, u2)
			s.elev = lerpf(e0, e1, u2 * u2 * (3.0 - 2.0 * u2))
		else:
			var u3 = (prog - 0.75) / 0.25
			s.pos = p2.lerp(p3, u3)
			s.elev = lerpf(e1, e2, u3)
		s.vel = (s.pos - s.prev) / maxf(dt, 0.001)
		if s.vel.length() > 0.2:
			s.facing = _turn_toward(s.facing, atan2(s.vel.x, s.vel.y), 6.0 * dt)
		s.state = ST_MOVE
		s.anim += dt * 3.0
		s.pose = 1 if int(s.anim) % 2 == 0 else 2
		s.target = -1
		if prog >= 1.0:
			s.transit_t = -100.0
			s.elev = e2
		var all_done = true
		for id2 in sq.soldier_ids:
			var o2: Soldier = soldiers[id2]
			if o2.alive and o2.transit_t > -100.0:
				all_done = false
				break
		if all_done and sq.stairing:
			_finish_stairs(sq)
		return
	if sq.climbing and s.climb_t > -100.0:
		# P0.8.3 single-file ladder: queue at the foot, climb alone,
		# top out helpless for TOP_VULN_TIME while wall defenders strike.
		var lane_x = sq.ladder_x + (LADDER_LANE_DX if s.climb_lane == 1 else -LADDER_LANE_DX)
		s.facing = PI
		s.target = -1
		if s.falling:
			# pushed off the parapet: drop to the ladder foot, take the
			# fall, then rejoin the BACK of his ladder queue if he lives
			s.fall_v += 22.0 * dt
			s.elev = maxf(0.0, s.elev - s.fall_v * dt)
			s.pos = Vector2(lane_x, minf(WALL_Z + 5.4, s.pos.y + 2.6 * dt))
			s.state = ST_FALL
			s.pose = 10
			s.vel = (s.pos - s.prev) / maxf(dt, 0.001)
			if s.elev <= 0.0:
				s.falling = false
				s.fall_v = 0.0
				s.state = ST_HIT
				s.timer = 0.7
				events.append({"pos": Vector3(s.pos.x,
					EOKTerrain.height(s.pos.x, s.pos.y) + 0.4, s.pos.y),
					"kind": "dust"})
				_apply_damage(s, 26.0, Vector2(lane_x, WALL_Z), null)
				if s.alive:
					var start_at = maxf(time + 0.8,
						float(sq.ladder_next[s.climb_lane]))
					sq.ladder_next[s.climb_lane] = start_at + CLIMB_HEADWAY
					s.climb_t = time - start_at
			return
		s.climb_t += dt
		if s.climb_t < 0.0:
			# waiting his turn: single-file queue behind the ladder foot,
			# shuffling forward as the file moves (rank from his clock)
			var rank = -s.climb_t / CLIMB_HEADWAY
			var qpos = Vector2(lane_x, WALL_Z + 5.6 + rank * 0.92)
			var step = s.walk_speed * 1.15 * dt
			if s.pos.distance_to(qpos) > step:
				s.pos += (qpos - s.pos).normalized() * step
				s.state = ST_MOVE
				s.anim += dt * 3.0
				s.pose = 1 if int(s.anim) % 2 == 0 else 2
			else:
				s.pos = qpos
				s.state = ST_IDLE
				s.pose = 0
			s.elev = 0.0
			s.vel = (s.pos - s.prev) / maxf(dt, 0.001)
			return
		var prog = clampf(s.climb_t / CLIMB_TIME, 0.0, 1.0)
		# on the ladder: x locked to his ladder, z foot->parapet, height
		# linear so spacing between men stays readable (~1.2m apart)
		s.pos = Vector2(lane_x, lerpf(WALL_Z + 5.1, WALL_Z + 1.8, prog))
		s.elev = WALL_H * prog
		s.vel = (s.pos - s.prev) / maxf(dt, 0.001)
		s.state = ST_MOVE
		s.anim += dt * 2.6
		s.pose = 1 if int(s.anim) % 2 == 0 else 2
		if prog >= 1.0:
			s.climb_t = -100.0
			s.elev = WALL_H
			s.top_timer = TOP_VULN_TIME  # astride the parapet, helpless
			s.cooldown = maxf(s.cooldown, TOP_VULN_TIME)
			if not sq.on_wall:
				sq.on_wall = true  # first foothold: defenders react now
				log_event("foothold%d" % sq.id, "%s 登上城墙!" % sq.name, 8.0)
		# last man over: squad holds the wall walk
		if sq.alive <= 0:
			sq.climbing = false
		var all_over = true
		for id2 in sq.soldier_ids:
			var o2: Soldier = soldiers[id2]
			if o2.alive and o2.climb_t > -100.0:
				all_over = false
				break
		if all_over and sq.climbing:
			sq.climbing = false
			sq.on_wall = true
			sq.elev = WALL_H
			var then_dest: Vector2 = sq.order.get("then_dest", Vector2(9999, 9999))
			sq.order = {"kind": "hold"}
			_sync_order_kind(sq)
			log_event("walltaken%d" % sq.id, "%s 全队登上城墙!" % sq.name)
			if not _execute_pending(sq) and then_dest.x < 9000.0:
				order_move([sq.id], then_dest, true, false)
		return
	s.top_timer = maxf(0.0, s.top_timer - dt)
	if not sq.climbing and not sq.stairing:
		s.elev = sq.elev
	var retreating: bool = sq.routed or sq.order_kind == 4 or bool(sq.order.get("retreat", false))
	var moving_order: bool = sq.order_kind == 1 and not retreating

	# acquire / validate target (P0.4 whole-squad line lock): a man only
	# fights enemies who reach HIS formation slot, so front ranks clash,
	# spear second ranks support, and nobody leaves formation to chase.
	var acq_slots: Array = sq.slots_cache
	if acq_slots.is_empty():
		acq_slots = _squad_slots(sq)
	var my_slot = _slot_world(sq, s, acq_slots)
	# P0.7.1 pursuit: men leave their slots and hunt the fleeing squad
	# individually (TW routers/skirmishers). Line lock only for formed foes.
	var pursuing: bool = sq.pursuing and sq.order.kind == "attack" and not retreating
	if pursuing:
		if s.target >= 0:
			var ptg0: Soldier = soldiers[s.target]
			if not ptg0.alive or ptg0.squad != sq.pursuit_target \
					or s.pos.distance_to(ptg0.pos) > 30.0:
				s.target = -1
		if s.target < 0 and s.search_timer <= 0.0:
			s.search_timer = 0.22 + rng.randf() * 0.18
			s.target = _nearest_enemy_to_point(s.pos, s.faction, 24.0,
				sq.pursuit_target)
	else:
		# P0.8.3 wall-top defence: melee men on the wall walk leave their
		# slots and converge on whoever is topping the ladder (many-on-one
		# at the parapet is the whole point of holding the wall).
		var wall_defender = siege and s.elev > 5.0 and not sq.climbing \
			and sq.faction == defender_faction() \
			and s.type not in ["archer", "crossbow"] and not retreating
		if wall_defender and s.search_timer <= 0.0:
			var best_c = -1
			var best_cd = 5.2
			for nid in _neighbors(s.pos, 6.0):
				var o: Soldier = soldiers[nid]
				if not o.alive or o.faction == s.faction or o.falling:
					continue
				var topping = o.top_timer > 0.0
				var on_ladder = squads[o.squad].climbing and o.climb_t > 0.0 \
					and o.elev > WALL_H - 2.6
				if not topping and not on_ladder:
					continue
				var dd = s.pos.distance_to(o.pos) - (1.5 if topping else 0.0)
				if dd < best_cd:
					best_cd = dd
					best_c = nid
			if best_c >= 0:
				s.target = best_c
		var vs_climber = false
		if s.target >= 0:
			var tt: Soldier = soldiers[s.target]
			vs_climber = siege and s.elev > 5.0 and (tt.top_timer > 0.0 \
				or (squads[tt.squad].climbing and tt.climb_t > -100.0))
		if s.target >= 0 and absf(s.elev - soldiers[s.target].elev) > 2.5 \
				and not vs_climber:
			s.target = -1  # P0.8: no melee through the wall face
		if s.pos.distance_to(my_slot) > 3.5 and not retreating and not vs_climber:
			s.target = -1  # straggler: regain slot first, do not jam the line
		if s.target >= 0:
			var tg0: Soldier = soldiers[s.target]
			if not tg0.alive or (my_slot.distance_to(tg0.pos) > s.reach * 2.3
					and not vs_climber):
				s.target = -1
		if s.target < 0 and s.search_timer <= 0.0 and not retreating and sq.enemy_near \
				and s.pos.distance_to(my_slot) <= 3.5:
			s.search_timer = 0.38 + rng.randf() * 0.25
			var acq_r = s.reach * 1.8  # second rank can step up to support
			if sq.order_kind == 2 and sq.order.kind == "attack":
				s.target = _nearest_enemy_to_point(my_slot, s.faction, acq_r,
					int(sq.order.get("target_squad", -1)))
				if s.target < 0:
					s.target = _nearest_enemy_to_point(my_slot, s.faction, acq_r)
			else:
				s.target = _nearest_enemy_to_point(my_slot, s.faction, acq_r)

	if s.target < 0 and not sq.enemy_near and (sq.order_kind == 0 or sq.order_kind == 3) and not (s.type in ["archer", "crossbow"] and sq.free_fire and sq.ammo > 0 and sq.enemy_shootable):
		var early_slots: Array = sq.slots_cache
		if not early_slots.is_empty() and s.pos.distance_to(_slot_world(sq, s, early_slots)) < 0.22:
			s.state = ST_IDLE
			s.pose = 0
			s.facing = _turn_toward(s.facing, sq.facing, 2.4 * dt)
			return
	var slots: Array = sq.slots_cache
	if slots.is_empty():
		slots = _squad_slots(sq)
	var slot_pos = _slot_world(sq, s, slots)
	var desired = clamp_field(slot_pos, 0.5)
	var speed = s.walk_speed * s.speed_jitter
	var run: bool = sq.order_run
	if run:
		speed = s.run_speed * s.speed_jitter
	speed *= fatigue_mult(sq)
	if sq.order_kind in [1, 2] and not retreating:
		# men must at least match the anchor or cavalry strings out and
		# the lag brake (old root cause) strangles the whole squad
		speed = maxf(speed, sq.speed_now * 1.18)
	var fighting = false

	if sq.routed:
		# each man has a fixed personal exit lane spread along the home
		# edge, so the squad streams off instead of jamming into one heap.
		# Route via the road ford when the river is in the way.
		var exit_z = 90.0 if s.faction == 0 else -90.0
		var wp = Vector2(s.exit_x, exit_z)
		if EOKTerrain.river_strength() > 0.6 \
				and signf(s.pos.y - EOKTerrain.river_z(s.pos.x)) != signf(exit_z) \
				and EOKTerrain.river_distance(s.pos.x, s.pos.y) > 4.0:
			# P0.7: flee through the nearest ford, not just the road ford
			var ford = EOKTerrain.nearest_ford(s.pos, wp)
			if s.pos.distance_to(ford) > 7.0:
				wp = ford + Vector2(clampf(s.exit_x - ford.x, -5.0, 5.0), 0.0)
		desired = wp
		speed = s.run_speed * 1.08
		s.state = ST_FLEE
		s.target = -1
	elif s.target >= 0 and not retreating:
		var tg: Soldier = soldiers[s.target]
		var dist = s.pos.distance_to(tg.pos)
		var reach = s.reach
		# rear ranks of a spear block support from the second rank
		fighting = dist < reach * 1.7 or not pursuing
		if fighting:
			stats.engaged += 1
		if dist < reach * 1.7:
			sq.fighting_count += 1
			if sq.order_run and sq.charge_timer <= 0.0 and sq.speed_now > 1.6:
				sq.charge_timer = 6.0  # charge bonus decays over ~6s
		s.facing = _turn_toward(s.facing, angle_to(s.pos, tg.pos), 6.0 * dt)
		if pursuing:
			# intercept the individual: predicted pos, run speed, no slot leash
			var lead = clampf(dist / maxf(1.0, s.run_speed), 0.0, 1.1)
			var pred: Vector2 = tg.pos + tg.vel * lead
			var pdir2 = pred - s.pos
			desired = pred - pdir2.normalized() * reach * 0.72 if pdir2.length() > 0.1 else pred
			speed = s.run_speed * s.speed_jitter * (1.06 if s.mounted else 1.26)
		elif siege and s.elev > 5.0 and (tg.top_timer > 0.0
				or (squads[tg.squad].climbing and tg.climb_t > -100.0)):
			# P0.8.3: crowd the parapet beside the ladder top and strike
			# down at the climber / the man astride the wall
			desired = Vector2(tg.pos.x + (0.95 if s.pos.x >= tg.pos.x else -0.95),
				WALL_Z + 1.05)
			speed = maxf(speed, s.run_speed * 0.95)
		else:
			# P0.4: lunge at most half a pace out of the slot; the line holds.
			var lunge = 0.72 if s.mounted else 1.0  # support rank fills gaps
			desired = slot_pos + (tg.pos - slot_pos).normalized() * \
				minf(lunge, maxf(0.0, slot_pos.distance_to(tg.pos) - reach * 0.92))
		var strike_r = reach * (1.38 if pursuing and s.mounted else (1.22 if pursuing else 1.02))
		if dist > strike_r:
			if not pursuing:
				speed = maxf(speed, s.walk_speed * 1.25)
			s.state = ST_COMBAT if fighting else ST_MOVE
		else:
			_maybe_charge_impact(s, sq, tg)
			s.state = ST_COMBAT
			if s.cooldown <= 0.0 and s.top_timer <= 0.0 and absf(angle_diff(s.facing, angle_to(s.pos, tg.pos))) < 1.05:
				s.state = ST_ATTACK
				s.timer = 0.0
				s.hit_done = false
				s.attack_variant = rng.randi_range(0, 1)
				sq.fatigue = clampf(sq.fatigue + 0.06, 0.0, 100.0)
				return
	elif s.type in ["archer", "crossbow"] and sq.free_fire and sq.ammo > 0 and not moving_order and not retreating:
		var shot = _try_shoot(s, sq, dt)
		if shot:
			sq.shooting_count += 1
			return
		s.state = ST_IDLE
	else:
		s.state = ST_MOVE if s.pos.distance_to(slot_pos) > 0.35 else ST_IDLE

	# stragglers hurry back into formation (keeps wide formations coherent)
	if not fighting and not pursuing and s.pos.distance_to(slot_pos) > 2.0:
		speed *= 1.85  # stragglers hurry back (slot-lag regression guard)
		if s.pos.distance_to(slot_pos) > 5.0:
			speed *= 1.45  # P0.7: far stragglers (ford/slope) really hurry
	# terrain: slope + river wading (sampled at the soldier)
	var move_dir = (desired - s.pos)
	if move_dir.length() > 0.1:
		var sf = EOKTerrain.speed_factor(s.pos.x, s.pos.y, move_dir.normalized())
		if s.mounted and EOKTerrain.in_river(s.pos.x, s.pos.y):
			sf = lerpf(sf, 1.0, 0.45)
		speed *= sf
	# steering toward desired point + separation
	var to = desired - s.pos
	var dist_to = to.length()
	var vel = Vector2.ZERO
	if dist_to > 0.05:
		var arrive = clampf(dist_to / 1.2, 0.25, 1.0) if not fighting and not pursuing else 1.0
		vel = to.normalized() * minf(speed * arrive, dist_to / dt)
	var sep = Vector2.ZERO
	if sq.routed:
		pass  # fleeing men stream past each other; separation caused edge jams
	elif fighting or dist_to > 0.25 or sq.enemy_near:
		var sep_r = float(cfg.get("combat", {}).get("separation_radius", 1.02))
		var scx = floori(s.pos.x / CELL)
		var scy = floori(s.pos.y / CELL)
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				var key = Vector2i(scx + dx, scy + dy)
				if not hash_grid.has(key):
					continue
				for nid in hash_grid[key]:
					if nid == s.id:
						continue
					var o: Soldier = soldiers[nid]
					if not o.alive:
						continue
					var dvec: Vector2 = s.pos - o.pos
					var d = dvec.length()
					var pair_r = sep_r + (0.90 if (s.mounted or o.mounted) else 0.0)  # P0.6 bigger mounts
					if o.faction == s.faction:
						pair_r *= 0.78  # friends squeeze past; enemies keep the line
					elif pursuing:
						pair_r *= 0.52  # P0.7.1 riders cut into fleeing ranks
					if d > 0.001 and d < pair_r:
						sep += dvec.normalized() * (pair_r - d) * 5.2
					elif d <= 0.001:
						sep += Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * 0.8
	var pos_before: Vector2 = s.pos
	vel += sep + s.knock
	s.knock = s.knock.move_toward(Vector2.ZERO, 14.0 * dt)
	var vlen = vel.length()
	var max_v = speed * 1.35 + s.knock.length()
	if vlen > max_v:
		vel = vel / vlen * max_v
	s.pos += vel * dt
	if siege and not sq.climbing and not sq.on_wall and not sq.stairing \
			and not sq.routed and s.elev < 3.0:
		# P0.8.3 no man stands inside the masonry: push out of the band
		if absf(s.pos.y - WALL_Z) < WALL_HALF_DEPTH \
				and absf(s.pos.x) < WALL_HALF_X \
				and not _wall_passable(sq, s.pos.x):
			s.pos.y = WALL_Z + (WALL_HALF_DEPTH if pos_before.y >= WALL_Z
				else -WALL_HALF_DEPTH)
	s.vel = (s.pos - s.prev) / maxf(dt, 0.001)
	s.pos.x = clampf(s.pos.x, -FIELD_HALF, FIELD_HALF)
	if sq.routed:
		# routed men leave the field for good once past the home edge
		if (s.faction == 0 and s.pos.y > FIELD_HALF) \
				or (s.faction == 1 and s.pos.y < -FIELD_HALF):
			s.escaped = true
			s.alive = false
			s.state = ST_DEAD
			s.pose = 11
			sq.alive -= 1
			sq.escaped_count += 1
			stats.escaped[s.faction] += 1
			_reassign_slots(sq)
			return
	else:
		s.pos.y = clampf(s.pos.y, -FIELD_HALF, FIELD_HALF)

	# facing & pose
	if fighting:
		pass  # facing set toward target above
	elif vlen > 0.35:
		s.facing = _turn_toward(s.facing, atan2(vel.x, vel.y), 4.2 * dt)
	elif sq.order_kind != 1:
		s.facing = _turn_toward(s.facing, sq.facing, 2.4 * dt)
	s.anim += vlen * dt * 2.4
	if s.state == ST_FLEE or (vlen > 3.1):
		s.pose = 3 if int(s.anim) % 2 == 0 else 4
	elif vlen > 0.45:
		s.pose = 1 if int(s.anim) % 2 == 0 else 2
	elif fighting:
		s.pose = 5
	else:
		s.pose = 0

func _attack_pose(s: Soldier) -> int:
	match s.type:
		"spear", "heavy_cav":
			return 6 if s.attack_variant == 0 and s.timer > 0.3 else 7
		"archer", "crossbow":
			return 6
		_:
			return 6 if s.attack_variant == 0 else 7

## Cavalry charge impact: needs run-up speed and a regrouped squad.
## Spearmen facing the charge frontally blunt it and hurt the rider.
func _maybe_charge_impact(s: Soldier, sq: Squad, tg: Soldier) -> void:
	if not s.mounted or s.impact_cd > 0.0:
		return
	if sq.charge_cd > 0.0 and not sq.charging:
		return
	# P0.7.1 impact reads banked run-up speed: contact braking must not
	# erase a charge that was locked in before the prey pulled back.
	var eff_speed = maxf(sq.speed_now, sq.charge_speed if sq.charging else 0.0)
	if eff_speed < float(cfg.get("combat", {}).get("charge_min_speed", 3.4)):
		return  # no run-up, no impact (no standing infinite charges)
	s.impact_cd = 7.0
	var dir = (tg.pos - s.pos).normalized()
	var downhill = clampf((EOKTerrain.height(s.pos.x, s.pos.y)
		- EOKTerrain.height(tg.pos.x, tg.pos.y)) * 0.12, -0.25, 0.35)
	var power = float(s.t.get("charge", 1.0)) * eff_speed * 1.25 * (1.0 + downhill)
	var tg_sq: Squad = squads[tg.squad]
	var spear_front = tg.type == "spear" and absf(angle_diff(tg.facing, angle_to(tg.pos, s.pos))) < 0.9
	# P0.6 charge into flank/rear: no shields facing the horses, ranks fold
	var charge_rel = absf(angle_diff(tg_sq.facing, angle_to(tg_sq.center, sq.center)))
	if charge_rel > 2.1:
		power *= 2.4
	elif charge_rel > 1.05:
		power *= 1.9
	if spear_front:
		power *= 0.12  # P0.4 passive: spear front always blunts charges
	elif charge_rel <= 1.05 and tg.type not in ["archer", "crossbow"]:
		power *= 0.5  # formed frontal ranks absorb half the shock
	if tg_sq.loose:
		power *= 1.3   # loose ranks get ridden through
	elif tg_sq.formation in ["shieldwall", "spearwall", "square"]:
		power *= 0.6   # dense braced ranks absorb the shock
	power *= fatigue_mult(sq)
	if sq.type == "light_cav" and tg.type in ["archer", "crossbow"]:
		power *= 1.45  # light cavalry hunts missile troops
	if sq.type == "heavy_cav":
		power *= 1.25  # heavy mass breaks formed lines
	if spear_front:
		_apply_damage(s, 16.0, tg.pos, tg)  # horse meets spear points
	stats.impacts += 1
	# impact hits the man and shoves his neighbours: formation disruption
	for nid in _neighbors(tg.pos, 4.2 if charge_rel > 1.05 else 2.6):
		var o: Soldier = soldiers[nid]
		if not o.alive or o.faction == s.faction:
			continue
		var falloff = clampf(1.15 - o.pos.distance_to(tg.pos) * 0.32, 0.25, 1.0)
		# P0.6 men are hurled back, not nudged: knock velocity + fall state
		o.knock += dir * (2.2 + power * 0.30) * falloff * (0.30 if spear_front else 1.0)
		o.pos = clamp_field(o.pos + dir * 0.35 * falloff, 0.4)
		if o.state != ST_ATTACK and falloff > 0.55 and not spear_front:
			o.state = ST_HIT
			o.timer = rng.randf_range(0.45, 0.8)
			o.pose = 10
		stats.knockbacks += 1
		_apply_damage(o, power * 1.55 * falloff \
			* float(cfg.get("combat", {}).get("damage_scale", 0.8)), s.pos, s)
	tg_sq.morale -= clampf(power * float(cfg.get("combat", {}).get("morale_charge_scale", 0.10)), 0.4, 3.0) \
		* (0.4 if spear_front else 1.0)
	log_event("charge%d" % sq.id, "%s 冲锋撞阵!" % sq.name, 14.0)
	events.append({"pos": Vector3(tg.pos.x, EOKTerrain.height(tg.pos.x, tg.pos.y) + 1.3, tg.pos.y),
		"kind": "impact"})
	for k in 12:
		events.append({"pos": Vector3(tg.pos.x + rng.randf_range(-1.6, 1.6),
			EOKTerrain.height(tg.pos.x, tg.pos.y) + 0.4,
			tg.pos.y + rng.randf_range(-1.6, 1.6)), "kind": "dust"})

func _resolve_hit(s: Soldier) -> void:
	if s.target < 0:
		return
	var tg: Soldier = soldiers[s.target]
	if not tg.alive:
		return
	var dist = s.pos.distance_to(tg.pos)
	if dist > s.reach * 1.45:
		return  # swung at air: no damage
	if siege and s.elev < 3.0 and tg.elev < 3.0 and wall_between(s.pos, tg.pos):
		return  # P0.8.3 no melee through the masonry
	if absf(angle_diff(s.facing, angle_to(s.pos, tg.pos))) > 1.25:
		return  # never hit backwards
	var sq: Squad = squads[s.squad]
	var tg_sq: Squad = squads[tg.squad]
	# attack vs defence differential; charge bonus decays after contact
	var atk = float(s.t.get("melee_attack", 30))
	if sq.charge_timer > 0.0:
		atk += float(s.t.get("charge_bonus", 10)) * (sq.charge_timer / 6.0) \
			* fatigue_mult(sq)
	atk *= fatigue_mult(sq)
	var def = float(tg.t.get("melee_defense", 30)) * fatigue_mult(tg_sq)
	# flank / rear attack: easier to hit, more damage, morale shock
	var rel = absf(angle_diff(tg.facing, angle_to(tg.pos, s.pos)))
	var flank_mult = flank_multiplier(rel)
	if rel > 2.1:
		atk += 26.0
		tg_sq.back_timer = 4.0
	elif rel > 1.05:
		atk += 24.0
		tg_sq.flank_timer = 4.0
	# shieldwall / braced spear: frontal defence up
	if rel < 1.05:
		if tg_sq.formation == "shieldwall":
			def += 14.0
		if tg.type == "spear":
			def += 10.0  # P0.4 passive spear brace
	# height: striking downhill hits harder
	# squad-centre height counts too: the whole line fights downhill/uphill,
	# not just the two men at the contact edge
	var dh = EOKTerrain.height(s.pos.x, s.pos.y) - EOKTerrain.height(tg.pos.x, tg.pos.y) \
		+ (s.elev - tg.elev) \
		+ 0.65 * (EOKTerrain.height(sq.center.x, sq.center.y)
			- EOKTerrain.height(tg_sq.center.x, tg_sq.center.y))
	atk += clampf(dh * 3.6, -13.0, 17.0)  # P0.6 high ground decides
	# P0.8.3 parapet fight: defender strikes down at a man on the ladder
	# or astride the wall -- huge hit/damage advantage; the topping man
	# himself can barely swing back. Archer fire suppressing the wall
	# (under_fire) blunts the defenders, which is how ladders get up.
	var tg_climbing = siege and tg_sq.climbing and tg.climb_t > 0.0 and tg.elev > 0.4
	var tg_topping = tg.top_timer > 0.0
	var s_on_wall = siege and s.elev > 5.0 and not sq.climbing
	var wall_dmg_mult = 1.0
	if s_on_wall and (tg_climbing or tg_topping):
		atk += 30.0
		wall_dmg_mult = 1.6
	if s.top_timer > 0.0:
		atk -= 26.0
		wall_dmg_mult *= 0.45
	if s_on_wall and sq.under_fire_timer > 0.0:
		atk -= 15.0  # heads down under archer suppression
	if sq.hidden:
		atk += 13.0  # forest ambush first strike
		tg_sq.morale -= 1.2
	if EOKTerrain.in_river(s.pos.x, s.pos.y):
		atk -= 5.0  # attacking while wading the river (P0.7: was -9, a wall)
		def -= 2.0
	if rng.randf() > hit_chance(atk, def):
		var y0 = EOKTerrain.height(tg.pos.x, tg.pos.y)
		events.append({"pos": Vector3(tg.pos.x, y0 + 1.25, tg.pos.y), "kind": "spark"})
		return
	var scale = float(cfg.get("combat", {}).get("damage_scale", 0.8)) * 1.55
	var normal = float(s.t.get("weapon_damage", 10)) * rng.randf_range(0.7, 1.25) * scale
	var ap = float(s.t.get("ap_damage", 3)) * scale
	if sq.charge_timer > 0.0:
		normal *= 1.0 + 0.35 * (sq.charge_timer / 6.0)
	normal *= flank_mult * (1.0 + clampf(dh * 0.055, -0.22, 0.32)) * wall_dmg_mult
	ap *= flank_mult * wall_dmg_mult
	_apply_damage(tg, normal, s.pos, s, ap, false)
	# P0.8.3 push-off: a solid hit at the parapet can send the climber
	# crashing back down the ladder to the foot of the wall
	if tg.alive and tg_sq.climbing and not tg.falling and s_on_wall \
			and ((tg_climbing and tg.elev > WALL_H - 2.1 and rng.randf() < 0.30)
			or (tg_topping and rng.randf() < 0.26)):
		tg.falling = true
		tg.fall_v = 0.0
		tg.top_timer = 0.0
		if tg.climb_t <= -100.0:
			tg.climb_t = CLIMB_TIME * 0.92
		stats.push_offs += 1
		events.append({"pos": Vector3(tg.pos.x,
			EOKTerrain.height(tg.pos.x, tg.pos.y) + WALL_H + 0.6, tg.pos.y),
			"kind": "impact"})
		log_event("pushoff", "守军把攀墙者推下云梯!", 7.0)

func _apply_damage(tg: Soldier, dmg: float, from_pos: Vector2, attacker: Soldier,
		ap_dmg: float = 0.0, ranged: bool = false, shooter_elev: float = -1.0) -> void:
	if not tg.alive:
		return
	var tg_sq: Squad = squads[tg.squad]
	# shield only blocks frontal attacks (melee and missile alike)
	var shield = float(tg.t.get("shield_block", tg.shield_chance))
	var tg_on_ladder = siege and squads[tg.squad].climbing \
		and tg.climb_t > -100.0 and tg.elev > 0.4
	if tg_on_ladder or tg.top_timer > 0.0:
		shield = 0.0  # P0.8.3 both hands on the ladder / astride the wall
	var facing_attacker = absf(angle_diff(tg.facing, angle_to(tg.pos, from_pos))) < 1.05
	var blocked = false
	if shield > 0.0 and facing_attacker and rng.randf() < shield:
		blocked = true
		dmg *= 0.12
		ap_dmg *= 0.35
	var total = weapon_damage_after_armor(dmg, ap_dmg,
		float(tg.t.get("armor_value", 30)), rng.randf())
	if tg_on_ladder and tg.elev < WALL_H - 0.4:
		total *= 1.35  # P0.8.3: exposed on the ladder, shot from above
	if tg.top_timer > 0.0:
		total *= 1.5  # astride the parapet: no cover at all
	elif ranged and tg.elev > 3.0 and not tg_on_ladder:
		# parapet cover: ground shooters below barely graze wall men
		total *= 0.45 if shooter_elev >= 0.0 and shooter_elev < 3.0 else 0.58
	if ranged and tg_sq.loose:
		total *= 0.62  # loose formation shrugs off missile fire
	tg.hp -= total
	var y = EOKTerrain.height(tg.pos.x, tg.pos.y)
	events.append({"pos": Vector3(tg.pos.x, y + 1.25, tg.pos.y),
		"kind": "spark" if blocked else "hit"})
	if tg.hp <= 0.0:
		_kill(tg, attacker)
		return
	if blocked:
		if tg.state != ST_ATTACK:
			tg.state = ST_BLOCK
			tg.timer = 0.32
	elif total > 9.0 and rng.randf() < 0.65 and tg.state != ST_ATTACK:
		tg.state = ST_HIT
		tg.timer = rng.randf_range(0.25, 0.45)
		tg.pos = clamp_field(tg.pos + (tg.pos - from_pos).normalized() * 0.22, 0.4)
	if attacker != null and tg.target < 0:
		tg.target = attacker.id
	if attacker == null:
		tg_sq.under_fire_timer = 3.0

func _kill(tg: Soldier, attacker: Soldier = null) -> void:
	tg.alive = false
	tg.hp = 0.0
	tg.state = ST_FALL
	tg.timer = 0.55
	tg.death_time = time  # P0.5 corpse remains on the field
	tg.corpse_facing = rng.randf_range(0.0, TAU)  # P0.6 random lying angle
	tg.pos = clamp_field(tg.pos, 0.4)
	tg.knock = Vector2.ZERO
	tg.pose = 10
	var sq: Squad = squads[tg.squad]
	sq.alive -= 1
	if sq.casualty_timer <= 0.0:
		sq.recent_losses = 0
		sq.casualty_timer = 4.0  # fixed 4s casualty window (P0.8.2)
	sq.recent_losses += 1
	stats.deaths[tg.faction] += 1
	if attacker != null:
		squads[attacker.squad].kills += 1
	if tg.captain:
		sq.captain_alive = false
		sq.morale -= float(cfg.get("combat", {}).get("morale_captain_loss", 6.0))
		log_event("captain%d" % sq.id, "%s 队长阵亡" % sq.name)
	_reassign_slots(sq)

func _reassign_slots(sq: Squad) -> void:
	# P0.7.1 nearest-slot refill: each living man takes the closest free
	# slot (front slots first), so casualties never send men crossing the
	# whole formation to a mirrored slot.
	var alive_ids: Array = []
	for id in sq.soldier_ids:
		if soldiers[id].alive:
			alive_ids.append(id)
	if alive_ids.is_empty():
		return
	var slots = _squad_slots(sq, alive_ids.size())
	var taken: Dictionary = {}
	for i in slots.size():
		var local: Vector2 = slots[i]
		var wp: Vector2 = sq.center + sq.rgt * local.x + sq.fwd * local.y
		var best = -1
		var best_d = 1e18
		for id in alive_ids:
			if taken.has(id):
				continue
			var d = soldiers[id].pos.distance_squared_to(wp)
			if d < best_d:
				best_d = d
				best = id
		if best >= 0:
			taken[best] = true
			soldiers[best].slot = i

# ---------------------------------------------------------------- archery
func _try_shoot(s: Soldier, sq: Squad, dt: float) -> bool:
	var t: Dictionary = s.t
	# high ground extends missile range, shooting uphill shortens it
	var range_max = float(t.get("shoot_range", 48.0)) \
		+ clampf(EOKTerrain.height(s.pos.x, s.pos.y) * 0.9, -3.0, 7.0) \
		+ s.elev * 1.3  # P0.8: wall-top archers outrange the field
	# nearest enemy squad centre in range
	var best_sq: Squad = null
	var best_d = range_max
	for osq in squads:
		if osq.faction == s.faction or osq.alive <= 0:
			continue
		var d: float = s.pos.distance_to(osq.center)
		# P0.8.3 fire discipline: wall archers shoot the ladders first;
		# attacker archers suppress the wall walk to cover the climb
		if siege and s.elev < 3.0 and not osq.on_wall and not osq.climbing \
				and wall_between(s.pos, osq.center):
			continue  # behind the masonry: no shot
		var score = d
		if siege and osq.climbing:
			score -= 16.0
		elif siege and osq.on_wall and osq.faction == defender_faction() \
				and s.faction == attacker_faction:
			score -= 12.0
		if score < best_d and d > 7.0 and d < range_max:
			best_d = score
			best_sq = osq
	if best_sq == null:
		return false
	s.state = ST_SHOOT
	s.facing = _turn_toward(s.facing, angle_to(s.pos, best_sq.center), 4.0 * dt)
	var cycle = float(t.get("shoot_cycle", 3.4))
	if s.shoot_timer > 0.0:
		# draw / aim poses during the cycle
		s.pose = 7 if s.shoot_timer > cycle * 0.45 else 5
		return true
	# loose one arrow at a random living man of that squad
	var targets: Array = []
	for id in best_sq.soldier_ids:
		if soldiers[id].alive:
			targets.append(id)
	if targets.is_empty():
		return false
	var tg: Soldier = soldiers[targets[rng.randi_range(0, targets.size() - 1)]]
	if siege and best_sq.climbing:
		# shoot the highest man on the ladders: he is the threat
		for id in targets:
			var cand: Soldier = soldiers[id]
			if cand.elev > tg.elev + rng.randf_range(0.0, 1.5):
				tg = cand
	var from = Vector3(s.pos.x, EOKTerrain.height(s.pos.x, s.pos.y) + s.elev + 1.45, s.pos.y)
	var spread = 0.6 + s.pos.distance_to(best_sq.center) * 0.045
	if tg.top_timer > 0.0 or (siege and best_sq.climbing and tg.elev > 1.0):
		spread *= 0.85  # predictable single file on a ladder
	var aim = Vector2(tg.pos.x + rng.randfn(0.0, spread), tg.pos.y + rng.randfn(0.0, spread))
	var to = Vector3(aim.x, EOKTerrain.height(aim.x, aim.y) + tg.elev + 0.9, aim.y)
	var flight = clampf(s.pos.distance_to(tg.pos) / 26.0, 0.55, 2.0)
	var vel = (to - from) / flight
	vel.y += 0.5 * 14.0 * flight  # gravity compensation (g=14 in arrow sim)
	arrows.append({"pos": from, "prev": from, "vel": vel, "faction": s.faction,
		"damage": float(t.get("arrow_damage", 34)) * (1.0 + clampf(EOKTerrain.height(s.pos.x, s.pos.y) * 0.035, -0.12, 0.30) + s.elev * 0.035), "pierce": float(t.get("pierce", 0.0)),
		"alive": true, "stuck": 0.0, "shooter_elev": s.elev})
	sq.ammo -= 1
	sq.reveal_timer = 6.0
	stats.arrows_fired += 1
	s.shoot_timer = cycle * rng.randf_range(0.85, 1.2) \
		* (1.55 if sq.under_fire_timer > 0.0 and s.elev > 3.0 else 1.0)
	s.pose = 6
	return true

func _update_arrows(dt: float) -> void:
	for a in arrows:
		a.prev = a.pos
		if a.stuck > 0.0:
			a.stuck -= dt
			continue
		a.vel.y -= 14.0 * dt
		a.pos += a.vel * dt
		var ground = EOKTerrain.height(a.pos.x, a.pos.z)
		# P0.8.3 masonry intercepts arrows: a shot crossing the wall line
		# below parapet height sticks in the stone (wall-top archers shoot
		# over it, catapult stones arc over it, ground archers cannot
		# snipe the courtyard through the wall)
		if siege and (a.prev.z - WALL_Z) * (a.pos.z - WALL_Z) < 0.0 \
				and absf(a.pos.x) < WALL_HALF_X \
				and a.pos.y < ground + WALL_H + 0.7 \
				and not _wall_breached_at(a.pos.x):
			a.pos.z = WALL_Z + (WALL_HALF_DEPTH if a.prev.z > WALL_Z
				else -WALL_HALF_DEPTH)
			a.stuck = 5.0
			a.vel = Vector3.ZERO
			events.append({"pos": a.pos, "kind": "arrow_land"})
			continue
		# P0.8.2: hit check at the target's elevation (wall-top men
		# were hit by arrows already on the ground behind the wall)
		if a.vel.y < 0.0 and a.pos.y <= ground + 1.3 + (WALL_H if siege and absf(a.pos.z - WALL_Z) < 3.4 else 0.0):
			# check for a man at the landing point (friendly fire possible)
			var hit_id = -1
			var best = 0.55
			for nid in _neighbors(Vector2(a.pos.x, a.pos.z), 1.6):
				var o: Soldier = soldiers[nid]
				if not o.alive:
					continue
				var d = Vector2(a.pos.x, a.pos.z).distance_to(o.pos)
				if absf((a.pos.y - ground) - (o.elev + 0.9)) > 1.7:
					continue
				if d < best:
					best = d
					hit_id = nid
			if hit_id >= 0:
				var from2 = Vector2(a.pos.x - a.vel.x * 0.1, a.pos.z - a.vel.z * 0.1)
				var pierce = float(a.get("pierce", 0.0))
				var eff = a.damage * rng.randf_range(0.7, 1.15) / maxf(0.35, 1.0 - pierce * 0.7)
				_apply_damage(soldiers[hit_id], eff * 0.75, from2, null,
					eff * 0.25 * (0.4 + pierce), true,
					float(a.get("shooter_elev", 0.0)))
				a.stuck = 0.01
				a.vel = Vector3.ZERO
				a.pos.y = ground + 0.9
			elif a.pos.y <= ground + 0.05:
				a.pos.y = ground + 0.02
				a.stuck = 6.0
				a.vel = Vector3.ZERO
				events.append({"pos": a.pos, "kind": "arrow_land"})
	arrows = arrows.filter(func(a: Dictionary) -> bool: return a.stuck >= 0.0 or a.pos.y > -5.0)
	# drop long-stuck arrows
	var kept: Array = []
	for a in arrows:
		if not (a.stuck <= 0.0 and a.vel.length() < 0.1):
			kept.append(a)
	arrows = kept

# ---------------------------------------------------------------- status
## Truthful squad status from real data (P0.2). Idle never claims combat:
## "战斗" requires >=3 men actually in melee reach this tick.
func squad_status(sq: Squad) -> String:
	if phase == "deploy":
		return "部署" if sq.faction == 0 else "待命"
	if sq.alive <= 0:
		return "逃散" if sq.escaped_count > 0 else "全灭"
	if sq.routed:
		return "溃逃"
	if siege and sq.climbing:
		return "攀墙"
	if siege and sq.stairing:
		return "上下城墙"
	if siege and sq.engine == "ram" and sq.order.kind == "siege" \
			and sq.center.distance_to(Vector2(0, WALL_Z + 7.4)) < 2.0:
		return "撞门"
	if siege and sq.engine == "catapult" and sq.order.kind in ["siege", "attack"]:
		return "抛射"
	if siege and sq.on_wall:
		return "守墙" if sq.faction == defender_faction() else "墙上"
	if sq.mounted and sq.order.kind == "attack" and sq.speed_now >= 3.0 \
			and sq.fighting_count < 3:
		return "冲锋"
	if sq.fighting_count >= 3:
		return "战斗"
	if sq.shooting_count >= 3:
		return "射击"
	if sq.order.kind == "move" or sq.order.kind == "attack":
		return "行军"
	if sq.order.kind == "hold":
		return "坚守"
	if sq.order.kind in ["retreat", "withdraw"]:
		return "撤退"
	return "待机"

func squad_order_text(sq: Squad) -> String:
	if phase == "deploy":
		return "部署阶段（开战后生效）" if sq.faction == 0 else "对岸待命"
	match sq.order.kind:
		"move":
			return "移动至 (%d, %d)%s" % [int(sq.order.pos.x), int(sq.order.pos.y),
				" 奔跑" if bool(sq.order.get("run", false)) else ""]
		"attack":
			var t = squads[int(sq.order.get("target_squad", 0))]
			return "攻击 %s" % t.name
		"stairs":
			return "经楼梯登墙" if bool(sq.order.get("to_wall", false)) else "经楼梯下墙"
		"siege":
			var tgt = str(sq.order.get("target", "gate"))
			if tgt == "gate":
				return "撞击城门" if sq.engine == "ram" else "攻击城门"
			if tgt.begins_with("tower"):
				return "抛射箭塔" if sq.engine == "catapult" else "云梯攻塔"
			return "抛射城墙" if sq.engine == "catapult" else "云梯攀墙"
		"hold":
			return "原地坚守"
		"retreat", "withdraw":
			return "撤退"
		_:
			return "无指令"

func set_auto(squad_ids: Array, on: bool) -> void:
	for sid in squad_ids:
		var sq: Squad = squads[sid]
		sq.auto = on
		sq.auto_paused = false
		if phase == "deploy":
			continue  # preset only; takes effect when battle starts
		if not on and not sq.routed and sq.alive > 0:
			sq.order = {"kind": "hold"}
			sq.queue.clear()
			_sync_order_kind(sq)
		log_event("auto%d" % sid, "%s 自主战斗%s" % [sq.name, "开启" if on else "关闭"])


# ---------------------------------------------------------------- P0.3 TW systems
func squad_hp_fraction(sq: Squad) -> float:
	# total remaining health / full health: tracks casualties truthfully
	var hp = 0.0
	for id in sq.soldier_ids:
		var sd: Soldier = soldiers[id]
		if sd.alive:
			hp += maxf(0.0, sd.hp)
	return clampf(hp / (float(sq.full) * float(sq.t.get("hp", 100))), 0.0, 1.0)

func fatigue_tier(sq: Squad) -> String:
	if sq.fatigue < 25.0: return "新鲜"
	if sq.fatigue < 55.0: return "微喘"
	if sq.fatigue < 80.0: return "疲惫"
	return "力竭"

func fatigue_mult(sq: Squad) -> float:
	match fatigue_tier(sq):
		"微喘": return 0.94
		"疲惫": return 0.85
		"力竭": return 0.72
		_: return 1.0

func morale_state(sq: Squad) -> String:
	if sq.routed: return "溃败"
	if sq.morale >= 75.0: return "坚定"
	if sq.morale >= 50.0: return "稳定"
	if sq.morale >= 30.0: return "动摇"
	return "恐慌"

func general_of(faction: int) -> Squad:
	for sq in squads:
		if sq.faction == faction and sq.is_general:
			return sq
	return null

## Melee hit chance from attack-vs-defense differential (TW style).
func hit_chance(atk: float, def: float) -> float:
	return clampf(0.38 + (atk - def) * 0.018, 0.08, 0.92)

## Weapon damage after armour: normal part is reduced by a random
## 0..armour_value percent (TW armour roll), AP part ignores armour.
func weapon_damage_after_armor(normal: float, ap: float, armor_value: float,
		roll: float) -> float:
	var reduction = clampf(roll * armor_value / 100.0, 0.0, 0.85)
	return normal * (1.0 - reduction) + ap

func set_mode(squad_ids: Array, mode: String, on: bool) -> void:
	for sid in squad_ids:
		var sq: Squad = squads[sid]
		match mode:
			"guard": sq.guard_mode = on
			"skirmish": sq.skirmish_mode = on
			"loose":
				sq.loose = on
				sq.spacing = sq.spacing_base * (1.45 if on else 0.82)
				sq.slots_key = ""
				if phase == "deploy" and sq.faction == 0:
					deploy_place(sid, sq.center, sq.facing, sq.cols)
			"brace":
				if sq.type == "spear":
					sq.braced = on
					if on:
						sq.order = {"kind": "hold"}
						sq.queue.clear()
						_sync_order_kind(sq)
		log_event("mode%d%s" % [sid, mode], "%s %s%s" % [sq.name,
			{"guard": "守卫模式", "skirmish": "散兵模式", "loose": "松散阵型",
			"brace": "长枪架枪"}.get(mode, mode), "开" if on else "关"], 2.0)

func order_withdraw(squad_ids: Array, manual: bool = false) -> void:
	for sid in squad_ids:
		var sq: Squad = squads[sid]
		if sq.routed or sq.alive <= 0:
			continue
		if manual and sq.auto:
			sq.auto_paused = true
		sq.braced = false
		sq.order = {"kind": "withdraw", "run": false}
		sq.queue.clear()
		_sync_order_kind(sq)
		for id in sq.soldier_ids:
			soldiers[id].target = -1
		log_event("withdraw%d" % sid, "%s 有序撤退" % sq.name)

## General's inspire: morale burst + brief rout immunity, long cooldown.
func order_inspire(faction: int) -> bool:
	var gen = general_of(faction)
	if gen == null or gen.alive <= 0 or gen.routed or gen.inspire_cd > 0.0:
		return false
	gen.inspire_cd = 60.0
	for sq in squads:
		if sq.faction == faction and sq.alive > 0 and not sq.routed \
				and sq.center.distance_to(gen.center) < 62.0:
			sq.morale = clampf(sq.morale + 18.0, 0.0, 100.0)
			sq.rally_buff = 12.0
			sq.rout_timer = 0.0
	log_event("inspire%d" % faction, "%s 鼓舞全军!" % gen.name)
	return true

func _update_hidden(sq: Squad) -> void:
	var was = sq.hidden
	sq.hidden = false
	if sq.alive <= 0 or sq.routed or sq.engaged or sq.reveal_timer > 0.0:
		return
	if sq.order.kind not in ["idle", "hold"]:
		return
	if EOKTerrain.forest_density(sq.center.x, sq.center.y) < 0.42:
		return
	# exposed when an enemy gets close
	for osq in squads:
		if osq.faction != sq.faction and osq.alive > 0 \
				and sq.center.distance_to(osq.center) < 19.0:
			return
	sq.hidden = true
	if sq.hidden and not was and sq.faction == 0:
		log_event("hidden%d" % sq.id, "%s 隐蔽于林中" % sq.name, 20.0)

func _check_victory() -> void:
	if battle_over or phase != "battle" or time < 5.0:
		return
	if siege:
		if capture >= 100.0:
			battle_over = true
			winner = attacker_faction
			siege_result = "占领广场旗帜"
			log_event("victory", "攻方占领广场，攻城胜利!")
			return
		var engines_alive = false
		var foot_inside = false
		for sq in squads:
			if sq.faction != attacker_faction:
				continue
			if sq.engine != "" and sq.alive > 0 and not sq.routed \
					and not sq.engine_dead:
				engines_alive = true
			if sq.type in ["sword", "spear", "archer"] and sq.alive > 0 \
					and not sq.routed and (sq.on_wall or sq.climbing \
					or sq.center.y < WALL_Z - 2.0):
				foot_inside = true
		var any_breach = gate_broken
		for seg in wall_segs:
			if seg.breached:
				any_breach = true
		var atk_men = 0
		for sq in squads:
			if sq.faction == attacker_faction and sq.engine == "" \
					and sq.alive > 0 and not sq.routed:
				atk_men += sq.alive
		if atk_men < 8 and not foot_inside:
			battle_over = true
			winner = defender_faction()
			siege_result = "攻方无力再战"
			log_event("victory", "攻方无力再战，守军守住城墙!")
			return
		if not engines_alive and not foot_inside and not any_breach:
			battle_over = true
			winner = defender_faction()
			siege_result = "攻城器械全毁"
			log_event("victory", "攻城器械全毁，守军守住城墙!")
			return
	var active = [0, 0]
	for sq in squads:
		if sq.alive > 0 and not sq.routed and not sq.withdrawn:
			active[sq.faction] += 1
	if active[0] == 0 or active[1] == 0:
		battle_over = true
		winner = 1 if active[0] == 0 else 0
		if siege and siege_result == "":
			siege_result = "守军全溃" if winner == attacker_faction else "攻方全溃"
		log_event("victory", "%s 获胜" % ("人类" if winner == 0 else "兽族"))

func result_stats() -> Dictionary:
	var out = {"winner": winner, "factions": [], "siege": siege,
		"gate_broken": gate_broken, "capture": capture,
		"siege_result": siege_result,
		"towers_dead": towers.filter(func(tw: Dictionary) -> bool: return tw.dead).size()}
	for faction in 2:
		var alive = 0
		var kills = 0
		for sq in squads:
			if sq.faction == faction:
				alive += sq.alive
				kills += sq.kills
		out.factions.append({"alive": alive, "deaths": stats.deaths[faction],
			"escaped": stats.escaped[faction], "captured": stats.captured[faction],
			"kills": kills})
	return out

## P0.6 readable position advantage (no new buttons): one label the
## banner/card can show. Position itself is the strategy.
func position_advantage(sq: Squad) -> Dictionary:
	if sq.alive <= 0 or sq.routed:
		return {"label": "", "score": 0.0}
	var foe: Squad = null
	var bd = 1e9
	for osq in squads:
		if osq.faction != sq.faction and osq.alive > 0 and not osq.routed:
			var d: float = sq.center.distance_to(osq.center)
			if d < bd:
				bd = d
				foe = osq
	if siege and sq.on_wall:
		return {"label": "▲城墙", "score": 2.5}
	if siege and sq.climbing:
		return {"label": "▼攀墙", "score": -2.5}
	if siege and sq.stairing:
		return {"label": "▼楼梯", "score": -1.5}
	if sq.hidden:
		return {"label": "▲伏击", "score": 2.0}
	if EOKTerrain.in_river(sq.center.x, sq.center.y):
		return {"label": "▼渡河", "score": -2.0}
	if foe == null or bd > 55.0:
		return {"label": "", "score": 0.0}
	var rel = absf(angle_diff(foe.facing, angle_to(foe.center, sq.center)))
	if bd < 24.0 and rel > 2.1:
		return {"label": "▲背袭", "score": 3.0}
	if bd < 24.0 and rel > 1.05:
		return {"label": "▲侧翼", "score": 2.0}
	var dh = EOKTerrain.height(sq.center.x, sq.center.y) \
		- EOKTerrain.height(foe.center.x, foe.center.y)
	if dh > 1.6:
		return {"label": "▲高地", "score": 1.5}
	if dh < -1.6 and bd < 30.0:
		return {"label": "▼仰攻", "score": -1.5}
	if sq.type == "spear" and foe.mounted and bd < 26.0:
		return {"label": "▲克骑", "score": 1.5}
	return {"label": "", "score": 0.0}

# ---------------------------------------------------------------- morale
## P0.2 (Hao: "士气太易匮乏"): drains cut hard, recovery is real, and a
## squad only routs after morale stays broken for several seconds.
## A fresh squad in a fair fight holds for minutes, not seconds.
func _update_morale(sq: Squad, dt: float) -> void:
	if sq.alive <= 0:
		return
	# fatigue: sustained melee exhausts; standing/walking recovers
	if sq.engaged:
		sq.fatigue = clampf(sq.fatigue + dt * 1.15, 0.0, 100.0)
	elif sq.order.kind in ["idle", "hold"]:
		sq.fatigue = clampf(sq.fatigue - dt * 2.2, 0.0, 100.0)
	elif sq.order.kind == "move" and not bool(sq.order.get("run", false)):
		sq.fatigue = clampf(sq.fatigue - dt * 0.7, 0.0, 100.0)
	if sq.routed:
		_update_routed(sq, dt)
		return
	var cb: Dictionary = cfg.get("combat", {})
	if sq.casualty_timer > 0.0:
		sq.casualty_timer -= dt
		# sqrt scaling: a burst of losses hurts, but does not multiply away
		sq.morale -= dt * sqrt(float(sq.recent_losses)) \
			* float(cb.get("morale_casualty_drain", 0.055)) * 10.0
	else:
		sq.recent_losses = 0
	# flanked: enemy engaged close behind the facing
	if sq.engaged:
		var behind = sq.center - forward_of(sq.facing) * 5.0
		for nid in _neighbors(behind, 4.0):
			var o: Soldier = soldiers[nid]
			if o.alive and o.faction != sq.faction:
				sq.morale -= dt * float(cb.get("morale_flank_drain", 0.35))
				break
	# recovery: out of contact steadies fast; in contact slowly; a living
	# captain + friendly squads nearby (banner effect) add a rally bonus.
	var recover = float(cb.get("morale_recover_engaged", 0.25)) if sq.engaged \
		else float(cb.get("morale_recover_idle", 1.7))
	if sq.captain_alive:
		recover += float(cb.get("morale_rally_bonus", 0.9)) * 0.5
	for osq in squads:
		if osq.faction == sq.faction and osq.id != sq.id and osq.alive > 0 \
				and not osq.routed and sq.center.distance_to(osq.center) < 26.0:
			recover += float(cb.get("morale_rally_bonus", 0.9)) * 0.5
			break
	# winning the local fight steadies men; being outnumbered nearby shakes
	if sq.engaged:
		var foes = 0
		var friends = 0
		for osq in squads:
			if osq.alive <= 0 or sq.center.distance_to(osq.center) > 22.0:
				continue
			if osq.faction == sq.faction:
				friends += osq.alive
			else:
				foes += osq.alive
		if friends > foes:
			recover += 0.5
		elif foes > friends * 2:
			recover -= 0.7
	# P0.3 extra factors, each named for the info panel
	var reasons: Array = []
	var drain = 0.0
	if sq.casualty_timer > 0.0 and sq.recent_losses > 0:
		reasons.append("伤亡 -")
	if sq.back_timer > 0.0:
		drain += 0.9
		reasons.append("背袭 --")
	elif sq.flank_timer > 0.0:
		drain += 0.45
		reasons.append("侧翼受袭 -")
	# surrounded: engaged enemies on two or more sides
	if sq.engaged:
		var sides = {}
		for osq in squads:
			if osq.faction != sq.faction and osq.alive > 0 \
					and sq.center.distance_to(osq.center) < 17.0:
				var rel = wrapf(angle_to(sq.center, osq.center) - sq.facing, -PI, PI)
				sides[int((rel + PI) / (PI * 0.5))] = true
		if sides.size() >= 3:
			drain += 0.7
			reasons.append("被包围 --")
	# friendly rout chain reaction
	for osq in squads:
		if osq.faction == sq.faction and osq.id != sq.id and osq.routed \
				and sq.center.distance_to(osq.center) < 30.0:
			drain += 0.9
			reasons.append("友军溃逃 -")
			break
	var gen = general_of(sq.faction)
	if gen != null and gen.alive > 0 and not gen.routed:
		if sq.center.distance_to(gen.center) < 62.0:
			recover += 0.35
			reasons.append("将领在旁 +")
	elif gen != null and (gen.alive <= 0 or gen.routed):
		drain += 0.6
		reasons.append("将领不在 -")
	if sq.rally_buff > 0.0:
		reasons.append("鼓舞中 ++")
	if not sq.captain_alive:
		reasons.append("队长阵亡 --")
	match fatigue_tier(sq):
		"疲惫":
			drain += 0.35
			reasons.append("疲惫 -")
		"力竭":
			drain += 0.8
			reasons.append("力竭 --")
	# height advantage steadies, fighting uphill shakes
	if sq.engaged:
		var my_h = EOKTerrain.height(sq.center.x, sq.center.y)
		for osq in squads:
			if osq.faction != sq.faction and osq.alive > 0 \
					and sq.center.distance_to(osq.center) < 18.0:
				var dh = my_h - EOKTerrain.height(osq.center.x, osq.center.y)
				if dh > 1.6:
					recover += 0.4
					reasons.append("居高临下 +")
				elif dh < -1.6:
					drain += 0.4
					reasons.append("仰攻 -")
				break
	# P0.8.2 playtest: morale never broke (100 at 5/60 men, battles
	# ground to annihilation/stall). Heavy losses now cap and drain
	# morale while engaged, so beaten squads rout like TW.
	var frac = float(sq.alive) / float(maxi(1, sq.full))
	if sq.engaged and frac < 0.55:
		drain += (0.55 - frac) * 3.2
		reasons.append("伤亡惨重 --")
	if recover > 0.9 and sq.engaged:
		reasons.append("占上风 +")
	if not sq.engaged and sq.morale < 99.0:
		reasons.append("脱离战斗恢复 +")
	sq.morale_reasons = reasons
	sq.morale = clampf(sq.morale + (recover - drain) * dt, 0.0, 100.0)
	if sq.engaged:
		var ceiling = 12.0 + 70.0 * frac
		if sq.morale > ceiling:
			sq.morale = maxf(ceiling, sq.morale - 3.5 * dt)
	var threshold = float(cb.get("morale_rout_threshold", 14.0))
	if sq.morale < threshold and sq.alive < sq.full * 0.65:
		sq.rout_timer += dt
	else:
		sq.rout_timer = maxf(0.0, sq.rout_timer - dt * 2.0)
	if sq.rout_timer >= float(cb.get("morale_rout_sustain_seconds", 8.0)) \
			and sq.rally_buff <= 0.0:
		_rout_squad(sq)


## Routed squads stream for the exit; if they shake off pursuit and
## morale recovers they rally and return. Second rout / heavy losses
## shatter the squad for good. Pursued stragglers may surrender
## (captured: the payoff for chasing routers).
func _update_routed(sq: Squad, dt: float) -> void:
	sq.morale = clampf(sq.morale + dt * 0.55, 0.0, 100.0)
	# surrender check: routed men caught by nearby enemies give up
	for id in sq.soldier_ids:
		var sd: Soldier = soldiers[id]
		if not sd.alive:
			continue
		for nid in _neighbors(sd.pos, 2.8):
			var o: Soldier = soldiers[nid]
			if o.alive and o.faction != sq.faction:
				if sd.hp < float(sd.t.get("hp", 100)) * 0.55 and rng.randf() < dt * 0.55:
					sd.captured = true
					sd.alive = false
					sd.state = ST_DEAD
					sd.pose = 11
					sq.alive -= 1
					sq.captured_count += 1
					stats.captured[sq.faction] += 1
					_reassign_slots(sq)
				break
	if sq.shattered or sq.alive <= 0:
		return
	var nearest_enemy = 1e9
	for osq in squads:
		if osq.faction != sq.faction and osq.alive > 0 and not osq.routed:
			nearest_enemy = minf(nearest_enemy, sq.center.distance_to(osq.center))
	if nearest_enemy > 36.0 and sq.morale > 55.0 and sq.alive > sq.full * 0.25:
		sq.routed = false
		sq.morale = maxf(sq.morale, 42.0)
		sq.order = {"kind": "hold"}
		sq.queue.clear()
		_sync_order_kind(sq)
		for id in sq.soldier_ids:
			var sd2: Soldier = soldiers[id]
			if sd2.alive:
				sd2.state = ST_IDLE
				sd2.target = -1
		log_event("rally%d" % sq.id, "%s 重整旗鼓!" % sq.name)

func _rout_squad(sq: Squad) -> void:
	# P0.8.2: routing mid-stairs/ladders cancels the transit cleanly
	# instead of leaving stairing/climbing stuck on forever.
	if sq.stairing or sq.climbing:
		sq.stairing = false
		sq.climbing = false
		sq.on_wall = sq.elev > WALL_H * 0.5 and absf(sq.center.y - WALL_Z) < 6.0
		sq.elev = WALL_H if sq.on_wall else 0.0
		for id in sq.soldier_ids:
			soldiers[id].transit_t = -100.0
			soldiers[id].climb_t = -100.0
			soldiers[id].falling = false
			soldiers[id].top_timer = 0.0
			soldiers[id].elev = sq.elev
	sq.routed = true
	sq.morale = minf(sq.morale, 12.0)
	sq.routed_count += 1
	if sq.routed_count >= 2 or sq.alive < sq.full * 0.2:
		sq.shattered = true
	sq.rout_timer = 0.0
	sq.order = {"kind": "retreat"}
	sq.queue.clear()
	_sync_order_kind(sq)
	# fixed personal exit lanes spread +-16m around the squad's x
	var alive_ids: Array = []
	for id in sq.soldier_ids:
		if soldiers[id].alive:
			alive_ids.append(id)
	for i in alive_ids.size():
		var s: Soldier = soldiers[alive_ids[i]]
		var f = float(i) / float(maxi(1, alive_ids.size() - 1)) - 0.5
		s.exit_x = clampf(sq.center.x + f * 34.0, -78.0, 78.0)
		s.target = -1
	log_event("rout%d" % sq.id, "%s 溃逃!" % sq.name)
