shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

varying vec2 v_uv;
varying vec4 v_color;

void vertex() {
	v_uv = UV;
	v_color = COLOR;
}

void fragment() {
	float d = length(v_uv - vec2(0.5)) * 2.0;
	float a = smoothstep(1.0, 0.35, d) * v_color.a;
	ALBEDO = v_color.rgb;
	ALPHA = a;
}
