// =============================================================================
//  Stylized Rock — triplanar-камень (любой меш, любой масштаб/поворот).
//  * тайлящаяся стилизованная текстура + карта нормалей (world-space triplanar);
//  * плоские цветовые пятна (постеризованный мировой шум);
//  * мох/трава на верхних гранях по world-normal с рваным краем;
//  * тёплый свет на гранях, холодные тени, мягкий терминатор.
//  Выборки: albedo 3 + normal 3 + noise 1 = 7.
// =============================================================================
shader_type spatial;
render_mode cull_back, specular_disabled;

// Floating origin (HikariWorld): absolute position of the scene origin, so patterns do not jump when it moves.
global uniform vec3 hikari_world_origin;

group_uniforms textures;
uniform sampler2D stone_albedo : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D stone_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform float tiling : hint_range(0.01, 4.0) = 0.35;        // тайлов на метр
uniform float normal_strength : hint_range(0.0, 2.0) = 0.7;
uniform float blend_sharpness : hint_range(1.0, 16.0) = 4.0;
// The same rock at a second, ~3.7x finer scale on the face's main projection: crisp detail up close without the
// big tiles showing far away (fades out with distance).
uniform float detail_scale : hint_range(1.0, 8.0) = 3.7;
uniform float detail_mix : hint_range(0.0, 1.0) = 0.45;
uniform float detail_distance = 35.0;
// Three similar rocks packed in R, G, B (two normal maps in RG, BA): mixed by world noise. On for the big cliffs only;
// boulders and pebbles show one rock.
uniform bool use_variants = false;
// How much the normal map moves the light/shadow border. Low: the form is lit as one (anime), the map only adds
// painted relief inside the lit and shaded areas (no blue specks where light grazes a face).
uniform float normal_light_influence : hint_range(0.0, 1.0) = 0.25;

group_uniforms colors;
uniform vec3 rock_light : source_color = vec3(0.68, 0.66, 0.61);
uniform vec3 rock_dark : source_color = vec3(0.43, 0.46, 0.52);
uniform vec3 patch_color : source_color = vec3(0.6, 0.6, 0.57);
uniform float patch_scale : hint_range(0.5, 50.0) = 6.0;       // м
uniform float texture_contrast : hint_range(0.0, 3.0) = 1.2;
uniform vec3 crack_color : source_color = vec3(0.30, 0.34, 0.42);   // рисованные трещины
uniform float crack_strength : hint_range(0.0, 1.0) = 0.3;

group_uniforms moss;
uniform vec3 moss_color : source_color = vec3(0.42, 0.66, 0.27);
uniform vec3 moss_light : source_color = vec3(0.62, 0.80, 0.32);
uniform float moss_amount : hint_range(-1.0, 1.0) = 0.32;       // порог по normal.y
uniform float moss_softness : hint_range(0.01, 0.5) = 0.08;
uniform float moss_min_height = -10000.0; // World height (absolute) below which no moss grows: lake and river beds.

group_uniforms lighting;
uniform vec3 light_tint : source_color = vec3(1.0, 0.95, 0.84);
uniform vec3 shadow_tint : source_color = vec3(0.58, 0.66, 0.84);
uniform float shadow_level : hint_range(0.0, 1.0) = 0.5;
uniform float terminator_softness : hint_range(0.01, 1.0) = 0.25;
uniform float rim_strength : hint_range(0.0, 1.0) = 0.12;

group_uniforms ambient_occlusion;
uniform float ao_strength : hint_range(0.0, 1.0) = 0.45;   // затемнение у земли (дешёвый AO)
uniform float ao_height : hint_range(0.05, 3.0) = 0.6;     // в локальных ед. меша

group_uniforms lod;   // поэкземплярный LOD: вне диапазона экземпляр схлопывается в точку
uniform float lod_min_distance : hint_range(0.0, 5000.0) = 0.0;
uniform float lod_max_distance : hint_range(0.0, 100000.0) = 100000.0;
group_uniforms;

