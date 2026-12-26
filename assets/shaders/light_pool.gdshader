shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

// Warm pool of sunlight where a Tyndall beam lands. Mesh conforms to
// terrain height; UV is the ellipse footprint, alpha falls off radially
// with a broken, dusty edge (noise from UV) so it never reads as a decal disc.
varying vec2 v_uv;
varying vec4 v_color;

void vertex() {
	v_uv = UV;
	v_color = COLOR;
}

void fragment() {
	vec2 p = (v_uv - vec2(0.5)) * 2.0;
	float d = length(p);
	float breakup = 0.75 + 0.25 * sin(v_uv.x * 37.0 + sin(v_uv.y * 29.0) * 3.0)
		* sin(v_uv.y * 41.0 + sin(v_uv.x * 23.0) * 3.0);
	float a = smoothstep(1.0, 0.15, d) * breakup * v_color.a;
	ALBEDO = v_color.rgb;
	ALPHA = a;
}
