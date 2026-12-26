class_name EOKHud
extends CanvasLayer
## Battle HUD: army strength, squad cards, orders, time controls, minimap.
## Every button is wired to a real action in main.gd.

signal pause_toggled
signal speed_set(multiplier: float)
signal order_action(action: String)
signal card_clicked(squad_id: int, append: bool)
signal menu_action(action: String)
signal minimap_jump(world_pos: Vector2)
signal camera_action(action: String)
signal auto_toggled(squad_id: int)
signal auto_all_toggled()
signal inspect_closed()
signal sound_toggled()
signal drums_toggled()
signal deploy_action(action: String)
signal restart_requested()
signal terrain_selected(kind: String)  # P0.7 battlefield select

var sim: EOKBattleSim
var top_label: Label
var perf_label: Label
var info_label: Label
var pause_btn: Button
var speed_btns: Dictionary = {}
var cards: Array = []
var minimap: Control
var menu_panel: PanelContainer
var help_panel: PanelContainer
var box_rect: ColorRect
var event_label: Label
var bar_human: ColorRect
var bar_orc: ColorRect
var _events_shown = 0
var _event_fade = 0.0
var info_panel: PanelContainer
var info_title: Label
var info_body: Label
var info_auto_btn: Button
var inspected_id = -1
var auto_btns: Array = []
var card_parts: Array = []  # {icon,name,hp_bg,hp_fg,nums,state}
var last_selected: Array = []
var sound_btn: Button
var shake_btn: Button
var drums_btn: Button
var card_box: HBoxContainer
var auto_box: HBoxContainer
var card_sids: Array = []
var siege_label: Label
var deploy_panel: PanelContainer
var deploy_hint: Label
var deploy_title: Label
var select_panel: PanelContainer  # P0.7 terrain select
var select_open: bool = false
var result_panel: PanelContainer
var result_body: Label
var _last_card_click_msec: int = 0
signal card_double_clicked(squad_id: int)
var update_timer = 0.0

const GOLD := Color(0.88, 0.78, 0.55)
const PARCH := Color(0.92, 0.89, 0.80)

func _panel_style() -> StyleBoxFlat:
	var s = StyleBoxFlat.new()
	s.bg_color = Color(0.10, 0.11, 0.12, 0.82)
	s.border_color = Color(0.55, 0.48, 0.33, 0.9)
	s.set_border_width_all(1)
	s.set_corner_radius_all(4)
	s.set_content_margin_all(8)
	return s

func _btn(text: String, min_w: float = 0.0) -> Button:
	var b = Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 46)  # finger-sized (iPad)
	b.add_theme_font_size_override("font_size", 16)
	b.add_theme_color_override("font_color", PARCH)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	var normal = StyleBoxFlat.new()
	normal.bg_color = Color(0.16, 0.17, 0.19, 0.92)
	normal.border_color = Color(0.45, 0.40, 0.28)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(3)
	var hover = normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.26, 0.27, 0.29, 0.95)
	var pressed = normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.42, 0.36, 0.20, 0.95)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b

func _label(text: String, size_px: int = 15, color: Color = PARCH) -> Label:
	var l = Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.text = text
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	return l

