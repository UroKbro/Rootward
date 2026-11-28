// Rootward hybrid renderer: the "old" layer.
// A full-screen quad that casts one ray per (low-res) pixel through the level grid
// with DDA, shades it like an early-90s raycaster, and writes real depth so the
// "new" layer (normal rasterized meshes) is occluded correctly by raycast walls.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_always, shadows_disabled, fog_disabled;

// Level grid: R channel = wall id (0 = empty, 1..255 = wall material).
uniform sampler2D map_tex : filter_nearest, repeat_disable;
uniform ivec2 map_size = ivec2(16, 16);
uniform float cell_size = 3.0;
uniform float wall_height = 3.0;

// Retro look, driven by graphics presets and the era gradient.
uniform vec2 pixel_res = vec2(480.0, 270.0);
uniform float color_levels = 10.0;
uniform float dither_amount = 1.0;
uniform vec3 fog_color : source_color = vec3(0.08, 0.03, 0.13);
uniform float fog_density = 0.035;

// Light spill: modern-layer lights tinting raycast surfaces.
const int MAX_LIGHTS = 32;
uniform int light_count = 0;
uniform vec4 light_pos_range[MAX_LIGHTS]; // xyz = world pos, w = range
uniform vec4 light_color_energy[MAX_LIGHTS]; // rgb = color, a = energy
uniform float spill_strength = 1.0;

const float BAYER[16] = float[16](
	0.0, 8.0, 2.0, 10.0,
	12.0, 4.0, 14.0, 6.0,
	3.0, 11.0, 1.0, 9.0,
	15.0, 7.0, 13.0, 5.0);

