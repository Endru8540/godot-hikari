// Hikari sky: a physically based atmosphere (Rayleigh and Mie scattering, ozone absorption, after Hillaire 2020 and
// Bruneton) lit by the first directional light, with a light anime grade (a little more saturation and a cleaner
// blue). The scattering is integrated only for the reflection cubemap (when the sun moves); the screen reads that
// cubemap and adds the sun disk. (It used to integrate it again every frame at quarter resolution: 1-1.7 ms on a
// phone for the same picture.) Sunsets and dawns come out of the physics.
// On screen it also paints the anime parts of the sky: drifting 2.5D clouds (hikari_clouds.gdshaderinc) and layered
// far mountain ranges fading into the horizon haze. They are left out of the reflection cubemap (it would have to
// be redrawn as the clouds drift), and the drift reads the global uniform hikari_sky_time (TIME would also redraw the
// cubemap every frame); HikariAtmosphere advances it.
shader_type sky;

#include "hikari_clouds.gdshaderinc"

global uniform float hikari_sky_time;

uniform float sun_intensity : hint_range(0.0, 100.0) = 20.0; // Sky brightness per unit of sun energy.
uniform float rayleigh_scale : hint_range(0.0, 4.0) = 1.0; // More: bluer, denser sky.
uniform float mie_scale : hint_range(0.0, 10.0) = 0.75; // More: hazier, whiter near the horizon and the sun.
uniform float mie_g : hint_range(0.0, 0.99) = 0.8; // Size of the halo around the sun.
uniform float ozone_scale : hint_range(0.0, 4.0) = 1.8; // Deeper blue at the zenith and purple dusk.
uniform float saturation : hint_range(0.0, 2.0) = 1.15; // Anime grade.
uniform float sun_disk_size : hint_range(0.0, 0.1) = 0.012; // Radians (the real sun is 0.0047).
uniform float sun_disk_strength : hint_range(0.0, 200.0) = 24.0;
uniform vec3 ground_color : source_color = vec3(0.32, 0.34, 0.33);
uniform float viewer_height = 100.0; // Meters above the ground.
// Set by HikariAtmosphere: the sun above the atmosphere (white, unattenuated) and its direction, so the scene light
// can carry the reddened sunset color while the sky does its own reddening, and the sky keeps glowing after sunset
// when the scene light is off.
uniform bool use_custom_sun = false;
uniform vec3 custom_sun_direction = vec3(0.0, 1.0, 0.0);
uniform vec3 custom_sun_radiance = vec3(1.0);

group_uniforms painted;
// Painted anime sky (the model of the big anime open worlds): four colours, overhead and at the horizon, toward and away
// from the sun, blended by height profiles, plus the sun's glow and disk. HikariAtmosphere keys them by the hour
// (HikariSkyKeys). Off: the physical atmosphere above.
uniform bool painted_sky = true;
uniform vec3 up_sun_color = vec3(0.034, 0.26, 0.75); // Overhead, toward the sun.
uniform vec3 up_sky_color = vec3(0.034, 0.26, 0.75); // Overhead, away from the sun.
uniform vec3 down_sun_color = vec3(0.24, 0.61, 1.0); // At the horizon, toward the sun.
uniform vec3 down_sky_color = vec3(0.24, 0.61, 1.0); // At the horizon, away from the sun.
uniform float sun_gather = 0.3; // How tightly the "toward the sun" colours gather around it.
uniform float horizon_range = 0.45; // Height (0 horizon, 1 zenith) up to which the horizon colours reach.
uniform vec3 sun_glow_color = vec3(1.0, 0.85, 0.6);
uniform float sun_glow_intensity = 1.0;
uniform float sun_glow_range = 0.5; // Height the glow around the sun reaches.
uniform float sun_disk_power = 1000.0;
uniform vec3 sun_disk_color = vec3(1.0, 0.8, 0.6);
uniform float sun_disk_intensity = 1.0;
uniform vec3 painted_sun_light = vec3(1.0); // Light of the sun on clouds and far mountains.
uniform float painted_exposure = 1.0;