func build(p_sim: EOKBattleSim) -> void:
	sim = p_sim
	# top centre: army strength + clock
	var top = PanelContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_stylebox_override("panel", _panel_style())
	top.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top.position = Vector2(-260, 8)
	top.custom_minimum_size = Vector2(520, 44)
	add_child(top)
	top_label = _label("", 17, GOLD)
	top_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_child(top_label)
	# top-left perf
	perf_label = _label("", 13, Color(0.80, 0.86, 0.80))
	perf_label.position = Vector2(10, 8)
	add_child(perf_label)
	# top-right time controls
	var time_box = HBoxContainer.new()
	time_box.mouse_filter = Control.MOUSE_FILTER_PASS
	time_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	time_box.position = Vector2(-392, 8)
	time_box.add_theme_constant_override("separation", 4)
	add_child(time_box)
	pause_btn = _btn("暂停", 76)
	pause_btn.pressed.connect(func() -> void: pause_toggled.emit())
	time_box.add_child(pause_btn)
	for spec in [["0.5x", 0.5], ["1x", 1.0], ["2x", 2.0], ["4x", 4.0]]:
		var b = _btn(spec[0], 58)
		var mult: float = spec[1]
		b.pressed.connect(func() -> void: speed_set.emit(mult))
		time_box.add_child(b)
		speed_btns[mult] = b
	# bottom centre squad cards (5 field / 7 siege with engines)
	card_box = HBoxContainer.new()
	card_box.mouse_filter = Control.MOUSE_FILTER_PASS
	card_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	card_box.add_theme_constant_override("separation", 6)
	add_child(card_box)
	auto_box = HBoxContainer.new()
	auto_box.mouse_filter = Control.MOUSE_FILTER_PASS
	auto_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	auto_box.add_theme_constant_override("separation", 6)
	add_child(auto_box)
	_build_cards()
	# bottom-right orders
	var orders = GridContainer.new()
	orders.mouse_filter = Control.MOUSE_FILTER_PASS
	orders.columns = 2
	orders.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	orders.position = Vector2(-244, -322)
	orders.add_theme_constant_override("h_separation", 5)
	orders.add_theme_constant_override("v_separation", 5)
	add_child(orders)
	# P0.5 simplified orders only: move/attack are tap commands,
	# buttons are hold / retreat / autonomous-all.
	for spec in [["原地坚守", "hold"], ["撤退", "retreat"],
			["朝向左转", "face_left"], ["朝向右转", "face_right"],
			["全军自主战斗", "auto_all"]]:
		var b = _btn(spec[0], 116)
		var act: String = spec[1]
		b.pressed.connect(func() -> void: order_action.emit(act))
		orders.add_child(b)
	# selection info above cards
	info_label = _label("", 14, GOLD)
	info_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	info_label.position = Vector2(-400, -196)
	add_child(info_label)
	# army strength bars under the top panel (remaining men, both sides)
	var bar_bg = ColorRect.new()
	bar_bg.color = Color(0.08, 0.08, 0.09, 0.85)
	bar_bg.anchor_left = 0.5
	bar_bg.anchor_right = 0.5
	bar_bg.offset_left = -260
	bar_bg.offset_right = 260
	bar_bg.offset_top = 56
	bar_bg.offset_bottom = 66
	bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar_bg)
	bar_human = ColorRect.new()
	bar_human.color = Color(0.35, 0.50, 0.72)
	bar_human.anchor_left = 0.5
	bar_human.anchor_right = 0.5
	bar_human.offset_left = -260
	bar_human.offset_right = 0
	bar_human.offset_top = 56
	bar_human.offset_bottom = 66
	bar_human.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar_human)
	bar_orc = ColorRect.new()
	bar_orc.color = Color(0.62, 0.30, 0.16)
	bar_orc.anchor_left = 0.5
	bar_orc.anchor_right = 0.5
	bar_orc.offset_left = 0
	bar_orc.offset_right = 260
	bar_orc.offset_top = 56
	bar_orc.offset_bottom = 66
	bar_orc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar_orc)
	# key battle events, centre-left, only what matters
	event_label = _label("", 17, Color(0.95, 0.85, 0.60))
	event_label.position = Vector2(14, 64)
	event_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(event_label)
	siege_label = _label("", 16, Color(0.95, 0.80, 0.50))
	siege_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	siege_label.position = Vector2(-430, 70)
	siege_label.size = Vector2(860, 26)
	siege_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	siege_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(siege_label)
	# P0.5: no camera buttons (gestures only); sound/menu/help remain
	var cam_box = GridContainer.new()
	cam_box.mouse_filter = Control.MOUSE_FILTER_PASS
	cam_box.columns = 2
	cam_box.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	cam_box.position = Vector2(-244, -492)
	cam_box.add_theme_constant_override("h_separation", 5)
	cam_box.add_theme_constant_override("v_separation", 5)
	add_child(cam_box)
	for spec in [["声音:开", "sound"], ["战鼓:开", "drums"],
			["震屏:开", "shake"], ["菜单", "menu"], ["帮助", "help"]]:
		var cb = _btn(spec[0], 116)
		var act: String = spec[1]
		cb.pressed.connect(func() -> void: camera_action.emit(act))
		cam_box.add_child(cb)
		if act == "sound":
			sound_btn = cb
		elif act == "drums":
			drums_btn = cb
		elif act == "shake":
			shake_btn = cb
	# minimap bottom-left
	minimap = load("res://scripts/ui/minimap.gd").new()
	minimap.sim = sim
	minimap.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	minimap.position = Vector2(10, -216)
	minimap.jump_to.connect(func(p: Vector2) -> void: minimap_jump.emit(p))
	add_child(minimap)
	# box select rectangle
	box_rect = ColorRect.new()
	box_rect.color = Color(0.95, 0.85, 0.45, 0.14)
	box_rect.visible = false
	box_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box_rect)
	_build_menu()
	_build_help()
	_build_info_panel()
	_build_deploy_panel()
	_build_result_panel()
	_build_select_panel()



