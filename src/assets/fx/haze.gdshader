// The haze round a player: a subtle heat shimmer, like air over hot metal. Fine
// waves rise through it and bend what is behind them (the floor, walls,
// players; bullets draw on top): calm on the player, strongest just round
// them, gone at its edge. HazeComponent sets `strength` (0..1) per player: a
// weak haze has only a few waves, a strong one all of them.
// Drawn on the haze's Ring sprite (player.tscn): the sprite's size is the
// haze's size; its texture only shows with `art_alpha` above 0 (a real asset).
shader_type canvas_item;
// Unshaded: what it shows is already lit (fog of war); lighting it again
// would darken the walls under it.
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear;
instance uniform float strength : hint_range(0.0, 1.0) = 0.0;
// How far the picture behind bends at full strength, in screen pixels.
uniform float bend_px : hint_range(0.0, 10.0) = 2.5;
// How many waves across the haze at full strength, and how fast they rise.
uniform float waves : hint_range(2.0, 40.0) = 14.0;
// The share of the waves a barely-there haze still has.
uniform float fewest_waves : hint_range(0.0, 1.0) = 0.12;
// How hard a weak haze's waves bend, against a full one's (1).
uniform float weak_bend : hint_range(0.0, 1.0) = 0.6;
uniform float rise_speed : hint_range(0.0, 20.0) = 7.0;
// A faint light on the wave crests, so it shows on a flat floor (0 = none).
uniform float shine : hint_range(0.0, 0.2) = 0.03;
// The sprite's own texture on top (0 = only the shimmer).
uniform float art_alpha : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r = length(c);
	if (r > 1.0 || strength <= 0.001) {
		discard;
	}
	// Calm on the player, strongest just round them, gone at the edge.
	float falloff = smoothstep(0.08, 0.3, r) * (1.0 - smoothstep(0.4, 1.0, r));
	float t = TIME * rise_speed;
	vec2 p = UV * waves * 6.2832;
	// Rising waves (screen up), each line wavering sideways a little.
	float drift = sin(p.x * 0.31 + t * 0.23) * 1.7 + sin(p.x * 0.13 - t * 0.11) * 2.3;
	float phase = p.y + t + drift;
	float rise = sin(phase);
	// Each wave has its own threshold: it shows once the haze is stronger, so a
	// weak haze has a few waves and a strong one all of them.
	float wave = floor(phase / 6.2832);
	float threshold = fract(sin(wave * 12.9898) * 43758.5453);
	float shown = smoothstep(threshold - 0.08, threshold + 0.08, mix(fewest_waves, 1.0, strength));
	float amount = falloff * shown * mix(weak_bend, 1.0, strength);
	float sway = sin(p.y * 0.7 + t * 0.8 + p.x * 0.5);
	vec2 bend = vec2(rise * 0.8 + sway * 0.4, sway * 0.5) * bend_px * amount;
	vec4 behind = textureLod(screen_tex, SCREEN_UV + bend * SCREEN_PIXEL_SIZE, 0.0);
	behind.rgb *= 1.0 + rise * shine * amount;
	vec4 art = texture(TEXTURE, UV);
	COLOR = vec4(mix(behind.rgb, art.rgb, art.a * art_alpha * strength), 1.0);
}
