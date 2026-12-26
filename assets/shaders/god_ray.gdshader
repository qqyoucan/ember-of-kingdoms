shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

// Fake-volumetric Tyndall beam: crossed soft quads aligned with the sun
// direction in world space (built in battlefield_renderer). Not true
// volumetrics: alpha is a soft cross-section falloff, faded at both ends
// and when the quad is edge-on to the camera, so no hard plastic edges.
// UV.x = across beam, UV.y = along beam (0 at sky end, 1 at ground end).
// COLOR.rgb = beam tint, COLOR.a = per-beam intensity.
varying vec2 v_uv;
varying vec4 v_color;
varying vec3 v_normal_vs;

void vertex() {
	v_uv = UV;
	v_color = COLOR;
	v_normal_vs = NORMAL;  // view-space quad normal
}

void fragment() {
	float across = pow(sin(PI * clamp(v_uv.x, 0.0, 1.0)), 2.2);
	float along = smoothstep(0.0, 0.35, v_uv.y) * smoothstep(1.0, 0.72, v_uv.y);
	// brighter toward the sky end, dissolving into the ash haze at ground
	along *= mix(1.15, 0.55, v_uv.y);
	// fade edge-on quads so the cross never reads as a hard slab/line
	float facing = abs(dot(normalize(v_normal_vs), normalize(VIEW)));
	float view_fade = smoothstep(0.05, 0.55, facing);
	float a = across * along * view_fade * v_color.a;
	ALBEDO = v_color.rgb;
	ALPHA = a;
}