## Squad cards follow the player roster: five squads in the field,
## seven in a siege (ram + catapult get their own cards).
func _build_cards() -> void:
	for c in card_box.get_children():
		c.queue_free()
	for c in auto_box.get_children():
		c.queue_free()
	cards.clear()
	card_parts.clear()
	auto_btns.clear()
	card_sids.clear()
	for sq in sim.squads:
		if sq.faction == 0:
			card_sids.append(sq.id)
	var n = card_sids.size()
	var w = 154.0 if n <= 5 else 118.0
	var total_w = float(n) * w + float(n - 1) * 6.0
	card_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	card_box.offset_left = -total_w * 0.5
	card_box.offset_right = total_w * 0.5
	card_box.offset_top = -166
	card_box.offset_bottom = -66
	auto_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	auto_box.offset_left = -total_w * 0.5
	auto_box.offset_right = total_w * 0.5
	auto_box.offset_top = -58
	auto_box.offset_bottom = -12
	for i in n:
		var sid: int = card_sids[i]
		var b = _btn("", w)
		b.custom_minimum_size = Vector2(w, 100)
		b.text = ""
		b.pressed.connect(func() -> void:
			var now = Time.get_ticks_msec()
			if now - _last_card_click_msec < 420:
				card_double_clicked.emit(sid)
			_last_card_click_msec = now
			card_clicked.emit(sid, Input.is_key_pressed(KEY_SHIFT)))
		card_box.add_child(b)
		cards.append(b)
		var sq0 = sim.squads[sid]
		var icon = load("res://scripts/ui/unit_icon.gd").new()
		icon.glyph = EOKBattleSim.banner_glyph(sq0.type)
		icon.heavy = sq0.type == "heavy_cav"
		var icon_s = 52.0 if n <= 5 else 42.0
		icon.position = Vector2(3, 2)
		icon.size = Vector2(icon_s, icon_s)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(icon)
		var name_l = _label("", 17 if n <= 5 else 15, GOLD)
		name_l.position = Vector2(icon_s + 6, 2)
		name_l.size = Vector2(w - icon_s - 8, 26)
		name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(name_l)
		var state_l = _label("", 13)
		state_l.position = Vector2(icon_s + 6, 28)
		state_l.size = Vector2(w - icon_s - 8, 24)
		state_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(state_l)
		var hp_bg = ColorRect.new()
		hp_bg.color = Color(0.05, 0.05, 0.05, 0.85)
		hp_bg.position = Vector2(7, 58)
		hp_bg.size = Vector2(w - 14, 17)
		hp_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(hp_bg)
		var hp_fg = ColorRect.new()
		hp_fg.color = Color(0.30, 0.78, 0.32, 0.98)
		hp_fg.position = Vector2(8, 59)
		hp_fg.size = Vector2(w - 16, 15)
		hp_fg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(hp_fg)
		var nums_l = _label("", 15 if n <= 5 else 13)
		nums_l.position = Vector2(7, 76)
		nums_l.size = Vector2(w - 14, 22)
		nums_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(nums_l)
		card_parts.append({"icon": icon, "name": name_l, "state": state_l,
			"hp_fg": hp_fg, "nums": nums_l, "hp_w": w - 16.0})
		var ab = _btn("自主:关", w)
		ab.custom_minimum_size = Vector2(w, 46)
		ab.pressed.connect(func() -> void: auto_toggled.emit(sid))
		auto_box.add_child(ab)
		auto_btns.append(ab)

func rebuild_cards() -> void:
	_events_shown = 0
	if event_label:
		event_label.text = ""
	_build_cards()

