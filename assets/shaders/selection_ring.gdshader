shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

// P0.6.1 selection marker (Hao's pick): four corner brackets + one thin
// border hugging the formation's occupied rectangle. Interior fully
// transparent — no ground tint, no box over the terrain.
// INSTANCE_CUSTOM.xy = footprint size in metres; .z = zoom scale so the
// brackets stay readable when the camera pulls back.
varying vec2 v_uv;
varying vec4 v_color;
varying vec2 v_size;
varying float v_zoom;

void vertex() {
	v_uv = UV;
	v_color = COLOR;
	v_size = max(INSTANCE_CUSTOM.xy, vec2(0.5));
	v_zoom = clamp(INSTANCE_CUSTOM.z, 0.55, 2.4);
}

void fragment() {
	// metres from this fragment to the nearest edge on each axis
	vec2 edge = min(v_uv, 1.0 - v_uv) * v_size;
	float d = min(edge.x, edge.y);
	// thin border line, faint: just enough to read the footprint extent
	float border = smoothstep(0.085 * v_zoom, 0.045 * v_zoom, d) * 0.42;
	// corner brackets: L-shaped arms along both edges from each corner,
	// thicker and brighter than the border so the eye lands on the corners
	float arm = clamp(min(v_size.x, v_size.y) * 0.34, 1.1, 3.4) * v_zoom;
	float thick = 0.21 * v_zoom;
	float in_x = smoothstep(thick, thick * 0.55, edge.x)
		* smoothstep(arm, arm * 0.72, edge.y);
	float in_y = smoothstep(thick, thick * 0.55, edge.y)
		* smoothstep(arm, arm * 0.72, edge.x);
	float corner = max(in_x, in_y) * 0.98;
	ALBEDO = v_color.rgb;
	ALPHA = max(border, corner) * v_color.a;
}
