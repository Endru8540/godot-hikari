class_name BenchPlayer
extends CharacterBody3D
## The playable character of the bench world: the movement of the "Azure Meadow" project (Player + PlayerFeel:
## analogue walk-run-sprint, quick turns, coyote time, jump buffer, variable jump height, step-up, slope limits)
## with the VRoid avatar and its baked animations (BenchCharacter) instead of the capsule.
##
## Animations follow the real ground speed: idle, walk, jog and sprint cross-fade, each played at the speed that
## matches its stride (no foot sliding); jump start, in the air and landing. It moves on the physics tick; the
## avatar is placed every frame from the interpolated position, so it is smooth at any frame rate.

signal landed(impact: float)
signal jumped

# Movement (metres, seconds).
const WALK_SPEED := 2.0
const RUN_SPEED := 5.2
const SPRINT_SPEED := 7.4
const ACCEL_TIME := 0.32
const DECEL_TIME := 0.22
const TURN_SPEED_DEG := 720.0
const QUICK_TURN_ANGLE := 150.0
const QUICK_TURN_BRAKE := 0.55
const AIR_CONTROL := 0.5
const JUMP_HEIGHT := 1.35
const TIME_TO_APEX := 0.36
const FALL_GRAVITY_MULT := 1.8
const JUMP_CUT_MULT := 2.6
const COYOTE_TIME := 0.12
const JUMP_BUFFER := 0.12
const MAX_FALL_SPEED := 32.0
const STEP_HEIGHT := 0.38
const DEAD_ZONE := 0.12
const RUN_THRESHOLD := 0.55
const LEAN_ACCEL_DEG := 6.0
const LEAN_TURN_DEG := 8.0
# Ground speed of each clip at its normal playback speed (metres per second), for matching strides.
const CLIP_SPEED := {"Walk": 1.3, "Jog_Fwd": 4.4, "Sprint": 6.2}
const BLEND := 0.22

## The camera rig (for the direction of "forward"); the world (ground height where there is no collision yet).
var camera_rig: BenchCameraRig
var world: HikariWorld
var visual: Node3D
var move_amount := 0.0
var horizontal_speed := 0.0
var sprinting := false

var _animation: AnimationPlayer
var _current := ""
var _coyote := 0.0
var _jumping := false
var _was_on_floor := true
var _prev_vy := 0.0
var _facing := 0.0
var _target_facing := 0.0
var _quick_turn_t := 0.0
var _lean := Vector2.ZERO
var _last_hspeed := 0.0
var _accel_est := 0.0
var _turn_rate := 0.0
var _land_t := 0.0
var _jump_start_t := 0.0
var _accel_curve: Curve
var _decel_curve: Curve
var _response_curve: Curve


func _ready() -> void:
	_accel_curve = _curve([Vector2(0, 1.0), Vector2(0.6, 0.85), Vector2(1, 0.45)])
	_decel_curve = _curve([Vector2(0, 0.55), Vector2(0.5, 0.9), Vector2(1, 1.0)])
	_response_curve = _curve([Vector2(0, 0), Vector2(0.5, 0.38), Vector2(1, 1)])
	floor_snap_length = 0.5
	floor_max_angle = deg_to_rad(48.0)
	floor_constant_speed = true
	floor_block_on_wall = true
	floor_stop_on_slope = true
	safe_margin = 0.02
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.3
	capsule.height = 1.5
	shape.shape = capsule
	shape.position.y = 0.75
	add_child(shape)
	visual = BenchCharacter.make()
	visual.top_level = true
	add_child(visual)
	_animation = visual.get_meta("animation_player")
	_play("Idle", 0.0)
	add_to_group("hikari_world_shift")


static func _curve(p_points: Array) -> Curve:
	var c := Curve.new()
	for p: Vector2 in p_points:
		c.add_point(p, 0.0, 0.0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR)
	c.bake()
	return c


static func gravity() -> float:
	return 2.0 * JUMP_HEIGHT / (TIME_TO_APEX * TIME_TO_APEX)