func _build_deploy_panel() -> void:
	deploy_panel = PanelContainer.new()
	deploy_panel.mouse_filter = Control.MOUSE_FILTER_PASS
	deploy_panel.add_theme_stylebox_override("panel", _panel_style())
	deploy_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	deploy_panel.position = Vector2(-430, 74)
	deploy_panel.custom_minimum_size = Vector2(860, 0)
	add_child(deploy_panel)
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	deploy_panel.add_child(vb)
	deploy_title = _label("", 18, GOLD)
	deploy_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(deploy_title)
	refresh_deploy_title()
	deploy_hint = _label("点选部队点地面移动 · 长按目的地拖箭头定朝向宽窄 · 拖拽部队定位置", 15)
	deploy_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(deploy_hint)
	var row = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	vb.add_child(row)
	for spec in [["朝向旋转", "rotate"], ["阵型变宽", "widen"], ["阵型变窄", "narrow"],
			["恢复默认阵位", "reset"]]:
		var b = _btn(spec[0], 150)
		var act: String = spec[1]
		b.pressed.connect(func() -> void: deploy_action.emit(act))
		row.add_child(b)
	var start = _btn("开始战斗", 300)
	start.custom_minimum_size = Vector2(320, 64)
	start.add_theme_font_size_override("font_size", 26)
	var gold = StyleBoxFlat.new()
	gold.bg_color = Color(0.45, 0.34, 0.14, 0.97)
	gold.border_color = Color(0.95, 0.80, 0.45)
	gold.set_border_width_all(2)
	gold.set_corner_radius_all(4)
	start.add_theme_stylebox_override("normal", gold)
	start.pressed.connect(func() -> void: deploy_action.emit("start"))
	row.add_child(start)

## P0.7 deploy title carries the current terrain name.
func refresh_deploy_title() -> void:
	if deploy_title:
		if sim != null and sim.siege and sim.defend_mode:
			deploy_title.text = "守城部署 — 弓手步兵可部署城墙上，点城墙吸附墙顶；楼梯在墙内侧上下"
		elif sim != null and sim.siege:
			deploy_title.text = "攻城部署 — 冲车对城门、投石车压箭塔、步兵云梯攀墙，破门或占领广场旗帜获胜"
		else:
			deploy_title.text = "部署阶段 · %s — 在高亮区域内自由布局（点选部队后点地面移动，或直接拖拽部队）" \
				% EOKTerrain.kind_name()

## P0.7 battlefield select: five big icon-first buttons shown before
## deployment (and again on restart). Picking one regenerates terrain
## with a fresh seed, rebuilds the field and re-enters deployment.
func _build_select_panel() -> void:
	select_panel = PanelContainer.new()
	select_panel.add_theme_stylebox_override("panel", _panel_style())
	select_panel.set_anchors_preset(Control.PRESET_CENTER)
	select_panel.position = Vector2(-575, -190)
	select_panel.custom_minimum_size = Vector2(1150, 0)
	select_panel.visible = false
	add_child(select_panel)
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	select_panel.add_child(vb)
	var title = _label("选择战场", 30, GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)
	var sub = _label("地形随机生成 · 双方地形对称 · 选定后进入部署", 15)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(sub)
	var row = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	vb.add_child(row)
	for spec in [["平原", "plain", "低起伏 · 少林"], ["丘陵高地", "hills", "高地 · 抢占山头"],
			["森林", "forest", "密林 · 伏击"], ["河谷渡口", "river", "河流 · 浅滩渡河"],
			["攻城", "siege", "城墙 · 冲车云梯"], ["守城", "defend", "弓手上墙 · 楼梯"],
		["随机", "random", "听天由命"]]:
		var b = _btn("", 152)
		b.custom_minimum_size = Vector2(152, 118)
		var name_l = _label(spec[0], 27, GOLD)
		name_l.position = Vector2(0, 22)
		name_l.size = Vector2(152, 40)
		name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(name_l)
		var desc_l = _label(spec[2], 15)
		desc_l.position = Vector2(0, 74)
		desc_l.size = Vector2(152, 26)
		desc_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		desc_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(desc_l)
		var kind: String = spec[1]
		b.pressed.connect(func() -> void: terrain_selected.emit(kind))
		row.add_child(b)

