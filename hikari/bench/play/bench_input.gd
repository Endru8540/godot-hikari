class_name BenchInput
extends Control
## Player input for the bench world, from the "Azure Meadow" project (InputHub + TouchControls): an on-screen
## joystick that appears where the left thumb lands, camera drag with the right thumb, jump and sprint buttons;
## WASD, Space, Shift and the mouse (click to capture, Esc to release) on a computer. A bot can drive it instead
## (bot_move, bot_sprint, press_jump), so the benchmark walks with the real controller.
##
## The state is static: the player and the camera read it wherever they are.

const COL_BASE := Color(1, 1, 1, 0.16)
const COL_RING := Color(1, 1, 1, 0.55)
const COL_KNOB := Color(1, 1, 1, 0.85)
const COL_GLOW := Color(0.62, 0.86, 1.0)

static var touch_move := Vector2.ZERO
static var look_accum := Vector2.ZERO # Degrees (yaw, pitch) to turn the camera by.
static var look_touching := false
static var sprint_held := false
static var jump_held := false
static var enabled := true
static var bot_move := Vector2.ZERO
static var bot_sprint := false
static var bot := false # The bot drives; the player's own input is ignored.
static var invert_y := false
static var vibration := true
static var sensitivity := 1.0 # Camera turn speed (touch and mouse).
static var _jump_pressed_usec := -1
static var zoom_accum := 1.0 # Camera distance factor to apply (pinch, mouse wheel).
## Interface on top of the play view (exit, settings): touches that land on them are left to them.
static var blockers: Array[Control] = []
const DEAD_ZONE := 0.12 # Of the joystick radius: a resting thumb does not creep.

## Camera turn: degrees per screen height dragged (touch) and per pixel (mouse).
var touch_deg_per_screen := 230.0
var mouse_deg_per_px := 0.12
var joy_radius := 80.0
var buttons := {}
var _roles := {} # Touch index -> "joy", "cam" or a button.
var _cam_fingers := {}
var _joy_active := false
var _joy_base := Vector2.ZERO
var _joy_knob := Vector2.ZERO
var _joy_idle := Vector2.ZERO
var _mouse_captured := false
var _cam_positions := {} # Touch index -> last position (pinch).
var _pinch_spread := 0.0


static func press_jump() -> void:
	jump_held = true
	_jump_pressed_usec = Time.get_ticks_usec()


static func release_jump() -> void:
	jump_held = false


static func jump_buffered(p_seconds: float) -> bool:
	return _jump_pressed_usec >= 0 and (Time.get_ticks_usec() - _jump_pressed_usec) / 1000000.0 <= p_seconds


static func clear_jump() -> void:
	_jump_pressed_usec = -1


