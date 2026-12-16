// =============================================================================
//  Impostor — дальний LOD деревьев: квад-билборд (поворот к камере вокруг Y),
//  текстура запечена с настоящего меша (game/tools/bake_impostors.gd).
//  Свет: «сферическая» нормаль из UV — тот же аниме-свет, что у крон.
//  Появляется дизерингом после lod_start (стыковка с foliage.lod_end).
// =============================================================================
shader_type spatial;
render_mode cull_disabled, specular_disabled;

group_uniforms texture_group;
uniform sampler2D impostor_texture : source_color, filter_linear_mipmap, repeat_disable;
uniform float alpha_cutoff : hint_range(0.0, 1.0) = 0.5;

group_uniforms lighting;
uniform vec3 shadow_tint : source_color = vec3(0.40, 0.52, 0.80);
uniform float wrap : hint_range(0.0, 1.0) = 0.5;
uniform vec3 subsurface_color : source_color = vec3(1.0, 0.92, 0.45);
uniform float subsurface_strength : hint_range(0.0, 4.0) = 1.0;
uniform float brightness : hint_range(0.0, 2.0) = 1.0;

group_uniforms lod;
uniform float lod_start : hint_range(0.0, 1000.0) = 80.0;
uniform float lod_fade : hint_range(0.1, 50.0) = 10.0;
uniform float max_distance : hint_range(10.0, 5000.0) = 900.0;
group_uniforms;

varying float v_fade;
varying vec3 v_right;
varying vec3 v_to_cam;

float dither(vec2 p) {
	return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float sc = length(MODEL_MATRIX[1].xyz);
	vec3 to_cam = CAMERA_POSITION_WORLD - origin;
	float dist = length(to_cam);
	if (PROJECTION_MATRIX[3][3] != 0.0) {
		// Orthographic (the sun's shadow map): face the light itself, so the tree's shadow is its silhouette.
		to_cam = INV_VIEW_MATRIX[2].xyz;
	}
	to_cam.y = 0.0;
	to_cam = normalize(to_cam + vec3(1e-4, 0.0, 0.0));
	vec3 right = vec3(to_cam.z, 0.0, -to_cam.x);
	float vis = step(lod_start - lod_fade, dist) * step(dist, max_distance);
	vec3 world = origin + (right * VERTEX.x + vec3(0.0, VERTEX.y, 0.0)) * sc * vis;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
	v_fade = smoothstep(lod_start - lod_fade, lod_start, dist);
	v_right = right;
	v_to_cam = to_cam;
}

void fragment() {
	vec4 tex = texture(impostor_texture, UV);
	if (v_fade < dither(FRAGCOORD.xy)) {
		discard;
	}
	ALPHA = tex.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cutoff;
	ALBEDO = tex.rgb * brightness;
	// сферическая нормаль кроны из UV
	vec2 q = vec2(UV.x * 2.0 - 1.0, (0.6 - UV.y) * 1.6);
	vec3 nw = normalize(v_right * q.x + vec3(0.0, q.y, 0.0) + v_to_cam * 0.8);
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	ROUGHNESS = 1.0;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float lit = smoothstep(0.0, 0.5, (ndl + wrap) / (1.0 + wrap)) * ATTENUATION;
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * mix(shadow_tint * 0.45, vec3(1.0), lit);
	float back = pow(clamp(-dot(VIEW, LIGHT), 0.0, 1.0), 4.0);
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * smoothstep(0.35, 0.9, dot(LIGHT_COLOR, vec3(0.2126, 0.7152, 0.0722))) * subsurface_color * back * subsurface_strength * 0.6;
}