func show_select() -> void:
	select_open = true
	select_panel.visible = true
	if result_panel:
		result_panel.visible = false
	if menu_panel:
		menu_panel.visible = false

func hide_select() -> void:
	select_open = false
	select_panel.visible = false
	refresh_deploy_title()


func show_hint(text: String) -> void:
	event_label.text = text
	event_label.modulate.a = 1.0
	_event_fade = 5.0

func show_deploy_hint(text: String) -> void:
	if deploy_hint:
		deploy_hint.text = text

func _build_result_panel() -> void:
	result_panel = PanelContainer.new()
	result_panel.add_theme_stylebox_override("panel", _panel_style())
	result_panel.set_anchors_preset(Control.PRESET_CENTER)
	result_panel.position = Vector2(-340, -280)
	result_panel.custom_minimum_size = Vector2(680, 0)
	result_panel.visible = false
	add_child(result_panel)
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	result_panel.add_child(vb)
	result_body = _label("", 17)
	vb.add_child(result_body)
	var again = _btn("再来一局（选择战场）", 320)
	again.custom_minimum_size = Vector2(340, 60)
	again.add_theme_font_size_override("font_size", 22)
	again.pressed.connect(func() -> void: restart_requested.emit())
	vb.add_child(again)

func show_result() -> void:
	var r = sim.result_stats()
	var lines: Array = []
	lines.append("%s 获胜" % ("人类王国" if r.winner == 0 else "兽族"))
	for faction in 2:
		var f: Dictionary = r.factions[faction]
		lines.append("%s：存活 %d · 阵亡 %d · 逃散 %d · 被俘 %d · 击杀 %d" % [
			"人类" if faction == 0 else "兽族", f.alive, f.deaths, f.escaped,
			f.captured, f.kills])
	if r.get("siege", false):
		lines.append("攻城结果：%s · 城门%s · 箭塔摧毁 %d · 广场占领 %d%%" % [
			str(r.get("siege_result", "")), "已破" if r.gate_broken else "未破",
			int(r.get("towers_dead", 0)), int(r.get("capture", 0.0))])
	lines.append("— 各队战绩 —")
	for sq in sim.squads:
		lines.append("%s：击杀 %d · 存活 %d/%d%s" % [sq.name, sq.kills,
			sq.alive, sq.full, " · 已溃散" if sq.shattered else ""])
	result_body.text = "\n".join(lines)
	result_panel.visible = true

func _build_menu() -> void:
	menu_panel = PanelContainer.new()
	menu_panel.add_theme_stylebox_override("panel", _panel_style())
	menu_panel.set_anchors_preset(Control.PRESET_CENTER)
	menu_panel.position = Vector2(-150, -150)
	menu_panel.custom_minimum_size = Vector2(300, 300)
	menu_panel.visible = false
	add_child(menu_panel)
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	menu_panel.add_child(vb)
	var title = _label("诸国余烬", 26, GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)
	var sub = _label("EMBER OF KINGDOMS · P0.8.3 云梯弩炮与触控修复", 13)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(sub)
	var credit = _label("Icons made by Lorc, Delapouite and HeavenlyDog.\nAvailable on https://game-icons.net", 11, Color(0.72, 0.68, 0.58))
	credit.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(credit)
	for spec in [["继续战斗", "resume"], ["重新开始", "restart"], ["退出游戏", "quit"]]:
		var b = _btn(spec[0], 260)
		b.custom_minimum_size.y = 44
		var act: String = spec[1]
		b.pressed.connect(func() -> void: menu_action.emit(act))
		vb.add_child(b)

