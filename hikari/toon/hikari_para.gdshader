// HikariPara: light wash from the sun's side of the frame, faint cool shade on the far side (anime compositing).
shader_type canvas_item;
render_mode blend_premul_alpha;

uniform vec2 sun_screen = vec2(0.8, 0.0); // Sun position in screen UV (may lie outside 0..1).
uniform float aspect = 1.78;
uniform vec3 wash_color : source_color = vec3(1.0, 0.95, 0.85);
uniform float wash = 0.15;
uniform vec3 shade_color : source_color = vec3(0.55, 0.65, 0.95);
uniform float shade = 0.05;

void fragment() {
	vec2 d = (UV - sun_screen) * vec2(aspect, 1.0);
	float dist = length(d);
	// Wide soft wash from the sun's side, faint cool shade far from it.
	float light = exp(-dist * dist * 0.9) * wash;
	float dark = smoothstep(0.6, 2.2, dist) * shade;
	// Premultiplied blend: result = colour + screen * (1 - alpha), so the wash adds light and the shade tints down.
	COLOR = vec4(wash_color * light + shade_color * dark * 0.25, dark);
}