group_uniforms night;
uniform float night_amount : hint_range(0.0, 1.0) = 0.0; // Set by HikariAtmosphere.
uniform vec3 moon_direction = vec3(0.0, 1.0, 0.0);
uniform vec3 night_zenith : source_color = vec3(0.012, 0.03, 0.1);
uniform vec3 night_horizon : source_color = vec3(0.05, 0.085, 0.17);
uniform vec3 moon_color : source_color = vec3(0.75, 0.82, 1.0);
uniform float star_density : hint_range(0.0, 1.0) = 0.35;
group_uniforms clouds_light;
uniform bool clouds_enabled = true;
uniform float cloud_sun_scale : hint_range(0.0, 8.0) = 1.15; // Brightness of sunlit cloud tops (sun energy 1).
group_uniforms mountains;
uniform bool mountains_enabled = true;
uniform vec3 mountain_albedo : source_color = vec3(0.2, 0.34, 0.3);
uniform float mountain_height : hint_range(0.0, 0.3) = 0.1; // Tallest peaks of the nearest range (sine of elevation).
uniform float mountain_haze : hint_range(0.0, 1.0) = 0.22; // Air in front of the nearest range; further ones get more.
uniform float mountain_seed = 0.0; // Shifts the ranges around the horizon.
group_uniforms;

const float PLANET_RADIUS = 6360e3;
const float ATMOSPHERE_RADIUS = 6460e3;
const vec3 RAYLEIGH_BETA = vec3(5.802e-6, 13.558e-6, 33.1e-6);
const float RAYLEIGH_HEIGHT = 8000.0;
const float MIE_BETA = 3.996e-6;
const float MIE_EXTINCTION = 4.44e-6;
const float MIE_HEIGHT = 1200.0;
const vec3 OZONE_BETA = vec3(0.650e-6, 1.881e-6, 0.085e-6);
const int VIEW_STEPS = 20;
const int LIGHT_STEPS = 4;

// Distances along the ray to the sphere of radius r (centered at the origin); x > y when missed.

vec2 ray_sphere(vec3 origin, vec3 dir, float r) {
	float b = dot(origin, dir);
	float c = dot(origin, origin) - r * r;
	float d = b * b - c;
	if (d < 0.0) {
		return vec2(1e20, -1e20);
	}
	d = sqrt(d);
	return vec2(-b - d, -b + d);
}

// True when the ray meets the sphere in front of its origin (a miss must not count: the sun just above the horizon).
bool hits_sphere_ahead(vec3 origin, vec3 dir, float r) {
	vec2 t = ray_sphere(origin, dir, r);
	return t.x <= t.y && t.x > 0.0;
}

// Extinction densities at a height: Rayleigh, Mie, ozone (a tent around 25 km).
vec3 densities(float height) {
	return vec3(exp(-height / RAYLEIGH_HEIGHT), exp(-height / MIE_HEIGHT), max(0.0, 1.0 - abs(height - 25000.0) / 15000.0));
}

vec3 extinction(vec3 optical) {
	return optical.x * RAYLEIGH_BETA * rayleigh_scale + optical.y * MIE_EXTINCTION * mie_scale + optical.z * OZONE_BETA * ozone_scale;
}

vec3 atmosphere(vec3 dir, vec3 sun_dir, vec3 sun_radiance) {
	vec3 origin = vec3(0.0, PLANET_RADIUS + viewer_height, 0.0);
	vec2 top = ray_sphere(origin, dir, ATMOSPHERE_RADIUS);
	vec2 ground = ray_sphere(origin, dir, PLANET_RADIUS);
	float end = top.y;
	bool hits_ground = false;
	if (hits_ground) {
		end = ground.x;
	}
	vec3 optical = vec3(0.0);
	vec3 rayleigh = vec3(0.0);
	vec3 mie = vec3(0.0);
	float previous_t = 0.0;
	for (int i = 0; i < VIEW_STEPS; i++) {
		// Steps grow with distance: the dense air near the viewer is sampled finely (horizontal rays cross ~1000 km).
		float t1 = end * pow((float(i) + 1.0) / float(VIEW_STEPS), 2.0);
		float step_len = t1 - previous_t;
		vec3 p = origin + dir * (previous_t + step_len * 0.5);
		previous_t = t1;
		float height = length(p) - PLANET_RADIUS;
		vec3 dens = densities(height) * step_len;
		optical += dens;
		// Light reaching this point from the sun (nothing if the planet is in the way).
		if (hits_sphere_ahead(p, sun_dir, PLANET_RADIUS)) {
			continue;
		}
		float light_len = ray_sphere(p, sun_dir, ATMOSPHERE_RADIUS).y / float(LIGHT_STEPS);
		vec3 light_optical = vec3(0.0);
		for (int j = 0; j < LIGHT_STEPS; j++) {
			vec3 q = p + sun_dir * (light_len * (float(j) + 0.5));
			light_optical += densities(length(q) - PLANET_RADIUS) * light_len;
		}
		vec3 attenuation = exp(-extinction(optical + light_optical));
		rayleigh += dens.x * attenuation;
		mie += dens.y * attenuation;
	}
	float mu = dot(dir, sun_dir);
	float rayleigh_phase = 3.0 / (16.0 * PI) * (1.0 + mu * mu);
	float g = mie_g;
	float mie_phase = 3.0 / (8.0 * PI) * ((1.0 - g * g) * (1.0 + mu * mu)) / ((2.0 + g * g) * pow(1.0 + g * g - 2.0 * g * mu, 1.5));
	vec3 color = sun_radiance * (rayleigh * RAYLEIGH_BETA * rayleigh_scale * rayleigh_phase + mie * MIE_BETA * mie_scale * mie_phase);
	if (hits_ground) {
		// Ground lit by the sun through the atmosphere, seen through the air in between.
		vec3 ground_point = origin + dir * end;
		float sun_up = max(dot(normalize(ground_point), sun_dir), 0.0);
		color += ground_color * sun_radiance * sun_up / PI * exp(-extinction(optical)) * 0.6;
	}
	return color;
}

