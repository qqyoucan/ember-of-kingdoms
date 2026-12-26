class_name EOKTouchGestures
extends RefCounted
## Pure touch-gesture recogniser for iPad play (P0.2). No nodes, no sim:
## feed raw touch points with timestamps, get semantic actions back.
## Main.gd translates actions into selection / orders / camera moves.
##
## Gesture contract (also shown in the in-game help):
##  - Tap (1 finger, short, still)        -> "tap"        select / move / attack
##  - Drag from a selected squad          -> "form_drag"  formation width+facing
##  - Long-press at destination, drag     -> "form_drag"  arrow = facing+width
##    (squad selected)                       (P0.8.3: drag out the facing
##                                            arrow, release to confirm)
##  - Long-press then drag (no selection) -> "box"        box-select rectangle
##  - 1-finger drag elsewhere             -> "pan"        camera pan
##  - 2-finger pinch / drag / twist       -> "pinch"      zoom+pan+rotate+pitch
## Actions are Dictionaries; a tap only fires on release, so a tap can
## never also pan the camera, and a second finger cancels any 1-finger
## gesture in progress (no accidental orders while pinching).

# P0.8.3 iPad-friendly thresholds: a deliberate tap may rest ~0.6s and
# drift a finger-width; the old 0.38s/16px limits silently ate taps
# (Hao: cannot tap-select / tap-move at all).
const TAP_MAX_SECONDS := 0.65
const TAP_MAX_TRAVEL := 26.0
const LONG_PRESS_SECONDS := 0.42
const DRAG_START_TRAVEL := 18.0

var touches: Dictionary = {}  # index -> {pos, start, t0, long}
var mode := "none"            # none|pending|pan|form|box|pinch
var form_anchor := Vector2.ZERO
var box_anchor := Vector2.ZERO
var pinch_dist := 0.0
var pinch_mid := Vector2.ZERO
var pinch_angle := 0.0
# set by main: returns true when a screen point is on a selected squad
var form_hit_test: Callable = Callable()
# set by main: true while a squad is selected, so long-press+drag at the
# destination draws the facing arrow instead of a box-select
var long_press_form: Callable = Callable()
var form_arrow := false

func reset() -> void:
	touches.clear()
	mode = "none"

## Returns an Array of action Dictionaries.
func press(index: int, pos: Vector2, now: float) -> Array:
	touches[index] = {"pos": pos, "start": pos, "t0": now, "long": false}
	if touches.size() == 2:
		# second finger: cancel whatever the first was doing, start pinch
		var pts = _points()
		pinch_dist = pts[0].distance_to(pts[1])
		pinch_mid = (pts[0] + pts[1]) * 0.5
		pinch_angle = (pts[1] - pts[0]).angle()
		mode = "pinch"
		return [{"kind": "gesture_cancel"}]
	if touches.size() == 1:
		mode = "pending"
	return []

func drag(index: int, pos: Vector2, now: float) -> Array:
	if not touches.has(index):
		return []
	var t: Dictionary = touches[index]
	var prev: Vector2 = t.pos
	t.pos = pos
	if mode == "pinch" and touches.size() >= 2:
		var pts = _points()
		var dist = pts[0].distance_to(pts[1])
		var mid = (pts[0] + pts[1]) * 0.5
		var ang = (pts[1] - pts[0]).angle()
		var action = {
			"kind": "pinch",
			"zoom": (pinch_dist / maxf(1.0, dist)) if pinch_dist > 0.0 else 1.0,
			"pan": mid - pinch_mid,
			"rotate": wrapf(ang - pinch_angle, -PI, PI),
			# two fingers sliding vertically together tilts the camera
			"pitch": (mid.y - pinch_mid.y) * 0.0022,
		}
		pinch_dist = dist
		pinch_mid = mid
		pinch_angle = ang
		return [action]
	if touches.size() != 1:
		return []
	var travel: float = pos.distance_to(t.start)
	if mode == "pending":
		if now - float(t.t0) >= LONG_PRESS_SECONDS and travel < DRAG_START_TRAVEL * 2.2:
			t.long = true
		if travel >= DRAG_START_TRAVEL:
			if bool(t.long) and long_press_form.is_valid() \
					and bool(long_press_form.call()):
				# P0.8.3 destination arrow: anchor = where the squad goes,
				# drag vector = facing (length sets width), release confirms
				mode = "form"
				form_arrow = true
				form_anchor = t.start
			elif bool(t.long):
				mode = "box"
				box_anchor = t.start
			elif form_hit_test.is_valid() and bool(form_hit_test.call(t.start)):
				mode = "form"
				form_arrow = false
				form_anchor = t.start
			else:
				mode = "pan"
	if mode == "pan":
		return [{"kind": "pan", "delta": pos - prev}]
	if mode == "form":
		return [{"kind": "form_drag", "from": form_anchor, "to": pos,
			"done": false, "arrow": form_arrow}]
	if mode == "box":
		return [{"kind": "box", "rect": Rect2(box_anchor, pos - box_anchor).abs(), "done": false}]
	return []