group_uniforms cloud_shadows;   // бегущие тени облаков: крупные мягкие пятна (как на референсах)
uniform float cloud_shadow_strength : hint_range(0.0, 1.0) = 0.5;
uniform float cloud_shadow_scale : hint_range(10.0, 2000.0) = 320.0;
uniform float cloud_shadow_coverage : hint_range(0.0, 1.0) = 0.42;
uniform vec2 cloud_shadow_speed = vec2(0.004, 0.0015);
group_uniforms;

varying float v_cloud;
varying vec3 v_world;
varying vec3 v_wnormal;
varying float v_local_y;
varying vec3 v_sdir; // Smooth direction from the rock centre: projection weights that agree across face edges.

float cloud_shadow(vec2 xz) {
	float n = textureLod(noise_map, (xz + hikari_world_origin.xz) / cloud_shadow_scale + TIME * cloud_shadow_speed, 0.0).r;
	return 1.0 - smoothstep(1.0 - cloud_shadow_coverage, 1.0 - cloud_shadow_coverage + 0.1, n) * cloud_shadow_strength;
}

void vertex() {
	float cam_d = distance(MAIN_CAM_INV_VIEW_MATRIX[3].xyz, MODEL_MATRIX[3].xyz);
	VERTEX *= step(lod_min_distance, cam_d) * step(cam_d, lod_max_distance);
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wnormal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_local_y = VERTEX.y;
	v_sdir = (MODEL_MATRIX * vec4(UV.x, UV2.x, UV.y, 0.0)).xyz; // smooth block direction from the mesh
	// Cloud shadow per vertex (soft and large: per-pixel sampling bought nothing but a texture read per pixel).
	v_cloud = cloud_shadow(v_world.xz);
}

