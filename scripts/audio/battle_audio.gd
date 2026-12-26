class_name EOKBattleAudio
extends Node
## Battlefield audio (P0.2). 17 Freesound CC0 real recordings, see
## assets/audio/battle/LICENSE_SOURCES.md. Logic only polls sim state;
## hearing/taste is Hao's iPad retest, not claimed verified here.
##
## Layers: melee bed = melee_main crowd battle roar (P0.8.1 Hao picked
## epic05, ShangusBurger CC0, seamless 15.9s loop) + 2 metal layers
## war drums fade in once lines lock; hoof loop follows cavalry speed.
## One-shots: charge shouts/horn/wolf howl, clashes, arrows — pooled,
## concurrency-capped, pitch-varied, distance-attenuated, cooldowns.
## Browser: nothing plays until unlock() on first touch/click.

const DIR := "res://assets/audio/battle/"
const FILES := {
	"shout_human": "shout_human.ogg", "shout_orc": "shout_orc.ogg",
	"horn": "horn.ogg", "horn_far": "horn_far.ogg", "drums": "drums.ogg",
	"melee_main": "melee_main.ogg", "melee_metal1": "melee_metal1.ogg",
	"melee_metal2": "melee_metal2.ogg",
	"clash1": "clash1.ogg", "clash2": "clash2.ogg", "clash3": "clash3.ogg",
	"hooves1": "hooves1.ogg", "hooves2": "hooves2.ogg",
	"wolf_howl": "wolf_howl.ogg",
	"arrow_fly": "arrow_fly.ogg", "arrow_release": "arrow_release.ogg",
	"arrow_hit": "arrow_hit.ogg",
	# P0.8.3 real stone recordings (Freesound CC0, see LICENSE_SOURCES.md)
	"stone_hit": "stone_hit.ogg", "rock_crash": "rock_crash.ogg",
	"collapse": "collapse.ogg",
}
const POOL_SIZE := 12
const MASTER_DB := -6.0  # restrained overall level, no clipping

var streams: Dictionary = {}
var layers: Dictionary = {}   # name -> AudioStreamPlayer (looping)
var pool: Array = []
var unlocked := false
var enabled := true
var drums_on := true
var rng := RandomNumberGenerator.new()
var cooldowns: Dictionary = {}
var _prev_impacts := 0
var _prev_arrows := 0
var _prev_wall_hits := 0
var _prev_gate_hits := 0
var _prev_bolt_fired := 0
var _prev_bolt_hits := 0
var _prev_structure_down := 0
var _prev_engaged_squads := 0
var _charge_cd := {"human": 0.0, "orc": 0.0, "wolf": 0.0}
var _clash_budget := 0.0

func _ready() -> void:
	rng.seed = 20261225
	for key in FILES:
		var stream = load(DIR + FILES[key])
		if stream is AudioStreamOggVorbis:
			stream = stream.duplicate()
		streams[key] = stream
	for key in ["melee_main", "melee_metal1", "melee_metal2", "drums", "hooves1"]:
		var p = AudioStreamPlayer.new()
		var stream = streams[key]
		if stream is AudioStreamOggVorbis:
			stream.loop = true
		p.stream = stream
		p.volume_db = -60.0
		add_child(p)
		layers[key] = p
	for i in POOL_SIZE:
		var p = AudioStreamPlayer.new()
		add_child(p)
		pool.append(p)

## First user gesture unlocks web audio; start silent loops then.
func unlock() -> void:
	if unlocked:
		return
	unlocked = true
	if enabled:
		for key in layers:
			(layers[key] as AudioStreamPlayer).play()

func set_enabled(on: bool) -> void:
	enabled = on
	if not on:
		for key in layers:
			(layers[key] as AudioStreamPlayer).stop()
		for p in pool:
			(p as AudioStreamPlayer).stop()
	elif unlocked:
		for key in layers:
			if not (layers[key] as AudioStreamPlayer).playing:
				(layers[key] as AudioStreamPlayer).play()