func _build_help() -> void:
	help_panel = PanelContainer.new()
	help_panel.add_theme_stylebox_override("panel", _panel_style())
	help_panel.set_anchors_preset(Control.PRESET_CENTER)
	help_panel.position = Vector2(-320, -250)
	help_panel.custom_minimum_size = Vector2(640, 500)
	help_panel.visible = false
	add_child(help_panel)
	var text = _label(
		"部署阶段：在高亮区内点选部队后点地面移动，或直接拖拽部队；按钮调朝向/宽窄，点「开始战斗」开战。\n" +
		"操作说明（iPad 触控）\n" +
		"点按我方战旗/小队 选中 · 点按地面 移动 · 点按兽族战旗 攻击\n战旗图标：剑=步兵 枪=长枪 弓=弓手 马=骑兵/狼骑；旗上绿条=我方兵力 红条=敌方兵力\n" +
		"长按目的地后拖出箭头 指定移动朝向与阵型宽窄（松手确认）· 未选中时长按拖拽 框选多队\n" +
		"选中部队全体金色描边+战旗放大金边，攻击目标红色描边\n" +
		"单指拖动 抓地平移镜头 · 双指捏合 缩放 · 双指拖动 平移 · 双指扭转 旋转镜头\n" +
		"双指上下滑动 调俯角（无视角按钮）· 底部卡片 点选小队\n选中部队有金色朝向箭头，朝向左转/右转按钮转身；正面防御最强，侧翼/背后攻击伤害与士气惩罚更高。\n" +
		"暂停后仍可下令，恢复后执行。\n\n操作说明（鼠标键盘）\n" +
		"左键 点选小队 · 拖拽框选 · Shift 追加选择 · 双击小队定位镜头\n" +
		"右键 地面移动 · 右键兽族攻击 · 右键拖拽指定阵型宽度与朝向\n" +
		"Shift+右键 追加连续指令 · 双击右键或 R 奔跑切换\n" +
		"H 原地坚守 · G 编组移动开关 · Ctrl+数字编组 · 数字键召回编组\n" +
		"Space 暂停/恢复（暂停可下令）· [ ] 调整时间倍率\n" +
		"WASD 移动镜头 · 滚轮缩放 · 中键拖动平移 · Q/E 旋转 · Z/X 俯角\n" +
		"Esc 菜单 · F1 帮助\n\n" +
		"剑盾正面推进，长枪正面克制骑兵冲锋但侧翼薄弱，弓弩保持距离射击（弩穿甲、装填慢）。\n" +
		"骑兵/狼骑速度快、冲锋需助跑，撞阵后须脱离重整；高地增射程，下坡冲锋更猛，渡河减速（道路渡口除外）。\n" +
		"士气崩溃的部队会溃逃；队长阵亡重创士气。\n\n" +
		"攻城：点城门派冲车撞门，点箭塔/城墙派投石车抛射，步兵点城墙架云梯攀墙，骑兵不能爬墙、破门后入城。云梯单列逐个攀爬，登顶瞬间最脆弱，墙头守军以多打少可推落攀墙者；单架云梯攻有守军墙段必被压制，多点架梯分散守军、弓手压制墙头才能登墙。箭塔弩炮射粗大弩箭优先打冲车/投石车，器械有耐久会被打毁，推进时用投石车先压箭塔。城墙厚重不可穿行，隔墙近战打不到、弓箭被墙体挡下（墙上射墙下占优，墙下射墙上受垛口掩护大减），投石可越墙抛射。破门后占领广场旗帜圈获胜。\n" +
		"守城：部署时点城墙把弓手步兵放上墙顶；墙内侧四处楼梯上下城墙，点墙上位置自动经楼梯，点墙下自动下墙。守住广场旗帜或打溃攻方获胜。", 16)
	help_panel.add_child(text)

func set_box_rect(rect: Rect2, visible_: bool) -> void:
	box_rect.visible = visible_
	if visible_:
		box_rect.position = rect.position
		box_rect.size = rect.size