void vertex() {
	// Cover the whole screen regardless of the camera.
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

int wall_at(ivec2 c) {
	if (c.x < 0 || c.y < 0 || c.x >= map_size.x || c.y >= map_size.y) {
		return 1;
	}
	return int(texelFetch(map_tex, c, 0).r * 255.0 + 0.5);
}

// Procedural wall materials so M0 needs no art assets. uv in [0,1] across one cell face.
vec3 wall_albedo(int id, vec2 uv, ivec2 cell) {
	float n = hash12(vec2(cell) * 7.13 + floor(uv * 16.0));
	if (id == 2) {
		// Cyan circuit panels with bright seams.
		vec2 g = fract(uv * vec2(2.0, 2.0));
		float seam = step(0.05, g.x) * step(0.05, g.y);
		float rivet = 1.0 - step(0.05, length(g - vec2(0.15, 0.15)));
		vec3 c = mix(vec3(0.07, 0.23, 0.42), vec3(0.10, 0.35, 0.55), n * 0.5);
		return mix(vec3(0.10, 0.83, 1.0), c, seam) + rivet * vec3(1.0, 0.82, 0.25);
	} else if (id == 3) {
		// "Data" wall: lime glyph rows on deep purple, a nod to files.
		vec2 g = floor(uv * vec2(12.0, 18.0));
		float on = step(0.6, hash12(g + vec2(cell) * 3.1));
		float row_gap = step(0.25, fract(uv.y * 18.0));
		vec3 base = vec3(0.16, 0.06, 0.27);
		return mix(base, vec3(0.72, 1.0, 0.24), on * row_gap);
	}
	// Default: hot-pink bricks with violet mortar.
	vec2 b = uv * vec2(4.0, 8.0);
	b.x += step(1.0, mod(floor(b.y), 2.0)) * 0.5;
	vec2 f = fract(b);
	float mortar = step(0.07, f.x) * step(0.12, f.y);
	float pick = hash12(floor(b) + vec2(cell) * 5.0);
	vec3 brick = pick > 0.85 ? vec3(1.0, 0.62, 0.11) : mix(vec3(0.85, 0.15, 0.50), vec3(1.0, 0.18, 0.53), pick);
	return mix(vec3(0.29, 0.11, 0.48), brick, mortar);
}

vec3 floor_albedo(vec2 p) {
	vec2 tile = floor(p / 1.5);
	float checker = mod(tile.x + tile.y, 2.0);
	vec2 f = fract(p / 1.5);
	float grout = step(0.05, f.x) * step(0.05, f.y);
	vec3 c = mix(vec3(0.29, 0.11, 0.48), vec3(0.48, 0.17, 0.75), checker);
	return mix(vec3(0.77, 0.23, 1.0), c, grout);
}

vec3 ceiling_albedo(vec2 p) {
	vec2 f = fract(p / cell_size);
	float beam = 1.0 - step(0.08, f.x) * step(0.08, f.y);
	return mix(vec3(0.08, 0.03, 0.13), vec3(0.07, 0.23, 0.42), beam);
}

vec3 spill(vec3 pos, vec3 nrm) {
	vec3 acc = vec3(0.0);
	for (int i = 0; i < MAX_LIGHTS; i++) {
		if (i >= light_count) {
			break;
		}
		vec3 to_l = light_pos_range[i].xyz - pos;
		float d = length(to_l);
		float range = light_pos_range[i].w;
		if (d < range) {
			float att = floor(pow(1.0 - d / range, 2.0) * 4.0 + 0.5) / 4.0; // stepped bands, retro
			float lambert = max(dot(nrm, to_l / max(d, 1e-4)), 0.0);
			acc += light_color_energy[i].rgb * light_color_energy[i].a * att * lambert;
		}
	}
	return acc * spill_strength;
}

void fragment() {
	// Snap to the low-res retro pixel grid. The modern layer stays at native resolution.
	vec2 px = floor(SCREEN_UV * pixel_res);
	vec2 suv = (px + 0.5) / pixel_res;

#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(suv * 2.0 - 1.0, -1.0);
#else
	vec3 ndc = vec3(suv * 2.0 - 1.0, 1.0);
#endif
	vec4 view_pt = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	vec3 view_dir = normalize(view_pt.xyz / view_pt.w);
	vec3 rd = normalize((INV_VIEW_MATRIX * vec4(view_dir, 0.0)).xyz);
	vec3 ro = CAMERA_POSITION_WORLD;

	// --- DDA through the grid on the XZ plane (grid units = cells) ---
	vec2 p = ro.xz / cell_size;
	vec2 d = rd.xz;
	ivec2 cell = ivec2(floor(p));
	vec2 step_dir = vec2(d.x >= 0.0 ? 1.0 : -1.0, d.y >= 0.0 ? 1.0 : -1.0);
	vec2 delta = vec2(abs(d.x) > 1e-6 ? abs(1.0 / d.x) : 1e30, abs(d.y) > 1e-6 ? abs(1.0 / d.y) : 1e30);
	vec2 side_dist = (step_dir * (vec2(cell) - p) + step_dir * 0.5 + 0.5) * delta;

	float t_wall = 1e30;
	int side = 0;
	int wall_id = 0;
	ivec2 hit_cell = cell;
	for (int i = 0; i < 160; i++) {
		if (side_dist.x < side_dist.y) {
			t_wall = side_dist.x;
			side_dist.x += delta.x;
			cell.x += int(step_dir.x);
			side = 0;
		} else {
			t_wall = side_dist.y;
			side_dist.y += delta.y;
			cell.y += int(step_dir.y);
			side = 1;
		}
		int w = wall_at(cell);
		if (w > 0) {
			wall_id = w;
			hit_cell = cell;
			break;
		}
	}
	float s_wall = t_wall * cell_size; // distance along the 3D ray

	// Floor (y = 0) and ceiling (y = wall_height) planes.
	float s_plane = 1e30;
	bool is_floor = false;
	if (rd.y < -1e-5) {
		s_plane = -ro.y / rd.y;
		is_floor = true;
	} else if (rd.y > 1e-5) {
		s_plane = (wall_height - ro.y) / rd.y;
	}

	vec3 albedo;
	vec3 nrm;
	float s;
	float side_shade = 1.0;
	if (wall_id > 0 && s_wall <= s_plane) {
		s = s_wall;
		vec3 hp = ro + rd * s;
		float u = side == 0 ? hp.z / cell_size : hp.x / cell_size;
		u = fract(u);
		float v = clamp(hp.y / wall_height, 0.0, 1.0);
		albedo = wall_albedo(wall_id, vec2(u, 1.0 - v), hit_cell);
		nrm = side == 0 ? vec3(-step_dir.x, 0.0, 0.0) : vec3(0.0, 0.0, -step_dir.y);
		side_shade = side == 0 ? 1.0 : 0.78; // classic two-tone wall shading
	} else {
		s = s_plane;
		vec3 hp = ro + rd * s;
		albedo = is_floor ? floor_albedo(hp.xz) : ceiling_albedo(hp.xz);
		nrm = is_floor ? vec3(0.0, 1.0, 0.0) : vec3(0.0, -1.0, 0.0);
	}
	vec3 hit = ro + rd * s;

	// Old-school lighting: flat ambient + distance falloff, then modern light spill.
	float dist_shade = clamp(1.3 - s * 0.03, 0.35, 1.0);
	vec3 col = albedo * side_shade * dist_shade;
	col += albedo * spill(hit, nrm);
	col = mix(fog_color, col, exp(-s * fog_density));

	// Palette quantization with ordered dithering on the retro pixel grid.
	ivec2 bp = ivec2(mod(px, 4.0));
	float threshold = (BAYER[bp.y * 4 + bp.x] / 16.0 - 0.5) * dither_amount;
	col = floor(col * color_levels + 0.5 + threshold) / color_levels;

	// Colors above are authored in sRGB-ish space; convert so Godot's output matches.
	ALBEDO = pow(clamp(col, 0.0, 1.0), vec3(2.2));

	// Real depth so rasterized meshes are occluded by raycast walls.
	vec4 clip = PROJECTION_MATRIX * VIEW_MATRIX * vec4(hit, 1.0);
	float z = clip.z / clip.w;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	DEPTH = z * 0.5 + 0.5;
#else
	DEPTH = z;
#endif
}