void fragment() {
	vec3 n = normalize(v_wnormal);
	// Projection weights from the smooth direction (faces meeting at an edge get the same mix there, so the texture
	// runs on across the edge instead of switching to another projection), sharpened a little by the face normal.
	vec3 wdir = normalize(normalize(v_sdir) * 0.6 + n * 0.4);
	// ...but never a projection the face runs nearly parallel to (that would stretch the texture into streaks).
	vec3 bw = pow(abs(wdir), vec3(blend_sharpness)) * smoothstep(vec3(0.3), vec3(0.6), abs(n)) + 1e-4;
	bw /= (bw.x + bw.y + bw.z);
	vec3 p = (v_world + hikari_world_origin) * tiling;
	// Triplanar with a proper tangent frame per projection (texture right / up -> world, also on the faces that
	// look along -X / -Y / -Z, so bumps are never lit as dents). Godot's UV v runs down the image: v = -up.
	vec3 sg = vec3(wdir.x < 0.0 ? -1.0 : 1.0, wdir.y < 0.0 ? -1.0 : 1.0, wdir.z < 0.0 ? -1.0 : 1.0);
	vec2 uvx = vec2(-sg.x * p.z, -p.y);
	vec2 uvy = vec2(p.x, sg.y * p.z);
	vec2 uvz = vec2(sg.z * p.x, -p.y);
	// stone_albedo packs three similar rocks (R, G, B), stone_normal two normal maps (RG, BA); large world noise picks the mix
	vec3 rwm = texture(noise_map, (v_world.xz + hikari_world_origin.xz) / 70.0 + v_world.y / 140.0 + vec2(0.71, 0.13)).rgb;
	vec3 rw = vec3(1.0, 0.0, 0.0);
	if (use_variants) {
		rw = smoothstep(vec3(0.3), vec3(0.7), rwm) + 0.04;
		rw *= rw;
		rw /= rw.x + rw.y + rw.z;
	}
	float a = dot(texture(stone_albedo, uvx).rgb, rw) * bw.x + dot(texture(stone_albedo, uvy).rgb, rw) * bw.y + dot(texture(stone_albedo, uvz).rgb, rw) * bw.z;
	vec4 sx = texture(stone_normal, uvx);
	vec4 sy = texture(stone_normal, uvy);
	vec4 sz = texture(stone_normal, uvz);
	vec2 nx = mix(sx.rg, sx.ba, rw.y) * 2.0 - 1.0;
	vec2 ny = mix(sy.rg, sy.ba, rw.y) * 2.0 - 1.0;
	vec2 nz = mix(sz.rg, sz.ba, rw.y) * 2.0 - 1.0;
	vec3 tn = (vec3(0.0, 0.0, -sg.x) * nx.x + vec3(0.0, 1.0, 0.0) * nx.y) * bw.x
		+ (vec3(1.0, 0.0, 0.0) * ny.x + vec3(0.0, 0.0, -sg.y) * ny.y) * bw.y
		+ (vec3(sg.z, 0.0, 0.0) * nz.x + vec3(0.0, 1.0, 0.0) * nz.y) * bw.z;
	// detail: the dominant projection only (2 extra fetches)
	float dfade = (1.0 - smoothstep(detail_distance * 0.6, detail_distance, length(v_world - CAMERA_POSITION_WORLD))) * detail_mix;
	if (dfade > 0.0) {
		vec2 duv;
		vec3 dt;
		vec3 db;
		if (bw.x >= bw.y && bw.x >= bw.z) {
			duv = uvx; dt = vec3(0.0, 0.0, -sg.x); db = vec3(0.0, 1.0, 0.0);
		} else if (bw.y >= bw.z) {
			duv = uvy; dt = vec3(1.0, 0.0, 0.0); db = vec3(0.0, 0.0, -sg.y);
		} else {
			duv = uvz; dt = vec3(sg.z, 0.0, 0.0); db = vec3(0.0, 1.0, 0.0);
		}
		duv = duv * detail_scale + vec2(0.37, 0.61);
		float da = dot(texture(stone_albedo, duv).rgb, rw);
		vec4 dns = texture(stone_normal, duv);
		vec2 dn = mix(dns.rg, dns.ba, rw.y) * 2.0 - 1.0;
		a = mix(a, a + (da - 0.5) * 0.9, dfade);
		tn += (dt * dn.x + db * dn.y) * dfade;
	}
	vec3 wn = normalize(n + tn * normal_strength);

	vec4 nzs = texture(noise_map, (v_world.xz + hikari_world_origin.xz) / patch_scale + v_world.y / (patch_scale * 3.0));
	float patches = floor(nzs.g * 3.0) / 2.0;                      // плоские пятна в 2-3 тона
	vec3 col = mix(rock_dark, rock_light, clamp((a - 0.5) * texture_contrast + 0.55, 0.0, 1.0));
	col = mix(col, patch_color, patches * 0.35);
	col = mix(col, crack_color, smoothstep(0.42, 0.28, a) * crack_strength);   // тёмные штрихи трещин

	// мох/трава на верхних гранях
	float up = n.y + (nzs.a - 0.5) * 0.35 + (a - 0.5) * 0.15;
	float moss = smoothstep(1.0 - moss_amount - moss_softness, 1.0 - moss_amount + moss_softness, up);
	moss *= smoothstep(moss_min_height - 0.4, moss_min_height + 0.4, v_world.y + hikari_world_origin.y);
	col = mix(col, mix(moss_color, moss_light, nzs.r), moss);

	col *= 1.0 - ao_strength * (1.0 - smoothstep(0.0, ao_height, v_local_y));
	ALBEDO = col;
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	EMISSION = col * rim * rim_strength;
	ROUGHNESS = 1.0;
}

void light() {
	// Light and shadow from the rock's form (the face normal); the normal map shades the relief within them.
	float ndl_form = dot(normalize((VIEW_MATRIX * vec4(v_wnormal, 0.0)).xyz), LIGHT);
	float ndl_map = dot(NORMAL, LIGHT);
	float ndl = mix(ndl_form, ndl_map, normal_light_influence);
	float lit = smoothstep(0.0, terminator_softness, ndl) * ATTENUATION * v_cloud;
	vec3 tint = mix(shadow_tint, light_tint, lit);
	float relief = clamp(1.0 + (ndl_map - ndl_form) * 0.55, 0.6, 1.3);
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * tint * mix(shadow_level, 1.0, lit) * relief;
}