func refresh(selected: Array, paused: bool, speed: float, fps: float,
		sim_ms: float, draw_calls: int, group_mode: bool, delta: float) -> void:
	if deploy_panel:
		deploy_panel.visible = sim.phase == "deploy" and not select_open
	if sim.battle_over and result_panel and not result_panel.visible:
		show_result()
	update_timer -= delta
	if _event_fade > 0.0:
		_event_fade -= delta
		event_label.modulate.a = clampf(_event_fade / 2.0, 0.0, 1.0)
	perf_label.text = "诸国余烬 P0.8.3 · FPS %d · 模拟 %.2f ms · Draw %d · 接敌 %d" % [
		int(fps), sim_ms, draw_calls, sim.stats.engaged]
	if update_timer > 0.0:
		return
	update_timer = 0.2
	var mins = int(sim.time) / 60
	var secs = int(sim.time) % 60
	var ha = sim.army_alive(0)
	var oa = sim.army_alive(1)
	var hm = 0.0
	var om = 0.0
	for sq2 in sim.squads:
		if sq2.alive > 0:
			if sq2.faction == 0: hm += sq2.morale
			else: om += sq2.morale
	var hn = 0
	var on = 0
	var hfull = 0
	var ofull = 0
	for sq3 in sim.squads:
		if sq3.faction == 0:
			hn += 1
			hfull += sq3.full
		else:
			on += 1
			ofull += sq3.full
	top_label.text = "人类 %d 士气%d    %02d:%02d    兽族 %d 士气%d" % [
		ha, int(hm / float(maxi(1, hn))), mins, secs, oa, int(om / float(maxi(1, on)))]
	bar_human.offset_right = -260.0 + 260.0 * float(ha) / float(maxi(1, hfull))
	bar_orc.offset_left = 260.0 - 260.0 * float(oa) / float(maxi(1, ofull))
	if sim.siege:
		var eng_txt = ""
		for esq in sim.squads:
			if esq.engine == "ram":
				eng_txt += " · 冲车%s" % ("已毁" if esq.engine_dead else
					"%d%%" % int(esq.engine_hp / maxf(1.0, esq.engine_max) * 100.0))
			elif esq.engine == "catapult":
				eng_txt += " · 投石车%s" % ("已毁" if esq.engine_dead else
					"%d%%" % int(esq.engine_hp / maxf(1.0, esq.engine_max) * 100.0))
		siege_label.text = "%s目标：%s · 城门 %s · 箭塔 %d/%d%s · 占领 %d%%" % [
			"守城" if sim.defend_mode else "攻城",
			"守住广场旗帜" if sim.defend_mode else "破城门或占领广场旗帜",
			"已破" if sim.gate_broken else "%d%%" % int(sim.gate_hp / sim.gate_max * 100.0),
			sim.towers.filter(func(tw: Dictionary) -> bool: return not tw.dead).size(),
			sim.towers.size(), eng_txt, int(sim.capture)]
	else:
		siege_label.text = ""
	if sim.battle_events.size() > _events_shown:
		_events_shown = sim.battle_events.size()
		var lines: Array = []
		for ev in sim.battle_events.slice(maxi(0, sim.battle_events.size() - 3)):
			lines.append(ev.text)
		event_label.text = "\n".join(lines)
		event_label.modulate.a = 1.0
		_event_fade = 6.0
	pause_btn.text = "继续" if paused else "暂停"
	for mult in speed_btns:
		(speed_btns[mult] as Button).modulate = \
			Color(1.25, 1.1, 0.7) if is_equal_approx(mult, speed) and not paused else Color.WHITE
	var names: Dictionary = EOKConfig.load_config().get("formation_names_zh", {})
	last_selected = selected
	for i in cards.size():
		var sq = sim.squads[card_sids[i]]
		var state = sim.squad_status(sq)  # truthful: idle never says combat
		if state == "行军" and bool(sq.order.get("run", false)):
			state = "奔跑行军"
		var parts: Dictionary = card_parts[i]
		(parts.name as Label).text = str(sq.t.get("name_zh", sq.type))
		var state_col = Color(0.95, 0.55, 0.25) if state in ["战斗", "冲锋"] else \
			(Color(0.95, 0.35, 0.28) if state == "溃逃" else PARCH)
		var adv_l = str(sim.position_advantage(sq).get("label", ""))
		(parts.state as Label).text = state + " " + adv_l if adv_l != "" else state + "·" + sim.morale_state(sq)
		(parts.state as Label).add_theme_color_override("font_color", state_col)
		var frac = sim.squad_hp_fraction(sq)
		(parts.hp_fg as ColorRect).size.x = maxf(1.0, float(parts.hp_w) * frac)
		if sq.engine == "catapult":
			(parts.nums as Label).text = "%d/%d 人 · 器械%d%% · 石弹%d" % [
				sq.alive, sq.full,
				int(sq.engine_hp / maxf(1.0, sq.engine_max) * 100.0), sq.ammo]
		elif sq.engine == "ram":
			(parts.nums as Label).text = "%d/%d 人 · 器械%d%%" % [
				sq.alive, sq.full,
				int(sq.engine_hp / maxf(1.0, sq.engine_max) * 100.0)]
		else:
			(parts.nums as Label).text = "%d/%d 人 · 兵力%d%%" % [
				sq.alive, sq.full, int(frac * 100.0)]
		(cards[i] as Button).modulate = \
			Color(1.3, 1.15, 0.75) if card_sids[i] in selected else Color.WHITE
		(auto_btns[i] as Button).text = "自主:%s" % ("开" if sq.auto else "关")
		(auto_btns[i] as Button).modulate = \
			Color(0.75, 1.15, 0.75) if sq.auto else Color.WHITE
	if selected.is_empty():
		info_label.text = "未选择部队 — 左键点选或框选我方小队"
	else:
		var total = 0
		for sid in selected:
			total += sim.squads[sid].alive
		var first = sim.squads[selected[0]]
		info_label.text = "已选 %d 队 · %d 人 · %s%s" % [selected.size(), total,
			str(names.get(first.formation, first.formation)),
			" · 编组移动" if group_mode else ""]
	minimap.selected = selected
	minimap.queue_redraw()
	_refresh_info_panel()