func teleport(p_global: Vector3) -> void:
	global_position = p_global
	velocity = Vector3.ZERO
	reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	var on_floor := is_on_floor()
	var raw := BenchInput.get_move()
	var m := raw.length()
	var response := 0.0
	if m > DEAD_ZONE:
		response = _response_curve.sample_baked(clampf((m - DEAD_ZONE) / (1.0 - DEAD_ZONE), 0.0, 1.0))
	move_amount = response
	var cam_yaw := camera_rig.get_move_yaw() if camera_rig else 0.0
	var dir := Vector3.ZERO
	if response > 0.0:
		dir = Vector3(raw.x, 0.0, raw.y).normalized().rotated(Vector3.UP, cam_yaw)
	sprinting = BenchInput.sprint_active() and response > 0.3
	var speed := WALK_SPEED * clampf(response / RUN_THRESHOLD, 0.0, 1.0) + (RUN_SPEED - WALK_SPEED) * smoothstep(RUN_THRESHOLD, 1.0, response)
	if sprinting:
		speed = SPRINT_SPEED * response
	var target := dir * speed
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	var hs := hv.length()
	# A sharp reversal brakes first, as a person does.
	if on_floor and hs > 1.0 and target.length() > 0.5 and hv.angle_to(target) > deg_to_rad(QUICK_TURN_ANGLE):
		hv *= 1.0 - QUICK_TURN_BRAKE
		_quick_turn_t = 0.18
	var rate: float
	if target.length() > hs:
		rate = RUN_SPEED / ACCEL_TIME * _accel_curve.sample_baked(clampf(hs / maxf(target.length(), 0.01), 0.0, 1.0))
	else:
		rate = RUN_SPEED / DECEL_TIME * _decel_curve.sample_baked(clampf(hs / RUN_SPEED, 0.0, 1.0))
	if not on_floor:
		rate *= AIR_CONTROL
	hv = hv.move_toward(target, rate * delta)

	var g := gravity()
	if velocity.y < 0.0:
		g *= FALL_GRAVITY_MULT
	elif _jumping and not BenchInput.jump_held:
		g *= JUMP_CUT_MULT # Let go early: a lower jump.
	var vy := maxf(velocity.y - g * delta, -MAX_FALL_SPEED)
	_coyote = COYOTE_TIME if on_floor else _coyote - delta
	if BenchInput.jump_buffered(JUMP_BUFFER) and _coyote > 0.0:
		BenchInput.clear_jump()
		vy = 2.0 * JUMP_HEIGHT / TIME_TO_APEX
		_coyote = 0.0
		_jumping = true
		_jump_start_t = 0.25
		jumped.emit()

	velocity = Vector3(hv.x, vy, hv.z)
	if on_floor and hs > 0.1:
		_try_step_up(delta)
	_prev_vy = velocity.y
	move_and_slide()
	# Where the world has no collision yet (just loaded), stand on the ground the source describes.
	if world:
		var ground := world.height_at_global(global_position)
		if global_position.y < ground - 0.05:
			global_position.y = ground
			velocity.y = maxf(velocity.y, 0.0)
	horizontal_speed = Vector2(velocity.x, velocity.z).length()

	var now_floor := is_on_floor()
	if now_floor and not _was_on_floor:
		var impact := -_prev_vy
		_jumping = false
		if impact > 2.0:
			_land_t = 0.18
			landed.emit(impact)
	if now_floor and velocity.y <= 0.0:
		_jumping = false
	_was_on_floor = now_floor
	if hv.length() > 0.3:
		_target_facing = atan2(-hv.x, -hv.z) # The avatar faces -Z.
	_accel_est = lerpf(_accel_est, (horizontal_speed - _last_hspeed) / delta, 0.2)
	_last_hspeed = horizontal_speed


# Small ledges and stones: step up onto them instead of stopping.
func _try_step_up(delta: float) -> void:
	var motion := Vector3(velocity.x, 0.0, velocity.z) * delta
	if motion.length() < 0.001:
		return
	var tr := global_transform
	if not test_move(tr, motion):
		return
	var up := Vector3.UP * STEP_HEIGHT
	if test_move(tr, up):
		return
	var raised := tr.translated(up)
	if test_move(raised, motion):
		return
	var collision := KinematicCollision3D.new()
	if test_move(raised.translated(motion), -up, collision):
		var rise := STEP_HEIGHT - collision.get_travel().length()
		if rise > 0.02 and collision.get_normal().y > 0.7:
			global_position.y += rise + 0.01


func _process(delta: float) -> void:
	var tr := get_global_transform_interpolated()
	_quick_turn_t = maxf(_quick_turn_t - delta, 0.0)
	var turn_speed := deg_to_rad(TURN_SPEED_DEG) * (3.0 if _quick_turn_t > 0.0 else 1.0)
	var diff := wrapf(_target_facing - _facing, -PI, PI)
	var step := clampf(diff, -turn_speed * delta, turn_speed * delta)
	_facing += step
	_turn_rate = lerpf(_turn_rate, step / maxf(delta, 0.0001), 1.0 - exp(-10.0 * delta))
	# A slight lean into acceleration and turns.
	var sp := horizontal_speed / RUN_SPEED
	var lean_target := Vector2(clampf(_accel_est / 20.0, -1.0, 1.0) * deg_to_rad(LEAN_ACCEL_DEG) + sp * deg_to_rad(2.0),
		clampf(_turn_rate / 8.0, -1.0, 1.0) * deg_to_rad(LEAN_TURN_DEG) * clampf(sp, 0.0, 1.0))
	_lean = _lean.lerp(lean_target, 1.0 - exp(-10.0 * delta))
	var basis := Basis(Vector3.UP, _facing) * Basis(Vector3.RIGHT, -_lean.x) * Basis(Vector3.FORWARD, _lean.y)
	visual.global_transform = Transform3D(basis, tr.origin)
	_animate(delta)


func _animate(delta: float) -> void:
	_land_t = maxf(_land_t - delta, 0.0)
	_jump_start_t = maxf(_jump_start_t - delta, 0.0)
	if not is_on_floor() and (_jumping or velocity.y < -3.0):
		_play("Jump_Start" if _jump_start_t > 0.0 else "Jump", 0.12)
		_animation.speed_scale = 1.0
		return
	if _land_t > 0.0 and horizontal_speed < 2.0:
		_play("Jump_Land", 0.08)
		_animation.speed_scale = 1.0
		return
	var s := horizontal_speed
	var clip := "Idle"
	if s > 0.25:
		clip = "Walk" if s < 2.6 else ("Jog_Fwd" if s < 6.2 else "Sprint")
	_play(clip, BLEND)
	# Stride matching: the clip plays as fast as the feet move over the ground.
	_animation.speed_scale = clampf(s / CLIP_SPEED[clip], 0.6, 1.6) if CLIP_SPEED.has(clip) else 1.0


func _play(p_clip: String, p_blend: float) -> void:
	if p_clip == _current:
		return
	_current = p_clip
	_animation.play("ual/" + p_clip, p_blend)
