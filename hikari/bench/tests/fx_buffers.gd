extends Node3D
# Hikari FX buffers check. A fixed scene (sky, sun with shadows, boxes, a box that moves every frame, a transparent
# sphere and a character whose arm swings) is rendered in each mode below; the image of each mode is saved to
# /tmp/fx_<TAG>_<mode>.png.
#  off       no effect buffers: the plain single Mobile pass.
#  force     all buffers built (rendering/hikari/effects/force_buffers), nothing drawn from them: must look like off.
#  depth, normals, roughness, hiz, velocity     rendering/hikari/effects/debug_view.
#  motion    the viewport's motion vector debug view, with the buffers forced.
#  msaa_*    the same with MSAA 4x.
# Run: godot --path hikari/bench res://tests/fx_buffers.tscn  (TAG env picks the file name)

const MODES := ["off", "force", "depth", "normals", "roughness", "hiz", "velocity", "motion", "msaa_off", "msaa_force", "msaa_normals", "msaa_velocity", "msaa_motion"]
const FRAMES_PER_MODE := 6

var frame := 0
var mode_index := -1
var mover: MeshInstance3D
var skeleton: Skeleton3D
var arm_bone := -1


func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = ProceduralSkyMaterial.new()
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var cam := Camera3D.new()
	cam.position = Vector3(0, 2.2, 6.5)
	add_child(cam)
	cam.look_at(Vector3(0, 1.0, 0))

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.shadow_enabled = true
	add_child(sun)

	var ground := MeshInstance3D.new()
	ground.mesh = PlaneMesh.new()
	(ground.mesh as PlaneMesh).size = Vector2(40, 40)
	var ground_mat := StandardMaterial3D.new()
	ground_mat.roughness = 0.3
	ground.material_override = ground_mat
	add_child(ground)

	for i in 6:
		var b := MeshInstance3D.new()
		b.mesh = BoxMesh.new()
		b.position = Vector3(i * 1.6 - 4.0, 0.5, -3.0)
		var m := StandardMaterial3D.new()
		m.roughness = float(i) / 5.0
		b.material_override = m
		add_child(b)

	mover = MeshInstance3D.new()
	mover.mesh = BoxMesh.new()
	mover.position = Vector3(2.4, 0.5, 0.5)
	add_child(mover)

	var glass := MeshInstance3D.new()
	glass.mesh = SphereMesh.new()
	glass.position = Vector3(-2.2, 0.8, 0.8)
	var glass_mat := StandardMaterial3D.new()
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_mat.albedo_color = Color(0.3, 0.6, 1.0, 0.4)
	glass.material_override = glass_mat
	add_child(glass)

	if OS.get_environment("FX_EXTRA") == "1":
		_add_extra_cases()

	var character: Node3D = (load("res://models/avatar_d.glb") as PackedScene).instantiate()
	if OS.get_environment("NO_RIG") != "1":
		character.add_child(HikariToonRig.new())
	add_child(character)
	var skeletons := character.find_children("*", "Skeleton3D", true, false)
	if not skeletons.is_empty():
		skeleton = skeletons[0]
		arm_bone = skeleton.find_bone("J_Bip_L_UpperArm")


func _set_mode(mode: String) -> void:
	var msaa := mode.begins_with("msaa_")
	var m := mode.trim_prefix("msaa_")
	get_viewport().msaa_3d = Viewport.MSAA_4X if msaa else Viewport.MSAA_DISABLED
	ProjectSettings.set_setting("rendering/hikari/effects/force_buffers", m == "force" or m == "motion")
	var views := {"depth": 1, "normals": 2, "roughness": 3, "hiz": 4, "velocity": 5}
	ProjectSettings.set_setting("rendering/hikari/effects/debug_view", views.get(m, 0))
	ProjectSettings.set_setting("rendering/hikari/effects/debug_hiz_level", 1)
	get_viewport().debug_draw = Viewport.DEBUG_DRAW_MOTION_VECTORS if m == "motion" else Viewport.DEBUG_DRAW_DISABLED


func _process(_delta: float) -> void:
	# Deterministic motion: the same pose for the same frame of each mode.
	var t := float(frame % 6)
	mover.position.x = 2.4 + t * 0.05
	if skeleton and arm_bone >= 0:
		skeleton.set_bone_pose_rotation(arm_bone, Quaternion(Vector3(0, 0, 1), -1.2 + t * 0.1))

	if frame % FRAMES_PER_MODE == 0:
		if mode_index >= 0:
			var img := get_viewport().get_texture().get_image()
			img.save_png("/tmp/fx_%s_%s.png" % [OS.get_environment("TAG"), MODES[mode_index]])
		mode_index += 1
		if mode_index >= MODES.size():
			get_tree().quit()
			return
		_set_mode(MODES[mode_index])
	frame += 1


# FX_EXTRA=1: a transparent sphere whose shader reads the screen and depth textures (the copies made between the
# opaque and the transparent pass), and a second 3D viewport of the same world shown in a corner.
func _add_extra_cases() -> void:
	var glass := MeshInstance3D.new()
	glass.mesh = SphereMesh.new()
	glass.position = Vector3(0.2, 0.9, 1.6)
	glass.scale = Vector3.ONE * 0.6
	var shader := Shader.new()
	shader.code = """shader_type spatial;
render_mode unshaded, cull_back;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
void fragment() {
	float d = texture(depth_tex, SCREEN_UV).r;
	vec3 behind = textureLod(screen_tex, SCREEN_UV + NORMAL.xy * 0.03, 0.0).rgb;
	ALBEDO = behind * vec3(0.7, 1.0, 0.8) + vec3(d * 40.0, 0.0, 0.0);
	ALPHA = 0.8;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	glass.material_override = mat
	add_child(glass)

	var svc := SubViewportContainer.new()
	svc.position = Vector2(8, 8)
	svc.size = Vector2(240, 135)
	svc.stretch = true
	var sv := SubViewport.new()
	sv.size = Vector2i(240, 135)
	sv.world_3d = get_viewport().world_3d
	var cam2 := Camera3D.new()
	cam2.position = Vector3(5, 3, 5)
	sv.add_child(cam2)
	svc.add_child(sv)
	add_child(svc)
	cam2.look_at(Vector3(0, 1, 0))