func _build_info_panel() -> void:
	info_panel = PanelContainer.new()
	info_panel.mouse_filter = Control.MOUSE_FILTER_PASS
	info_panel.add_theme_stylebox_override("panel", _panel_style())
	info_panel.position = Vector2(14, 150)
	info_panel.custom_minimum_size = Vector2(360, 0)
	info_panel.visible = false
	add_child(info_panel)
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	info_panel.add_child(vb)
	info_title = _label("", 20, GOLD)
	vb.add_child(info_title)
	info_body = _label("", 16)
	vb.add_child(info_body)
	info_auto_btn = _btn("自主战斗: 关", 272)
	info_auto_btn.pressed.connect(func() -> void:
		if inspected_id >= 0:
			auto_toggled.emit(inspected_id))
	vb.add_child(info_auto_btn)
	var close_btn = _btn("关闭", 272)
	close_btn.pressed.connect(func() -> void:
		inspected_id = -1
		info_panel.visible = false
		inspect_closed.emit())
	vb.add_child(close_btn)

func show_inspect(squad_id: int) -> void:
	inspected_id = squad_id
	info_panel.visible = squad_id >= 0

func _refresh_info_panel() -> void:
	if inspected_id < 0 or inspected_id >= sim.squads.size():
		info_panel.visible = false
		return
	var sq = sim.squads[inspected_id]
	var status = sim.squad_status(sq)
	if sq.under_fire_timer > 0.0 and status in ["待机", "坚守", "行军"]:
		status += "(受远程攻击)"
	info_title.text = "%s%s" % [sq.name, " [自主]" if sq.auto else ""]
	var mode_line = ""
	if sq.faction == 0:
		mode_line = "\n指挥 %s" % ("自主战斗(手动接管中)" if sq.auto and sq.auto_paused
			else ("自主战斗" if sq.auto else "手动指挥"))
	# P0.5 panel: role line, real speeds, attack-angle readout
	var angle_line = ""
	if sq.faction == 1 and not last_selected.is_empty():
		var atk = sim.squads[last_selected[0]]
		angle_line = "\n我方攻击角度：%s（侧背伤害与士气惩罚更高）" % \
			EOKBattleSim.attack_angle_label(atk, sq)
	info_body.text = ("%s\n状态 %s%s\n人数 %d/%d · 兵力 %d%%\n士气 %s · 疲劳 %s\n速度 行军%.1f 奔跑%.1f m/s\n指令 %s%s%s") % [
		EOKBattleSim.role_text(sq), status,
		" 林中隐蔽" if sq.hidden else "", sq.alive, sq.full,
		int(sim.squad_hp_fraction(sq) * 100.0), sim.morale_state(sq),
		sim.fatigue_tier(sq), float(sq.t.get("walk", 0.0)),
		float(sq.t.get("run", 0.0)) + (0.6 if sq.faction == 1 and sq.mounted else 0.0),
		sim.squad_order_text(sq), mode_line, angle_line]
	info_auto_btn.visible = sq.faction == 0
	info_auto_btn.text = "自主战斗: %s" % ("开(点按关闭)" if sq.auto else "关(点按开启)")
	info_auto_btn.modulate = Color(0.75, 1.15, 0.75) if sq.auto else Color.WHITE
