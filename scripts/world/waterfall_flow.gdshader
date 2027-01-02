shader_type canvas_item;
render_mode blend_mix;

// UV follows the authored waterfall sprite, including instance rotation.
// Streaks and expanding foam highlights are local; the rock never moves.
void fragment() {
	vec2 uv = UV;
	vec4 ink = texture(TEXTURE, uv);
	float luma = dot(ink.rgb, vec3(0.299, 0.587, 0.114));
	float cool = smoothstep(0.018, 0.14, max(ink.g, ink.b) - ink.r);
	float falls = smoothstep(0.04, 0.14, uv.y) * (1.0 - smoothstep(0.67, 0.76, uv.y));
	falls *= smoothstep(0.20, 0.36, uv.x) * (1.0 - smoothstep(0.65, 0.80, uv.x));
	float center_foam = smoothstep(0.44, 0.77, luma);
	float water = clamp(max(cool, center_foam * falls) * 1.15, 0.0, 1.0);
	float flow = uv.y * 107.0 - TIME * 13.0 + sin(uv.x * 156.0) * 1.8;
	float streak = pow(max(0.0, sin(flow)), 5.0);
	float thread = pow(max(0.0, sin(uv.x * 226.0 + sin(uv.y * 19.0 - TIME * 3.0))), 3.0);
	vec2 shift = vec2(0.003 * sin(uv.y * 27.0 - TIME * 4.0), 0.014 * sin(uv.y * 16.0 - TIME * 6.0));
	vec3 moving = texture(TEXTURE, clamp(uv - shift, vec2(0.0), vec2(1.0))).rgb;
	float waterfall_alpha = falls * water * (0.14 + 0.45 * streak * (0.5 + 0.5 * thread));
	vec2 pool_uv = (uv - vec2(0.51, 0.79)) * vec2(1.3, 2.2);
	float pool_r = length(pool_uv);
	float pool = smoothstep(0.59, 0.70, uv.y) * (1.0 - smoothstep(0.35, 0.5, pool_r)) * water;
	float ripple = pow(max(0.0, sin(pool_r * 145.0 - TIME * 6.0 + sin(uv.x * 48.0) * 0.8)), 8.0);
	float pool_alpha = pool * (0.04 + 0.25 * ripple);
	vec3 water_color = mix(moving, vec3(0.86, 0.97, 1.0), 0.30 + 0.45 * max(streak * falls, ripple * pool));
	COLOR = vec4(water_color, ink.a * max(waterfall_alpha, pool_alpha));
}
