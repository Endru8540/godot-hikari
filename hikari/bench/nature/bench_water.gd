class_name BenchWater
extends HikariWater
## The lakes of the bench world: one HikariWater plane at the world's water level that follows the camera (snapped to
## a grid, so its waves never slide), large enough to reach the far edge of the view. Wherever the ground lies below
## the water level it shows water; elsewhere the ground hides it (the shader only costs where water is seen). The look
## is the accepted HikariWater, unchanged.

## The world (floating origin) and what to follow (the current camera when empty).
var world: HikariWorld
var focus: Node3D
var level := 4.0
var snap := 64.0


func _ready() -> void:
	size = Vector2(4096.0, 4096.0)
	super._ready()
	# The plane is big: shading stays per pixel, a few more vertices only keep the view vector accurate.
	var plane := mesh as PlaneMesh
	plane.subdivide_width = 48
	plane.subdivide_depth = 48
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func _process(_delta: float) -> void:
	var target := focus if focus else get_viewport().get_camera_3d()
	if target == null or world == null:
		return
	var a := world.to_absolute(target.global_position)
	var anchor := Vector3(snappedf(a.x, snap), level, snappedf(a.z, snap))
	global_position = world.to_global_position(anchor)
	# Waves in absolute coordinates (wrapped far out of sight, where float precision would start to suffer).
	material.set_shader_parameter("pattern_offset", Vector2(fposmod(world.origin.x, 8192.0), fposmod(world.origin.z, 8192.0)))