vec3 grade(vec3 c) {
	float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
	return max(mix(vec3(luma), c, saturation), vec3(0.0));
}

// The painted sky for a direction (and the sun glow around the sun, without the disk).
vec3 painted_sky_color(vec3 dir, vec3 sun_dir) {
	float v_dot_sun = dot(sun_dir, dir);
	float sun01 = clamp(v_dot_sun * 0.5 + 0.5, 0.0, 1.0);
	float height = 1.0 - acos(clamp(dir.y, -1.0, 1.0)) / (PI * 0.5); // 1 up, 0 horizon, -1 down.
	// Height profiles: the horizon colours fade out toward the zenith; the glow stays low and tight.
	float horizon = 1.0 - smoothstep(0.0, 0.72, abs(height) / max(horizon_range, 1e-4));
	float glow = 0.66 * exp(-12.5 * abs(height) / max(sun_glow_range, 1e-4));
	float toward = max(0.0, mix(1.0, v_dot_sun, sun_gather));
	toward = toward * toward * toward;
	vec3 color = mix(mix(up_sky_color, up_sun_color, toward), mix(down_sky_color, down_sun_color, toward), horizon);
	// The glow follows the sun around the sky; with the sun high it lights the whole horizon band.
	float sun_high = smoothstep(0.0, 1.0, clamp((abs(sun_dir.y) - 0.2) * 10.0 / 3.0, 0.0, 1.0));
	float near_sun = smoothstep(0.0, 1.0, (sun01 - 1.0) / 0.7 + 1.0);
	color += glow * sun_glow_color * sun_glow_intensity * mix(near_sun, 1.0, sun_high);
	return color * painted_exposure;
}

vec3 painted_sun_disk(vec3 dir, vec3 sun_dir) {
	float v_dot_sun = dot(sun_dir, dir);
	float sun01 = clamp(v_dot_sun * 0.5 + 0.5, 0.0, 1.0);
	float sharp = abs(dir.y) * sun_disk_power;
	float disk = dot(min(vec3(1.0), pow(vec3(sun01), sharp * vec3(1.0, 0.1, 0.01))), vec3(1.0, 0.12, 0.03));
	return disk * sun_disk_intensity * sun_disk_color * smoothstep(0.0, 1.0, v_dot_sun) * painted_exposure;
}

// One range: the height of its ridge line around the horizon (0-1), smooth part only (for the light) or with the
// small crags. az in turns; tiles at 1.
float ridge_smooth(float az, float layer) {
	float v = mountain_seed + layer * 0.29;
	float envelope = texture(cloud_noise, vec2(az * 2.0, v + 0.6)).a;
	float peaks = 1.0 - abs(texture(cloud_noise, vec2(az * (3.0 + layer), v)).r * 2.0 - 1.0);
	float hills = texture(cloud_noise, vec2(az * 9.0, v + 0.41)).r;
	return envelope * 0.55 + peaks * peaks * 0.3 + hills * 0.15;
}

