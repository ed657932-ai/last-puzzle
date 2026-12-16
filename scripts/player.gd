extends CharacterBody3D

@export var walk_speed := 3.2
@export var mouse_sensitivity := 0.0025
@export var touch_sensitivity := 0.004
var gravity := 18.0
var joystick := Vector2.ZERO
var look_touch := -1
var move_touch := -1
var touch_origins := {}
var camera: Camera3D
var camera_pivot: Node3D
var pitch := -0.12
var invert_look := false
var visual: Node3D
var left_arm: Node3D
var right_arm: Node3D
var left_leg: Node3D
var right_leg: Node3D
var walk_clock := 0.0

func _ready() -> void:
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.32
	capsule.height = 1.7
	collision.shape = capsule
	collision.position.y = 0.85
	add_child(collision)

	_build_character()

	camera_pivot = Node3D.new()
	camera_pivot.position = Vector3(0, 1.42, 0)
	add_child(camera_pivot)
	var spring := SpringArm3D.new()
	spring.spring_length = 4.3
	spring.margin = 0.18
	spring.position = Vector3.ZERO
	camera_pivot.add_child(spring)
	camera = Camera3D.new()
	camera.position = Vector3(0, 0.15, 4.3)
	camera.fov = 72.0
	spring.add_child(camera)
	camera.current = true
	camera_pivot.rotation.x = pitch
	if not OS.has_feature("mobile"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _make_material(color: Color, roughness := 1.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	return material

func _add_capsule(parent: Node3D, radius: float, height: float, pos: Vector3, material: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	part.mesh = mesh
	part.position = pos
	part.material_override = material
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(part)
	return part

func _build_character() -> void:
	visual = Node3D.new()
	visual.name = "Charcoal Wanderer"
	add_child(visual)
	var charcoal := _make_material(Color(0.012, 0.012, 0.014))
	var dark_gray := _make_material(Color(0.045, 0.045, 0.05))
	var ash := _make_material(Color(0.30, 0.30, 0.32))
	var pale_ash := _make_material(Color(0.48, 0.48, 0.50))
	_add_capsule(visual, 0.31, 1.08, Vector3(0, 1.02, 0), charcoal)
	_add_capsule(visual, 0.205, 0.40, Vector3(0, 1.82, 0), dark_gray)

	left_arm = Node3D.new()
	left_arm.position = Vector3(-0.37, 1.38, 0)
	visual.add_child(left_arm)
	_add_capsule(left_arm, 0.105, 0.78, Vector3(0, -0.34, 0), charcoal)
	right_arm = Node3D.new()
	right_arm.position = Vector3(0.37, 1.38, 0)
	visual.add_child(right_arm)
	_add_capsule(right_arm, 0.105, 0.78, Vector3(0, -0.34, 0), charcoal)
	left_leg = Node3D.new()
	left_leg.position = Vector3(-0.16, 0.62, 0)
	visual.add_child(left_leg)
	_add_capsule(left_leg, 0.13, 0.72, Vector3(0, -0.25, 0), dark_gray)
	right_leg = Node3D.new()
	right_leg.position = Vector3(0.16, 0.62, 0)
	visual.add_child(right_leg)
	_add_capsule(right_leg, 0.13, 0.72, Vector3(0, -0.25, 0), dark_gray)

	# Irregular ash-coloured cuts across the back: the figure should look
	# like a charcoal drawing scratched into the darkness, not a normal human.
	var marks := [
		[Vector3(-0.12, 1.42, 0.292), Vector3(0.035, 0.43, 0.018), -0.32],
		[Vector3(0.10, 1.25, 0.302), Vector3(0.025, 0.34, 0.018), 0.22],
		[Vector3(-0.02, 1.02, 0.315), Vector3(0.025, 0.27, 0.018), -0.12],
		[Vector3(0.15, 0.91, 0.29), Vector3(0.018, 0.20, 0.018), 0.48],
		[Vector3(-0.18, 1.12, 0.28), Vector3(0.018, 0.18, 0.018), 0.40],
		[Vector3(0.0, 1.92, 0.19), Vector3(0.018, 0.19, 0.018), -0.35],
		[Vector3(-0.08, 0.72, 0.12), Vector3(0.018, 0.24, 0.018), -0.28]
	]
	for mark in marks:
		var stroke := MeshInstance3D.new()
		var stroke_mesh := BoxMesh.new()
		stroke_mesh.size = mark[1]
		stroke.mesh = stroke_mesh
		stroke.position = mark[0]
		stroke.rotation.z = mark[2]
		stroke.material_override = pale_ash if marks.find(mark) % 3 == 0 else ash
		stroke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		visual.add_child(stroke)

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
	pitch = clampf(pitch + vertical_delta, -0.62, 0.30)
	camera_pivot.rotation.x = pitch

func _process(delta: float) -> void:
	var moving := Vector2(velocity.x, velocity.z).length() > 0.12
	if moving:
		walk_clock += delta * 8.5
	else:
		walk_clock = move_toward(walk_clock, 0.0, delta * 5.0)
	var swing := sin(walk_clock) * (0.48 if moving else 0.0)
	if left_arm:
		left_arm.rotation.x = swing
		right_arm.rotation.x = -swing
		left_leg.rotation.x = -swing * 0.72
		right_leg.rotation.x = swing * 0.72
		visual.position.y = absf(sin(walk_clock)) * 0.035 if moving else 0.0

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
