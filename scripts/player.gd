extends CharacterBody3D

@export var walk_speed := 3.2
@export var mouse_sensitivity := 0.0025
@export var touch_sensitivity := 0.004
var gravity := 18.0
var look_delta := Vector2.ZERO
var joystick := Vector2.ZERO
var look_touch := -1
var move_touch := -1
var touch_origins := {}
var camera: Camera3D
var pitch := 0.0
var invert_look := false

func _ready() -> void:
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.32
	capsule.height = 1.7
	collision.shape = capsule
	collision.position.y = 0.85
	add_child(collision)
	camera = Camera3D.new()
	camera.position.y = 1.52
	camera.fov = 78.0
	add_child(camera)
	camera.current = true
	if not OS.has_feature("mobile"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_rotate_view(event.relative * mouse_sensitivity)
	elif event is InputEventScreenTouch:
		if event.pressed:
			touch_origins[event.index] = event.position
			if event.position.x < get_viewport().get_visible_rect().size.x * 0.42 and move_touch == -1:
				move_touch = event.index
			else:
				look_touch = event.index
		else:
			if event.index == move_touch:
				move_touch = -1
				joystick = Vector2.ZERO
			if event.index == look_touch:
				look_touch = -1
			touch_origins.erase(event.index)
	elif event is InputEventScreenDrag:
		if event.index == move_touch:
			var origin: Vector2 = touch_origins.get(event.index, event.position)
			joystick = ((event.position - origin) / 75.0).limit_length(1.0)
		elif event.index == look_touch:
			_rotate_view(event.relative * touch_sensitivity)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _rotate_view(delta: Vector2) -> void:
	rotate_y(-delta.x)
	var vertical_delta := delta.y if invert_look else -delta.y
	pitch = clampf(pitch + vertical_delta, -1.35, 1.35)
	camera.rotation.x = pitch

func _physics_process(delta: float) -> void:
	var input := joystick
	if not OS.has_feature("mobile"):
		input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var direction := (transform.basis * Vector3(input.x, 0, input.y)).normalized()
	velocity.x = direction.x * walk_speed
	velocity.z = direction.z * walk_speed
	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = 0.0
	move_and_slide()