float ridge_line(float az, float layer) {
	float v = mountain_seed + layer * 0.29;
	float crags = 1.0 - abs(texture(cloud_noise, vec2(az * 47.0, v + 0.13)).r * 2.0 - 1.0);
	return ridge_smooth(az, layer) + crags * 0.01;
}

// Three ranges, far to near; each fades into the horizon haze, the further the more, and mist pools at their feet.
// Lit from the sun by the slope of the ridge (sunward slopes bright, the sides facing away in cool shade); the tallest
// range.
vec3 far_mountains(vec3 dir, vec3 color, vec3 sun_dir, vec3 sun_light, vec3 sky_light) {
	float az = atan(dir.x, dir.z) / TAU;
	// Air in front of far land is blue (aerial perspective), even when the horizon glows gold at sunset.
	vec3 horizon = textureLod(RADIANCE, normalize(vec3(dir.x, 0.02, dir.z)), 1.0).rgb * 2.0;
	vec3 air = mix(horizon, textureLod(RADIANCE, normalize(vec3(dir.x, 0.25, dir.z)), 2.0).rgb * 2.0, 0.55);
	vec3 radial = normalize(vec3(dir.x, 0.0, dir.z));
	vec3 tangent = vec3(radial.z, 0.0, -radial.x);
	for (int i = 2; i >= 0; i--) {
		float layer = float(i);
		float scale = mountain_height * (layer == 2.0 ? 1.15 : 1.0 - layer * 0.2);
		float h = ridge_line(az, layer);
		float top = (h - 0.25) * scale * 1.5;
		if (dir.y > top) {
			continue;
		}
		float e = 0.004;
		float slope = (ridge_smooth(az + e, layer) - ridge_smooth(az - e, layer)) * scale * 1.5 / (2.0 * e * TAU);
		vec3 normal = normalize(-radial * 0.6 + tangent * clamp(-slope * 3.0, -2.5, 2.5) + vec3(0.0, 0.7, 0.0));
		float lit = smoothstep(-0.05, 0.3, dot(normal, sun_dir));
		float below_top = (top - dir.y) / max(scale, 1e-3);
		vec3 surface = mountain_albedo * (sun_light * lit * 0.6 + sky_light * 0.75);
		// Haze: more for further ranges, and mist thickening toward each range's feet.
		float haze = mountain_haze + layer * 0.2;
		// Mist by elevation (the same for every column, so it lies flat in the valleys between the peaks).
		haze = mix(haze, 1.0, smoothstep(scale * 0.35, -0.005, dir.y) * 0.8);
		color = mix(surface, mix(air, horizon, smoothstep(0.02, -0.01, dir.y)), clamp(haze, 0.0, 0.97));
	}
	return color;
}