func set_drums(on: bool) -> void:
	drums_on = on

## Melee intensity 0..1 from engaged men (pure, unit-tested).
static func intensity(engaged_men: int) -> float:
	return clampf(float(engaged_men) / 90.0, 0.0, 1.0)

static func db_for(level: float, floor_db: float, ceil_db: float) -> float:
	if level <= 0.01:
		return -60.0
	return lerpf(floor_db, ceil_db, clampf(level, 0.0, 1.0))

func _one_shot(key: String, volume_db: float, pitch: float = 1.0) -> bool:
	if not unlocked or not enabled:
		return false
	for p in pool:
		if not (p as AudioStreamPlayer).playing:
			p.stream = streams[key]
			p.volume_db = MASTER_DB + volume_db
			p.pitch_scale = pitch * rng.randf_range(0.94, 1.06)
			p.play()
			return true
	return false  # pool exhausted: concurrency cap

## Called every frame by main with sim + camera focus (world xz).
func update(sim: EOKBattleSim, cam_focus: Vector2, paused: bool, delta: float) -> void:
	for k in _charge_cd:
		_charge_cd[k] = maxf(0.0, float(_charge_cd[k]) - delta)
	_clash_budget = minf(3.0, _clash_budget + delta * 2.2)
	if not unlocked or not enabled:
		return
	var engaged_men = 0
	var engaged_squads = 0
	var cav_speed = 0.0
	var cav_dist = 1e9
	for sq in sim.squads:
		engaged_men += sq.fighting_count
		if sq.fighting_count >= 3:
			engaged_squads += 1
		if sq.mounted and sq.alive > 0:
			cav_speed = maxf(cav_speed, sq.speed_now)
			cav_dist = minf(cav_dist, sq.center.distance_to(cam_focus))
	var inten = intensity(engaged_men)
	if paused:
		inten *= 0.25
	# melee bed: crowd roar main layer + metal layers + clash one-shots
	_set_layer("melee_main", db_for(inten, -24.0, -8.0))
	_set_layer("melee_metal1", db_for(clampf(inten * 1.25 - 0.10, 0.0, 1.0), -28.0, -11.0))
	_set_layer("melee_metal2", db_for(clampf(inten * 1.5 - 0.40, 0.0, 1.0), -30.0, -13.0))
	# war drums once lines lock
	var drum_level = clampf(float(engaged_squads) / 4.0, 0.0, 1.0) if drums_on else 0.0
	_set_layer("drums", db_for(drum_level * (0.3 if paused else 1.0), -30.0, -17.0))
	# hooves follow fastest cavalry, attenuated by camera distance
	var hoof = clampf((cav_speed - 2.4) / 3.6, 0.0, 1.0) \
		* clampf(1.15 - cav_dist / 90.0, 0.15, 1.0)
	_set_layer("hooves1", db_for(hoof * (0.2 if paused else 1.0), -26.0, -9.0))
	if layers.has("hooves1"):
		(layers["hooves1"] as AudioStreamPlayer).pitch_scale = \
			clampf(0.8 + cav_speed * 0.06, 0.8, 1.25)
	# charge impacts: faction shout + horn / wolf howl, cooldown-gated
	if sim.stats.impacts > _prev_impacts and not paused:
		_prev_impacts = sim.stats.impacts
		# nearest charging squad decides the voice
		var best = null
		var best_d = 1e9
		for sq in sim.squads:
			if sq.mounted and sq.speed_now > 3.0:
				var d = sq.center.distance_to(cam_focus)
				if d < best_d:
					best_d = d
					best = sq
		if best != null:
			var att = clampf(1.1 - best_d / 110.0, 0.25, 1.0)
			if best.faction == 0 and _charge_cd.human <= 0.0:
				_charge_cd.human = 10.0
				_one_shot("horn", -8.0 * att)
				_one_shot("shout_human", -7.0 * att)
			elif best.faction == 1 and _charge_cd.orc <= 0.0:
				_charge_cd.orc = 10.0
				_one_shot("shout_orc", -7.0 * att)
				if _charge_cd.wolf <= 0.0:
					_charge_cd.wolf = 30.0
					_one_shot("wolf_howl", -11.0 * att)
	# first contact of the battle: distant horn
	if engaged_squads > 0 and _prev_engaged_squads == 0 and sim.time > 5.0 \
			and float(cooldowns.get("first_contact", 0.0)) <= 0.0:
		cooldowns["first_contact"] = 1.0
		_one_shot("horn_far", -13.0)
	_prev_engaged_squads = engaged_squads
	# arrows: volley release/fly, capped
	var new_arrows = sim.stats.arrows_fired - _prev_arrows
	_prev_arrows = sim.stats.arrows_fired
	if new_arrows >= 3 and not paused \
			and float(cooldowns.get("volley", 0.0)) <= sim.time:
		cooldowns["volley"] = sim.time + 2.6
		_one_shot("arrow_release", -16.0)
		_one_shot("arrow_fly", -15.0, rng.randf_range(0.92, 1.1))
	# P0.8.3 siege impacts: real stone/wood recordings, distance
	# attenuated from the sim's last wall-hit position, cooldown-capped
	if sim.siege and not paused:
		var att2 = clampf(1.15 - sim.last_wall_hit_pos.distance_to(cam_focus)
			/ 130.0, 0.22, 1.0)
		if sim.stats.wall_hits > _prev_wall_hits:
			_prev_wall_hits = sim.stats.wall_hits
			if float(cooldowns.get("stone_hit", 0.0)) <= sim.time:
				cooldowns["stone_hit"] = sim.time + 0.7
				_one_shot("stone_hit", -4.0 * att2, rng.randf_range(0.88, 1.0))
				_one_shot("rock_crash", -10.0 * att2, rng.randf_range(0.8, 0.95))
		if sim.stats.gate_hits > _prev_gate_hits:
			_prev_gate_hits = sim.stats.gate_hits
			if float(cooldowns.get("gate_hit", 0.0)) <= sim.time:
				cooldowns["gate_hit"] = sim.time + 1.2
				_one_shot("rock_crash", -3.0 * att2, rng.randf_range(0.62, 0.72))
				_one_shot("stone_hit", -9.0 * att2, rng.randf_range(0.7, 0.82))
		if sim.stats.bolt_fired > _prev_bolt_fired:
			_prev_bolt_fired = sim.stats.bolt_fired
			# deep whoosh: real arrow recordings pitched down, no synth
			_one_shot("arrow_fly", -6.0 * att2, 0.52)
			_one_shot("arrow_release", -9.0 * att2, 0.6)
		if sim.stats.bolt_hits > _prev_bolt_hits:
			_prev_bolt_hits = sim.stats.bolt_hits
			_one_shot("clash1", -7.0 * att2, rng.randf_range(0.6, 0.75))
			_one_shot("rock_crash", -8.0 * att2, rng.randf_range(0.9, 1.05))
		if sim.stats.structure_down > _prev_structure_down:
			_prev_structure_down = sim.stats.structure_down
			_one_shot("collapse", -2.0 * att2, rng.randf_range(0.9, 1.0))
			_one_shot("stone_hit", -5.0 * att2, 0.75)
	# near-camera clashes while melee is hot, budget-capped
	if inten > 0.12 and _clash_budget >= 1.0 and not paused:
		_clash_budget -= 1.0
		var key = ["clash1", "clash2", "clash3"][rng.randi_range(0, 2)]
		_one_shot(key, lerpf(-24.0, -13.0, inten))

func _set_layer(key: String, volume_db: float) -> void:
	if layers.has(key):
		var p = layers[key] as AudioStreamPlayer
		p.volume_db = MASTER_DB + volume_db if volume_db > -59.0 else -60.0
