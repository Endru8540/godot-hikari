class_name BenchCameraRig
extends Node3D
## Third-person camera of the bench world, from the "Azure Meadow" project (CameraRig): orbits the player with
## smoothing and a little inertia after a swipe, follows with a soft lag (less vertically, so steps and jumps do not
## shake it), pulls in when something is between it and the player, dips on hard landings and widens the view when
## sprinting. It never goes under the ground.

const DISTANCE := 4.4
const MIN_DISTANCE := 0.9
const HEIGHT := 1.35
const PITCH_MIN := -62.0
const PITCH_MAX := 40.0
const ROTATION_SMOOTHING := 22.0
const INERTIA_DAMPING := 7.0
const FOLLOW_LAG := 12.0
const FOLLOW_LAG_VERTICAL := 6.0
const COLLISION_RETURN_SPEED := 3.5
const FOV := 62.0
const FOV_SPRINT_KICK := 7.0
const ZOOM_MIN := 1.6
const ZOOM_MAX := 9.0
const AUTO_FOLLOW_DELAY := 1.0 # Seconds after the last camera touch before the camera helps by itself.
const AUTO_FOLLOW_RATE := 1.1 # How fast it swings behind a character running across the view.

var target: BenchPlayer
var world: HikariWorld
var camera: Camera3D
## Distance behind the player (metres); a setting.
var distance := DISTANCE
var yaw := 0.0
var pitch := -12.0
var yaw_target := 0.0
var pitch_target := -12.0

var _spring: SpringArm3D
var _ang_vel := Vector2.ZERO
var _pivot := Vector3.ZERO
var _dist := DISTANCE
var _fov := FOV
var _dip := 0.0
var _since_look := 10.0
var _zoom := DISTANCE # Distance easing toward the setting (pinch and wheel glide instead of jumping).


func _ready() -> void:
	top_level = true
	_spring = SpringArm3D.new()
	var probe := SphereShape3D.new()
	probe.radius = 0.3
	_spring.shape = probe
	_spring.collision_mask = 1
	_spring.margin = 0.05
	add_child(_spring)
	if camera == null:
		camera = Camera3D.new()
		add_child(camera)
	camera.top_level = true
	if target:
		_spring.add_excluded_object(target.get_rid())
		target.landed.connect(func(impact: float) -> void: _dip = clampf(impact / 14.0, 0.0, 1.0) * 0.12)
	if world:
		world.origin_shifted.connect(_on_origin_shifted)
	snap()


func get_move_yaw() -> float:
	return deg_to_rad(yaw_target)


## Behind the player at once (after a teleport).
func snap() -> void:
	if target:
		_pivot = target.global_position + Vector3(0, HEIGHT, 0)
		yaw_target = rad_to_deg(target._facing) # The avatar faces -Z; the camera sits on its +Z side, behind it.
	yaw = yaw_target
	pitch = pitch_target
	_dist = distance
	_zoom = distance


func _on_origin_shifted(p_offset: Vector3) -> void:
	_pivot -= p_offset
	camera.global_position -= p_offset


func _process(delta: float) -> void:
	if target == null:
		return
	var zoom := BenchInput.consume_zoom()
	if zoom != 1.0:
		distance = clampf(distance * zoom, ZOOM_MIN, ZOOM_MAX)
	var look := BenchInput.consume_look()
	_since_look = 0.0 if (look != Vector2.ZERO or BenchInput.look_touching) else _since_look + delta
	if look != Vector2.ZERO:
		yaw_target -= look.x
		pitch_target -= look.y
		_ang_vel = _ang_vel.lerp(look / maxf(delta, 0.0001), 0.5)
	elif not BenchInput.look_touching:
		# A swipe keeps turning the camera a little after the finger leaves.
		yaw_target -= _ang_vel.x * delta
		pitch_target -= _ang_vel.y * delta
		_ang_vel *= exp(-INERTIA_DAMPING * delta)
	else:
		_ang_vel = Vector2.ZERO
	if BenchInput.bot:
		# The bot does not steer the camera: it swings in behind the runner.
		var behind := rad_to_deg(target._facing)
		yaw_target = yaw + wrapf(behind - yaw, -180.0, 180.0) * (1.0 - exp(-2.0 * delta))
	elif _since_look > AUTO_FOLLOW_DELAY and target.horizontal_speed > 1.0:
		# Running across the view: the camera slowly swings behind (the sideways part of the run turns it, running
		# toward the camera does not spin it around).
		var behind := rad_to_deg(target._facing)
		var diff := wrapf(behind - yaw_target, -180.0, 180.0)
		var side := absf(sin(deg_to_rad(diff)))
		var easing := clampf((_since_look - AUTO_FOLLOW_DELAY) * 2.0, 0.0, 1.0)
		yaw_target += diff * side * easing * (1.0 - exp(-AUTO_FOLLOW_RATE * delta)) * clampf(target.horizontal_speed / 4.0, 0.0, 1.0)
	pitch_target = clampf(pitch_target, PITCH_MIN, PITCH_MAX)
	var k := 1.0 - exp(-ROTATION_SMOOTHING * delta)
	yaw = lerpf(yaw, yaw_target, k)
	pitch = lerpf(pitch, pitch_target, k)

	var tp := target.get_global_transform_interpolated().origin + Vector3(0, HEIGHT, 0)
	var kxz := 1.0 - exp(-FOLLOW_LAG * delta)
	var ky := 1.0 - exp(-FOLLOW_LAG_VERTICAL * delta)
	_pivot.x = lerpf(_pivot.x, tp.x, kxz)
	_pivot.z = lerpf(_pivot.z, tp.z, kxz)
	_pivot.y = lerpf(_pivot.y, tp.y, ky)
	if _pivot.distance_to(tp) > 6.0:
		_pivot = tp
	_dip = lerpf(_dip, 0.0, 1.0 - exp(-6.0 * delta))

	var basis := Basis.from_euler(Vector3(deg_to_rad(pitch), deg_to_rad(yaw), 0.0))
	global_position = _pivot
	_spring.global_transform = Transform3D(basis, _pivot)
	_zoom = lerpf(_zoom, distance, 1.0 - exp(-10.0 * delta))
	_spring.spring_length = _zoom
	var want := clampf(_spring.get_hit_length(), MIN_DISTANCE, _zoom)
	_dist = want if want < _dist else move_toward(_dist, want, COLLISION_RETURN_SPEED * delta)
	var cam_pos := _pivot + basis * Vector3(0, 0, _dist) - Vector3(0, _dip, 0)
	if world:
		cam_pos.y = maxf(cam_pos.y, world.height_at_global(cam_pos) + 0.35)
	camera.global_transform = Transform3D(basis, cam_pos)
	var sprint_k := clampf((target.horizontal_speed - BenchPlayer.RUN_SPEED) / (BenchPlayer.SPRINT_SPEED - BenchPlayer.RUN_SPEED), 0.0, 1.0)
	_fov = lerpf(_fov, FOV + FOV_SPRINT_KICK * sprint_k, 1.0 - exp(-5.0 * delta))
	camera.fov = _fov