void sky() {
	bool has_sun = use_custom_sun || LIGHT0_ENABLED;
	vec3 sun_dir = use_custom_sun ? normalize(custom_sun_direction) : (LIGHT0_ENABLED ? normalize(LIGHT0_DIRECTION) : vec3(0.0, 1.0, 0.0));
	vec3 sun_top = use_custom_sun ? custom_sun_radiance : (LIGHT0_ENABLED ? LIGHT0_COLOR * LIGHT0_ENERGY : vec3(0.0));
	vec3 sun_radiance = sun_top * sun_intensity;
	if (AT_CUBEMAP_PASS) {
		// Below the horizon the world's terrain is drawn; where it is not, continue the horizon (darkening into the
		// ground color) rather than showing the far ground through kilometers of air.
		vec3 dir = EYEDIR;
		float below = smoothstep(0.0, -0.25, dir.y);
		dir.y = max(dir.y, 0.003);
		dir = normalize(dir);
		if (painted_sky) {
			// Painted sky; below the horizon a darker continuation of the horizon (the ground's bounce).
			vec3 sky_color = painted_sky_color(dir, sun_dir);
			COLOR = mix(sky_color, sky_color * vec3(0.45, 0.5, 0.42), below);
			COLOR += moon_color * 0.06 * pow(max(dot(dir, normalize(moon_direction)), 0.0), 8.0) * night_amount;
		} else {
			vec3 sky_color = atmosphere(dir, sun_dir, sun_radiance);
			vec3 ground_lit = ground_color * sun_radiance * max(sun_dir.y, 0.0) * 0.004 + sky_color * 0.25;
			vec3 night_sky = mix(night_horizon, night_zenith, sqrt(clamp(dir.y, 0.0, 1.0)));
			night_sky += moon_color * 0.06 * pow(max(dot(dir, normalize(moon_direction)), 0.0), 8.0); // Glow around the moon.
			COLOR = grade(mix(sky_color, ground_lit, below)) + mix(night_sky, night_horizon * 0.4, below) * night_amount;
		}
	} else {
		// The mobile renderer keeps the reflection cubemap at half luminance (10-bit range); undo that here.
		COLOR = textureLod(RADIANCE, EYEDIR, 0.0).rgb * 2.0;
		vec3 air_sun = exp(-extinction(densities(viewer_height) * vec3(RAYLEIGH_HEIGHT, MIE_HEIGHT, 0.0) / max(sun_dir.y + 0.05, 0.05)));
		if (painted_sky) {
			if (EYEDIR.y > -0.02) {
				COLOR += painted_sun_disk(EYEDIR, sun_dir);
			}
		} else if (has_sun) {
			// Sun disk with a soft edge, dimmed by the air in front of it (reddens at sunset with the sky).
			float angle = acos(clamp(dot(EYEDIR, sun_dir), -1.0, 1.0));
			float disk = 1.0 - smoothstep(sun_disk_size * 0.7, sun_disk_size, angle);
			vec3 origin = vec3(0.0, PLANET_RADIUS + viewer_height, 0.0);
			if (hits_sphere_ahead(origin, EYEDIR, PLANET_RADIUS)) {
				disk = 0.0;
			}
			vec3 air = exp(-extinction(densities(viewer_height) * vec3(RAYLEIGH_HEIGHT, MIE_HEIGHT, 0.0) / max(EYEDIR.y + 0.05, 0.05)));
			COLOR += disk * sun_top * sun_disk_strength * air;
		}
		if (night_amount > 0.0 && EYEDIR.y > 0.0) {
			// Stars: one per cell of a grid on the sky, at a random spot, twinkling a little.
			vec3 d = EYEDIR;
			vec2 sky_uv = d.xz / (d.y + 1.0) * 90.0;
			vec2 cell = floor(sky_uv);
			vec3 h = fract(sin(vec3(dot(cell, vec2(127.1, 311.7)), dot(cell, vec2(269.5, 183.3)), dot(cell, vec2(419.2, 371.9)))) * 43758.5453);
			float star = step(1.0 - star_density * 0.25, h.z) * smoothstep(0.12, 0.0, length(fract(sky_uv) - h.xy));
			star *= 0.6 + 0.4 * sin(hikari_sky_time * (1.0 + h.x * 3.0) + h.y * 6.28);
			COLOR += vec3(0.8, 0.88, 1.0) * star * 2.0 * night_amount * smoothstep(0.0, 0.25, d.y);
			// The moon: a soft disk with a faint halo.
			float m = dot(EYEDIR, normalize(moon_direction));
			COLOR += moon_color * (smoothstep(0.99955, 0.9997, m) * 3.0 + pow(max(m, 0.0), 300.0) * 0.25) * night_amount;
		}
		// Sky light from above (blurred cubemap): the shade colour of clouds and mountains.
		vec3 sky_light = textureLod(RADIANCE, vec3(0.0, 1.0, 0.0), 4.0).rgb * 2.0;
		vec3 sun_light = sun_top * air_sun * cloud_sun_scale * smoothstep(-0.08, 0.05, sun_dir.y);
		if (painted_sky) {
			sun_light = painted_sun_light;
		}
		if (night_amount > 0.0 && sun_dir.y < 0.0) {
			// At night the moon lights the clouds and the mountains.
			sun_dir = normalize(moon_direction);
			sun_light = moon_color * 0.12 * night_amount;
		}
		if (clouds_enabled) {
			vec4 clouds = hikari_clouds(EYEDIR, sun_dir, sun_light, sky_light, hikari_sky_time);
			COLOR = COLOR * (1.0 - clouds.a) + clouds.rgb;
		}
		if (sprite_count > 0) {
			vec4 sprites = hikari_sprite_clouds(EYEDIR, sun_dir, hikari_sky_time);
			COLOR = COLOR * (1.0 - sprites.a) + sprites.rgb;
		}
		if (mountains_enabled && EYEDIR.y < mountain_height * 1.2) {
			COLOR = far_mountains(EYEDIR, COLOR, sun_dir, sun_light, sky_light);
		}
	}
}
