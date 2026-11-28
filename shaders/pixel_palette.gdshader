// Rootward shared pixel filter: the ONE art-style pass.
// Everything 3D (raycast walls and rasterized meshes/sprites) is drawn first, then this
// full-screen pass snaps it to a low-res pixel grid and maps every pixel to the
// "Neon Arcade" palette with ordered dithering. UI is drawn on a layer above, crisp.
shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform vec2 pixel_res = vec2(480.0, 270.0);
uniform vec3 palette[24];
uniform int palette_size = 16;
uniform float dither_amount = 0.07;
uniform float saturation_boost = 1.35;
uniform float flash = 0.0; // pickup / hit flash, 0..1
uniform vec3 flash_color = vec3(1.0, 0.85, 0.25);

const float BAYER[16] = float[16](
	0.0, 8.0, 2.0, 10.0,
	12.0, 4.0, 14.0, 6.0,
	3.0, 11.0, 1.0, 9.0,
	15.0, 7.0, 13.0, 5.0);

void fragment() {
	vec2 px = floor(SCREEN_UV * pixel_res);
	vec2 uv = (px + 0.5) / pixel_res;
	vec3 c = texture(screen_tex, uv).rgb;

	// Push saturation so the palette match lands on the vivid colors.
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(l), c, saturation_boost);
	c = mix(c, flash_color, flash * 0.35);

	ivec2 bp = ivec2(mod(px, 4.0));
	c += (BAYER[bp.y * 4 + bp.x] / 16.0 - 0.5) * dither_amount;

	// Nearest palette color (weighted RGB distance, roughly perceptual).
	vec3 best = palette[0];
	float best_d = 1e9;
	for (int i = 0; i < 24; i++) {
		if (i >= palette_size) {
			break;
		}
		vec3 d = c - palette[i];
		float dist = dot(d * d, vec3(0.30, 0.59, 0.11));
		if (dist < best_d) {
			best_d = dist;
			best = palette[i];
		}
	}
	COLOR = vec4(best, 1.0);
}
