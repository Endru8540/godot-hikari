// Hikari clouds: painted 2.5D clouds on a curved layer over the world, the way anime open worlds draw them (flat
// layers of cumulus and cirrus, lit like a painting: white tops toward the sun, cool blue-grey bellies, a bright
// silver lining when the sun is behind them). Two to four reads of one tileable texture (hikari_clouds.png) per pixel.
// Included by hikari_sky.gdshader; any shader that wants the same clouds (water reflections) can include it too.

uniform sampler2D cloud_noise : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.5;
uniform float cloud_softness : hint_range(0.01, 0.5) = 0.07;
uniform float cloud_scale = 0.11; // Texture repeats per cloud-layer height of distance: smaller = bigger clouds.
uniform vec2 cloud_wind = vec2(0.0022, 0.0008); // Drift (texture units per second).
uniform float cloud_detail : hint_range(0.0, 1.0) = 0.5; // Small puffs eating into the edges.
uniform vec3 cloud_shade_color : source_color = vec3(0.86, 0.9, 1.0); // Belly colour (times the sky light).
uniform float cloud_brightness : hint_range(0.0, 4.0) = 1.0;
uniform float cloud_cel : hint_range(0.0, 1.0) = 0.55; // 0: soft gradient, 1: hard painted light/shade border.
uniform float cirrus_amount : hint_range(0.0, 1.0) = 0.18;
uniform int cloud_debug = 0;
uniform float cloud_horizon_curve : hint_range(0.01, 0.5) = 0.12; // Bends the layer down at the horizon.

// Premultiplied cloud colour and coverage for a view direction (world space, y up).
// sun_color: light reaching the clouds (sunset-red included). sky_light: the sky's ambient colour (zenith).
vec4 hikari_clouds(vec3 dir, vec3 sun_dir, vec3 sun_color, vec3 sky_light, float time) {
	if (dir.y <= 0.0) {
		return vec4(0.0);
	}
	// Distance to a curved layer: near the zenith the clouds are close and big, toward the horizon they shrink and
	// flatten (that perspective is most of what makes a painted sky feel deep).
	float t = 1.0 / (dir.y + cloud_horizon_curve);
	vec2 p = dir.xz * t;
	vec2 uv = p * cloud_scale + time * cloud_wind;
	float weather = texture(cloud_noise, uv * 0.15 + vec2(0.31, 0.17)).a;
	float base = texture(cloud_noise, uv).r;
	// Fine puffs only where they can show (they are lost in the distance).
	float far = smoothstep(0.3, 0.06, dir.y);
	float puffs = mix(texture(cloud_noise, uv * 3.3 + vec2(0.5)).g, 0.55, far);
	float coverage = clamp(cloud_coverage + (weather - 0.5) * 0.35, 0.0, 1.0);
	float edge = 1.0 - coverage;
	float shape = base - cloud_detail * 0.2 * (1.0 - puffs);
	float density = smoothstep(edge, edge + cloud_softness * (1.0 + far * 2.0), shape);
	if (density <= 0.0 && cirrus_amount <= 0.0) {
		return vec4(0.0);
	}

	// Painted light, from two neighbours of this point on the layer:
	// - toward the sun: more cloud there means this side faces away from the sun;
	// - toward the viewer: cloud getting thicker away from us means we look at the cloud's near side, its belly
	//   (low on screen near the horizon, the whole base overhead), which stays in cool shade.
	vec2 sun_flat = sun_dir.xz / max(length(sun_dir.xz), 1e-3);
	vec2 radial = p / max(length(p), 1e-3);
	float toward_sun = texture(cloud_noise, uv + sun_flat * 0.05).r;
	float beyond = texture(cloud_noise, uv + radial * 0.04).r;
	// Depth into the cloud (0 at its edge), relative to how far the noise can rise above the coverage threshold.
	float core = clamp((base - edge) / max(1.0 - edge, 0.05) * 2.2, 0.0, 1.0);
	float sun_gradient = (toward_sun - base) * 9.0;
	float shadowed = clamp(sun_gradient, 0.0, 1.0);
	float belly = clamp((beyond - base) * 9.0, 0.0, 1.0) * (1.0 - dir.y * 0.5);
	float light = 0.95 - core * 0.55 - shadowed * 0.45 - belly * 0.45 + clamp(-sun_gradient, 0.0, 1.0) * 0.1 - dir.y * 0.1;
	light = mix(clamp(light, 0.0, 1.0), smoothstep(0.42, 0.58, light), cloud_cel);
	// Silver lining: thin edges glow when looking toward the sun.
	float lining = (1.0 - core) * pow(max(dot(dir, sun_dir), 0.0), 5.0) * 2.0;

	vec3 shade = cloud_shade_color * sky_light + sun_color * 0.2;
	vec3 lit = sun_color + sky_light * 0.3;
	vec3 color = (mix(shade, lit, light) + sun_color * lining) * cloud_brightness;
	if (cloud_debug == 1) {
		return vec4(vec3(light, density, 0.0), 1.0);
	}

	// High thin wisps behind the cumulus.
	float cir = smoothstep(0.6, 0.92, texture(cloud_noise, p * cloud_scale * 0.6 + time * cloud_wind * 1.6 + vec2(0.7, 0.2)).b);
	cir *= cirrus_amount * smoothstep(0.03, 0.25, dir.y);
	vec3 cir_color = (sun_color * 0.8 + sky_light * 0.5) * cloud_brightness;
	vec4 result = vec4(color * density + cir_color * cir * (1.0 - density), density + cir * (1.0 - density));
	// Fade into the horizon haze.
	return result * smoothstep(0.0, 0.06, dir.y);
}
