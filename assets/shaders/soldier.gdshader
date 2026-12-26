shader_type spatial;
render_mode unshaded, depth_draw_opaque, cull_disabled, skip_vertex_transform, fog_disabled, shadows_disabled;

// Cylindrical billboard pixel soldier from an atlas.
// INSTANCE_CUSTOM.x = frame index, INSTANCE_CUSTOM.y = height in metres.
uniform sampler2D atlas : filter_nearest_mipmap, repeat_disable;
uniform vec2 grid = vec2(48.0, 72.0);
// Direction sunlight travels (NW side-above -> SE); matches SUN_DIR in
// battlefield_renderer.gd so sprite side-light agrees with scene shadows.
uniform vec3 sun_dir = vec3(0.52, -0.68, 0.44);

varying vec2 atlas_uv;
varying float v_side;
varying float v_frame;
varying float v_alpha;
varying float v_hl;  // P0.8.3 outline: 0 none, 1 selected gold, 2 target red

void vertex() {
	float frame = INSTANCE_CUSTOM.x;
	float h = INSTANCE_CUSTOM.y;
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 to_cam = CAMERA_POSITION_WORLD - center;
	to_cam.y = 0.0;
	to_cam = normalize(to_cam);
	vec3 right = vec3(-to_cam.z, 0.0, to_cam.x);
	float w = h * 0.75;
	vec3 world = center + right * (VERTEX.x * w) + vec3(0.0, (VERTEX.y + 0.5) * h - 0.04, 0.0);
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	float col = mod(frame, grid.x);
	float row = floor(frame / grid.x);
	atlas_uv = (vec2(col, row) + UV) / grid;
	// NOTE: must use UV, not VERTEX.y (already view-space here: large negative
	// below screen centre would multiply soldiers to black, positive above
	// would blow them out white).
	// Side-light: which sprite edge faces the sun, from billboard right vs
	// sun azimuth. Rotating the camera moves the lit edge correctly.
	vec2 sun_xz = normalize(sun_dir.xz);
	v_side = dot(right.xz, sun_xz);
	v_frame = frame;
	v_alpha = INSTANCE_CUSTOM.z;
	v_hl = INSTANCE_CUSTOM.w;
}

void fragment() {
	vec4 tex = texture(atlas, atlas_uv);
	// Far away, mip averaging crushes sprite colour (player backs go black,
	// enemy fronts blow out). Blend toward the faction colour as the sprite
	// minifies so distant squads read as blue / rust blocks; near = untouched.
	float texels_per_px = fwidth(atlas_uv.x) * 1152.0;
	float far_t = smoothstep(1.15, 2.1, texels_per_px) * 0.75;
	vec3 faction = v_frame < 1728.0 ? vec3(0.36, 0.50, 0.72) : vec3(0.30, 0.17, 0.13);  // bright steel blue vs dark charcoal-rust orcs
	// high-contrast side light: sun edge bright, far edge deep but not black,
	// plus a top-light falloff down the body
	float side_grad = 1.0 + v_side * (UV.x - 0.5) * 0.62;
	float top_grad = 0.88 + 0.24 * (1.0 - UV.y);
	vec3 base = tex.rgb;
	if (v_frame >= 1728.0) {
		// P0.5 orc dark filter (Hao: no green, hard to tell apart):
		// grey-green skin/armour/mounts -> charcoal, dark brown, black
		// iron; rust-red cloth and bone-white trim survive as accents.
		float lum = dot(base, vec3(0.299, 0.587, 0.114));
		vec3 charcoal = vec3(lum * 0.52, lum * 0.46, lum * 0.44);
		vec3 darkened = base * vec3(0.58, 0.44, 0.40);
		base = mix(charcoal, darkened, 0.45);
		base = mix(base, vec3(0.34, 0.15, 0.11), 0.22);  // warm dark-red lift off black sand
		if (tex.r > tex.g * 1.28) {
			base = tex.rgb * vec3(0.72, 0.42, 0.38);  // dark rust red
		}
		if (lum > 0.62) {
			base = tex.rgb * vec3(0.88, 0.84, 0.76);  // bone stays pale
		}
	}
	ALBEDO = mix(base, faction, far_t) * side_grad * top_grad * 1.14;
	ALPHA = tex.a * v_alpha;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	// P0.8.3 selection outline: transparent pixels within ~2.6 screen px
	// of the sprite silhouette take the highlight colour; body pixels
	// near the edge get a rim lift. Width shrinks when far so a selected
	// squad does not fuse into one gold blob.
	if (v_hl > 0.5) {
		vec3 hl_col = v_hl < 1.5 ? vec3(1.0, 0.80, 0.25) : vec3(0.98, 0.24, 0.15);
		float width_px = mix(2.0, 1.15, far_t);
		vec2 off = vec2(fwidth(UV.x), fwidth(UV.y)) * width_px / grid;
		float na = 0.0;
		na = max(na, texture(atlas, atlas_uv + vec2(off.x, 0.0)).a);
		na = max(na, texture(atlas, atlas_uv - vec2(off.x, 0.0)).a);
		na = max(na, texture(atlas, atlas_uv + vec2(0.0, off.y)).a);
		na = max(na, texture(atlas, atlas_uv - vec2(0.0, off.y)).a);
		na = max(na, texture(atlas, atlas_uv + off).a);
		na = max(na, texture(atlas, atlas_uv - off).a);
		na = max(na, texture(atlas, atlas_uv + vec2(off.x, -off.y)).a);
		na = max(na, texture(atlas, atlas_uv + vec2(-off.x, off.y)).a);
		float pulse = 0.88 + 0.12 * sin(TIME * 6.0);
		if (tex.a < 0.5) {
			ALBEDO = hl_col * pulse * 1.12;
			ALPHA = step(0.32, na) * v_alpha;
		} else {
			float rim = 1.0 - na;
			ALBEDO = mix(ALBEDO, hl_col * pulse, 0.05 + 0.20 * rim);
		}
	}
}