## Call periodically so a still long-press registers before the drag.
func poll(now: float) -> Array:
	if mode == "pending" and touches.size() == 1:
		var t: Dictionary = touches.values()[0]
		if now - float(t.t0) >= LONG_PRESS_SECONDS:
			t.long = true
			return [{"kind": "long_press", "pos": t.pos}]
	return []

func release(index: int, pos: Vector2, now: float) -> Array:
	if not touches.has(index):
		return []
	var t: Dictionary = touches[index]
	touches.erase(index)
	if mode == "pinch":
		if touches.size() < 2:
			mode = "none"
			# remaining finger must not turn into a tap/pan afterwards
			for k in touches:
				touches[k].t0 = now - 99.0
				touches[k].start = touches[k].pos
			if touches.size() == 1:
				mode = "pending"
		return []
	if touches.size() > 0:
		return []
	var travel: float = pos.distance_to(t.start)
	var held: float = now - float(t.t0)
	var finished_mode = mode
	mode = "none"
	match finished_mode:
		"form":
			return [{"kind": "form_drag", "from": form_anchor, "to": pos,
				"done": true, "arrow": form_arrow}]
		"box":
			return [{"kind": "box", "rect": Rect2(box_anchor, pos - box_anchor).abs(), "done": true}]
		"pan":
			return []
		_:
			# P0.8.3 a still finger always taps on release, however long
			# it rested (long-press only arms the drag gestures)
			if travel <= TAP_MAX_TRAVEL and (held <= TAP_MAX_SECONDS
					or bool(t.long)):
				return [{"kind": "tap", "pos": pos}]
			return []

func _points() -> Array:
	var pts: Array = []
	for k in touches:
		pts.append(touches[k].pos)
	return pts

## P0.4 grab-the-ground camera pan: dragging right pulls the world right
## (focus moves left), dragging down pulls the world down (focus moves
## toward the top of the screen). yaw: camera look direction angle,
## forward = (sin yaw, cos yaw). Returns world-space focus movement.
static func camera_pan_move(yaw: float, screen_delta: Vector2, scale: float) -> Vector2:
	var fwd = Vector2(sin(yaw), cos(yaw))
	var screen_right = Vector2(-fwd.y, fwd.x)
	return (-screen_right * screen_delta.x + fwd * screen_delta.y) * scale

## P0.7.1 WASD camera pan, screen-relative at any yaw (TW convention):
## pan.x = D(+)/A(-), pan.y = W(+)/S(-). W = toward top of screen,
## A = screen left, D = screen right, whatever the camera rotation.
static func camera_key_move(yaw: float, pan: Vector2) -> Vector2:
	var fwd = Vector2(sin(yaw), cos(yaw))          # toward top of screen
	var screen_right = Vector2(-fwd.y, fwd.x)      # toward right of screen
	return fwd * pan.y + screen_right * pan.x

## P0.8.3 destination-arrow preview math (shared by main + tests):
## anchor = formation centre destination, drag vector direction =
## facing, drag length = formation width (short drag = narrow/deep,
## long drag = wide/shallow). Returns facing/cols/facing_vec/mid.
static func form_preview(anchor: Vector2, drag_end: Vector2,
		spacing: float, alive: int) -> Dictionary:
	var v = drag_end - anchor
	var fwd = v.normalized() if v.length() > 0.01 else Vector2(0, -1)
	var cols = clampi(int(round(v.length() / maxf(0.1, spacing))) + 1,
		2, maxi(2, alive))
	return {"facing": atan2(fwd.x, fwd.y), "facing_vec": fwd,
		"cols": cols, "mid": anchor}

## P0.4 banner tap target: generous finger-sized screen-space hit disc.
static func banner_hit(screen: Vector2, banner_screen: Vector2, radius_px: float) -> bool:
	return screen.distance_to(banner_screen) <= radius_px
