shader_type spatial;
render_mode unshaded, cull_disabled;  // P0.4 banner must read at a glance

// Squad banner. INSTANCE_CUSTOM: x=faction, y=unit type, z=morale state.
//  type: 0 sword 1 spear 2 archer 3 crossbow 4 light cav 5 heavy cav
//  morale: 0 steady (gold trim) 1 wavering (amber) 2 routed (red, flashing)
varying vec4 v_color;
varying float v_wave;
varying float v_faction;
varying float v_type;
varying float v_morale;
varying float v_hl;  // P0.8.3 0 none, 1 selected gold, 2 target red

void vertex() {
	v_color = COLOR;
	v_faction = INSTANCE_CUSTOM.x;
	v_type = INSTANCE_CUSTOM.y;
	v_morale = INSTANCE_CUSTOM.z;
	v_hl = INSTANCE_CUSTOM.w;
	float wave = sin(TIME * 5.0 + UV.x * 7.0 + float(INSTANCE_ID) * 1.7) * 0.10 * UV.x;
	VERTEX.z += wave;
	v_wave = 0.85 + wave * 1.6;
}

// P0.6 approved game-icons.net emblems (CC BY 3.0, Lorc/Delapouite),
// white atlas tinted per faction: gold on Roman vexillum, bone on orc cloth.
// cells: 0 sword03 1 spear01 2 bow01 3 horse01 4 heavy03 5 wolf01 6 siege-tower 7 catapult
uniform sampler2D icon_atlas : filter_linear_mipmap, repeat_disable;

float icon(vec2 uv, float type) {
	float idx = 0.0;
	if (type < 0.5) idx = 0.0;
	else if (type < 1.5) idx = 1.0;
	else if (type < 3.5) idx = 2.0;
	else if (type < 4.5) idx = v_faction > 0.5 ? 5.0 : 3.0;
	else if (type < 5.5) idx = 4.0;
	else if (type < 6.5) idx = 6.0;
	else idx = 7.0;
	// emblem rect centred on the cloth (human vexillum is squarer)
	vec2 lo = v_faction < 0.5 ? vec2(0.20, 0.10) : vec2(0.26, 0.08);
	vec2 hi = v_faction < 0.5 ? vec2(0.80, 0.78) : vec2(0.74, 0.80);
	vec2 local = (uv - lo) / (hi - lo);
	if (local.x < 0.0 || local.x > 1.0 || local.y < 0.0 || local.y > 1.0) return 0.0;
	return texture(icon_atlas, vec2((idx + local.x) / 8.0, local.y)).a;
}

void fragment() {
	vec3 trim = vec3(0.72, 0.60, 0.32);
	if (v_morale > 1.5 && v_morale < 2.5) {
		trim = vec3(0.85, 0.16, 0.10) * (0.72 + 0.28 * sin(TIME * 9.0));
	} else if (v_morale > 2.5) {
		trim = vec3(0.92, 0.42, 0.10);  // in combat: orange
	} else if (v_morale > 0.5) {
		trim = vec3(0.88, 0.55, 0.14);  // wavering: amber
	}
	vec3 col = v_color.rgb * v_wave;
	if (v_faction < 0.5) {
		// P0.6 Roman vexillum: square cloth hung from a crossbar,
		// steel-blue field, gold border, fringe along the bottom edge.
		if (UV.y > 0.90 && fract(UV.x * 14.0) > 0.55) discard;
		float border = step(UV.x, 0.055) + step(0.945, UV.x)
			+ step(UV.y, 0.055) + step(0.845, UV.y) * step(UV.y, 0.90);
		col = mix(col, vec3(0.80, 0.64, 0.30), clamp(border, 0.0, 1.0));
		col = mix(col, vec3(0.88, 0.76, 0.46), icon(UV, v_type) * 0.95);
		if (UV.y > 0.90) col = mix(col, trim, 0.85);  // fringe carries status
	} else {
		// orc torn dark-red banner, bone-white emblem
		float tear = 0.80 + 0.20 * sin(UV.x * 23.0) * sin(UV.x * 7.0 + 1.3);
		if (UV.y > tear) discard;
		if (UV.x > 0.88 + 0.12 * sin(UV.y * 19.0)) discard;
		col = mix(col, vec3(0.78, 0.72, 0.55), icon(UV, v_type) * 0.92);
		if (UV.y < 0.13) col = mix(col, trim, 0.9);
	}
	// P0.8.3 highlighted banner: wide glowing border + brighter cloth
	if (v_hl > 0.5) {
		vec3 hl_col = v_hl < 1.5 ? vec3(1.0, 0.82, 0.28) : vec3(0.98, 0.26, 0.16);
		float pulse = 0.85 + 0.30 * (0.5 + 0.5 * sin(TIME * 6.0));
		float edge = step(UV.x, 0.085) + step(0.915, UV.x)
			+ step(UV.y, 0.085) + step(0.915, UV.y);
		col = col * 1.16;
		col = mix(col, hl_col * pulse * 1.35, clamp(edge, 0.0, 1.0));
	}
	ALBEDO = col;
	ROUGHNESS = 1.0;
}