## Movement (x right, y back), up to length 1.
static func get_move() -> Vector2:
	if bot:
		return bot_move.limit_length(1.0)
	if not enabled:
		return Vector2.ZERO
	var k := Vector2(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	if k.length_squared() > 0.0:
		return k.limit_length(1.0)
	return touch_move


static func sprint_active() -> bool:
	if bot:
		return bot_sprint
	return enabled and (sprint_held or Input.is_physical_key_pressed(KEY_SHIFT))


static func consume_look() -> Vector2:
	var v := look_accum
	look_accum = Vector2.ZERO
	return v


static func consume_zoom() -> float:
	var z := zoom_accum
	zoom_accum = 1.0
	return z


static func reset() -> void:
	touch_move = Vector2.ZERO
	look_accum = Vector2.ZERO
	look_touching = false
	sprint_held = false
	jump_held = false
	_jump_pressed_usec = -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	for n in ["jump", "sprint"]:
		buttons[n] = {"center": Vector2.ZERO, "radius": 50.0, "down": false}
	get_viewport().size_changed.connect(_layout)
	_layout()


func _exit_tree() -> void:
	if _mouse_captured:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	reset()


func _layout() -> void:
	var vs := get_viewport_rect().size
	var short := minf(vs.x, vs.y)
	joy_radius = short * 0.12
	var br := short * 0.085
	var margin := short * 0.07
	buttons.jump.center = Vector2(vs.x - margin - br, vs.y - margin - br)
	buttons.jump.radius = br
	buttons.sprint.center = buttons.jump.center + Vector2(-br * 2.35, br * 0.35)
	buttons.sprint.radius = br * 0.78
	_joy_idle = Vector2(margin + joy_radius * 1.3, vs.y - margin - joy_radius * 0.9)
	if not _joy_active:
		_joy_base = _joy_idle
		_joy_knob = _joy_idle
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not visible or not enabled or bot:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			if _over_blocker(event.position):
				return # A button of the interface: its press, drag and release are its own.
			_on_press(event.index, event.position)
		elif not _roles.has(event.index):
			return
		else:
			_on_release(event.index)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if not _roles.has(event.index):
			return
		_on_drag(event.index, event.position, event.relative)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		zoom_accum *= 0.9 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 0.9
	elif event is InputEventMouseMotion and _mouse_captured:
		look_accum += event.relative * mouse_deg_per_px * sensitivity * Vector2(1.0, -1.0 if invert_y else 1.0)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and not DisplayServer.is_touchscreen_available() and not _mouse_captured and not _over_blocker(event.position):
		_mouse_captured = true
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and not event.echo:
		if event.physical_keycode == KEY_SPACE:
			if event.pressed:
				press_jump()
			else:
				release_jump()
		elif event.physical_keycode == KEY_ESCAPE and event.pressed and _mouse_captured:
			_mouse_captured = false
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _over_blocker(p_position: Vector2) -> bool:
	for control in blockers:
		if is_instance_valid(control) and control.is_visible_in_tree() and control.get_global_rect().grow(8.0).has_point(p_position):
			return true
	return false


func _on_press(p_index: int, p_position: Vector2) -> void:
	for n: String in buttons:
		var b: Dictionary = buttons[n]
		if p_position.distance_to(b.center) <= b.radius * 1.25:
			_roles[p_index] = n
			b.down = true
			if n == "jump":
				press_jump()
			else:
				sprint_held = true
			if OS.has_feature("mobile") and vibration:
				Input.vibrate_handheld(15)
			queue_redraw()
			return
	if p_position.x < get_viewport_rect().size.x * 0.5 and not _joy_active:
		_roles[p_index] = "joy"
		_joy_active = true
		_joy_base = p_position
		_joy_knob = p_position
	else:
		_roles[p_index] = "cam"
		_cam_fingers[p_index] = true
		_cam_positions[p_index] = p_position
		_pinch_spread = 0.0
		look_touching = true
	queue_redraw()


func _on_drag(p_index: int, p_position: Vector2, p_relative: Vector2) -> void:
	var role: String = _roles.get(p_index, "")
	if role == "joy":
		var d := p_position - _joy_base
		if d.length() > joy_radius * 1.35:
			# The joystick follows a thumb that slides off it.
			_joy_base = p_position - d.normalized() * joy_radius * 1.35
			d = p_position - _joy_base
		_joy_knob = _joy_base + d.limit_length(joy_radius)
		# Dead zone, then the full range: a small push walks, the edge runs.
		var v := (d / joy_radius).limit_length(1.0)
		var amount := clampf((v.length() - DEAD_ZONE) / (1.0 - DEAD_ZONE), 0.0, 1.0)
		touch_move = v.normalized() * amount if v.length() > 0.0 else Vector2.ZERO
		queue_redraw()
	elif role == "cam":
		_cam_positions[p_index] = p_position
		if _cam_fingers.size() >= 2:
			# Two fingers on the camera side: pinch to zoom (no turning meanwhile).
			var fingers := _cam_fingers.keys()
			var a: Vector2 = _cam_positions.get(fingers[0], p_position)
			var b: Vector2 = _cam_positions.get(fingers[1], p_position)
			var spread := a.distance_to(b)
			if _pinch_spread > 0.0 and spread > 1.0:
				zoom_accum *= clampf(_pinch_spread / spread, 0.8, 1.25)
			_pinch_spread = spread
			return
		look_accum += p_relative / get_viewport_rect().size.y * touch_deg_per_screen * sensitivity * Vector2(1.0, -1.0 if invert_y else 1.0)


func _on_release(p_index: int) -> void:
	var role: String = _roles.get(p_index, "")
	_roles.erase(p_index)
	if role == "joy":
		_joy_active = false
		touch_move = Vector2.ZERO
		_joy_base = _joy_idle
		_joy_knob = _joy_idle
	elif role == "cam":
		_cam_fingers.erase(p_index)
		_cam_positions.erase(p_index)
		_pinch_spread = 0.0
		look_touching = not _cam_fingers.is_empty()
	elif buttons.has(role):
		buttons[role].down = false
		if role == "jump":
			release_jump()
		else:
			sprint_held = false
	queue_redraw()


func _draw() -> void:
	if bot or not DisplayServer.is_touchscreen_available() and not OS.has_feature("mobile"):
		return
	var a := 1.0 if _joy_active else 0.5
	var r := joy_radius
	draw_circle(_joy_base, r * 1.15, Color(COL_GLOW, 0.06 * a))
	draw_circle(_joy_base, r, Color(COL_BASE, COL_BASE.a * a))
	draw_arc(_joy_base, r, 0, TAU, 64, Color(COL_RING, COL_RING.a * a), 2.5, true)
	var kr := r * 0.42
	draw_circle(_joy_knob, kr * 1.25, Color(COL_GLOW, 0.18 * a))
	draw_circle(_joy_knob, kr, Color(COL_KNOB, COL_KNOB.a * a))
	for n: String in buttons:
		var b: Dictionary = buttons[n]
		var c: Vector2 = b.center
		var br: float = b.radius * (0.88 if b.down else 1.0)
		if b.down:
			draw_circle(c, br * 1.2, Color(COL_GLOW, 0.25))
		draw_circle(c, br, Color(1, 1, 1, 0.22))
		draw_arc(c, br, 0, TAU, 64, Color(1, 1, 1, 0.7), 2.5, true)
		var ic := Color(1, 1, 1, 0.95)
		if n == "jump":
			var s := br * 0.45
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s), c + Vector2(s * 0.85, s * 0.1), c + Vector2(s * 0.3, s * 0.1),
				c + Vector2(s * 0.3, s * 0.75), c + Vector2(-s * 0.3, s * 0.75), c + Vector2(-s * 0.3, s * 0.1), c + Vector2(-s * 0.85, s * 0.1)]), ic)
		else:
			var s := br * 0.38
			for off: float in [-0.35, 0.35]:
				var o := c + Vector2(s * off * 1.4, 0)
				draw_polyline(PackedVector2Array([o + Vector2(-s * 0.4, -s * 0.7), o + Vector2(s * 0.35, 0), o + Vector2(-s * 0.4, s * 0.7)]), ic, 4.0, true)
