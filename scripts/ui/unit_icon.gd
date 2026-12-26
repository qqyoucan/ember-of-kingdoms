class_name EOKUnitIcon
extends Control
## P0.6 bottom-card unit icon: approved game-icons.net emblems
## (CC BY 3.0, Lorc / Delapouite), gold versions matching the
## Roman vexillum (+ P0.8 siege engines: siege-tower / catapult).

var glyph: String = "sword"
var heavy: bool = false
var col: Color = Color(0.92, 0.85, 0.62)
var _tex: Texture2D = null

func _ready() -> void:
	var file = "sword03_gold"
	match glyph:
		"spear": file = "spear01_gold"

		"ram": file = "ram01_gold"
		"catapult": file = "catapult01_gold"
		"bow": file = "bow01_gold"
		"horse": file = "heavy03_gold" if heavy else "horse01_gold"
	_tex = load("res://assets/icons/final/%s.png" % file)
	queue_redraw()

func _draw() -> void:
	if _tex == null:
		return
	var s = minf(size.x, size.y)
	var rect = Rect2((size - Vector2(s, s)) * 0.5, Vector2(s, s))
	draw_texture_rect(_tex, rect, false)
