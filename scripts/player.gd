extends CharacterBody3D

@export var walk_speed := 3.2
@export var mouse_sensitivity := 0.0025
@export var touch_sensitivity := 0.004
var gravity := 18.0
var acceleration := 14.0
var joystick := Vector2.ZERO
var look_touch := -1
var move_touch := -1
var touch_origins := {}
var camera: Camera3D
var camera_pivot: Node3D
var pitch := -0.12
var invert_look := false
var visual: Node3D
var body_collision: CollisionShape3D
var crouched := false
var left_arm: Node3D
var right_arm: Node3D
var left_leg: Node3D
var right_leg: Node3D
var walk_clock := 0.0
var idle_clock := 0.0

func _ready() -> void:
	body_collision = CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.29
	capsule.height = 1.72
	body_collision.shape = capsule
	body_collision.position.y = 0.86
	add_child(body_collision)

	_build_character()

	camera_pivot = Node3D.new()
	camera_pivot.position = Vector3(0, 1.38, 0)
	add_child(camera_pivot)
	var spring := SpringArm3D.new()
	spring.spring_length = 4.1
	spring.margin = 0.18
	spring.position = Vector3.ZERO
	spring.add_excluded_object(get_rid())
	camera_pivot.add_child(spring)
	camera = Camera3D.new()
	camera.position = Vector3(0.18, 0.12, 0.0)
	camera.fov = 72.0
	spring.add_child(camera)
	camera.current = true
	camera_pivot.rotation.x = pitch
	if not OS.has_feature("mobile"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func set_crouched(value: bool) -> void:
	crouched = value
	if body_collision and body_collision.shape is CapsuleShape3D:
		var capsule := body_collision.shape as CapsuleShape3D
		capsule.height = 1.08 if crouched else 1.72
		body_collision.position.y = 0.54 if crouched else 0.86
	if camera_pivot:
		var tween := create_tween()
		tween.tween_property(camera_pivot, "position:y", 0.92 if crouched else 1.38, 0.22)
	walk_speed = 1.65 if crouched else float(get_meta("normal_walk_speed", 3.2))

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

func _add_sphere(parent: Node3D, radius: float, pos: Vector3, material: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 8
	part.mesh = mesh
	part.position = pos
	part.material_override = material
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(part)
	return part

func _build_character() -> void:
	visual = Node3D.new()
	visual.name = "Charcoal Child"
	add_child(visual)
	var charcoal := _make_material(Color(0.006, 0.006, 0.008))
	var soft_black := _make_material(Color(0.018, 0.018, 0.021))
	var ash := _make_material(Color(0.24, 0.24, 0.26))
	var pale_ash := _make_material(Color(0.40, 0.40, 0.42))
	var eye_glow := StandardMaterial3D.new()
	eye_glow.albedo_color = Color(0.72, 0.72, 0.70)
	eye_glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	eye_glow.emission_enabled = true
	eye_glow.emission = Color(0.35, 0.35, 0.32)
	eye_glow.emission_energy_multiplier = 0.35

	# Original 3D shadow-child design: oversized head, narrow torso and thin limbs.
	_add_capsule(visual, 0.245, 0.82, Vector3(0, 1.00, 0), charcoal)
	_add_sphere(visual, 0.285, Vector3(0, 1.66, 0), charcoal)
	_add_sphere(visual, 0.025, Vector3(-0.095, 1.69, -0.263), eye_glow)
	_add_sphere(visual, 0.025, Vector3(0.095, 1.69, -0.263), eye_glow)

	left_arm = Node3D.new()
	left_arm.position = Vector3(-0.255, 1.30, 0)
	visual.add_child(left_arm)
	_add_capsule(left_arm, 0.075, 0.68, Vector3(0, -0.31, 0), charcoal)
	right_arm = Node3D.new()
	right_arm.position = Vector3(0.255, 1.30, 0)
	visual.add_child(right_arm)
	_add_capsule(right_arm, 0.075, 0.68, Vector3(0, -0.31, 0), charcoal)

	left_leg = Node3D.new()
	left_leg.position = Vector3(-0.125, 0.66, 0)
	visual.add_child(left_leg)
	_add_capsule(left_leg, 0.09, 0.78, Vector3(0, -0.34, 0), soft_black)
	right_leg = Node3D.new()
	right_leg.position = Vector3(0.125, 0.66, 0)
	visual.add_child(right_leg)
	_add_capsule(right_leg, 0.09, 0.78, Vector3(0, -0.34, 0), soft_black)

	# Broken chalk-like scratches across the dark silhouette.
	var marks := [
		[Vector3(-0.10, 1.30, 0.238), Vector3(0.018, 0.27, 0.012), -0.28],
		[Vector3(0.09, 1.16, 0.241), Vector3(0.016, 0.22, 0.012), 0.30],
		[Vector3(-0.04, 0.96, 0.248), Vector3(0.014, 0.20, 0.012), -0.12],
		[Vector3(0.11, 0.84, 0.22), Vector3(0.014, 0.14, 0.012), 0.45],
		[Vector3(-0.16, 1.04, 0.21), Vector3(0.012, 0.16, 0.012), 0.38],
		[Vector3(-0.08, 1.83, 0.20), Vector3(0.012, 0.12, 0.012), -0.25]
	]
	for i in range(marks.size()):
		var mark = marks[i]
		var stroke := MeshInstance3D.new()
		var stroke_mesh := BoxMesh.new()
		stroke_mesh.size = mark[1]
		stroke.mesh = stroke_mesh
		stroke.position = mark[0]
		stroke.rotation.z = mark[2]
		stroke.material_override = pale_ash if i % 3 == 0 else ash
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
		idle_clock = 0.0
	else:
		walk_clock = move_toward(walk_clock, 0.0, delta * 5.0)
		idle_clock += delta
	var swing := sin(walk_clock) * (0.48 if moving else 0.0)
	if left_arm:
		left_arm.rotation.x = swing
		right_arm.rotation.x = -swing
		left_leg.rotation.x = -swing * 0.72
		right_leg.rotation.x = swing * 0.72
		visual.position.y = absf(sin(walk_clock)) * 0.025 if moving else sin(idle_clock * 1.15) * 0.012
		visual.rotation.z = sin(idle_clock * 0.72) * 0.012 if not moving else 0.0

func _physics_process(delta: float) -> void:
	var input := joystick
	if not OS.has_feature("mobile"):
		input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var direction := (transform.basis * Vector3(input.x, 0, input.y)).normalized()
	var target_x := direction.x * effective_speed
	var target_z := direction.z * effective_speed
	velocity.x = move_toward(velocity.x, target_x, acceleration * delta)
	velocity.z = move_toward(velocity.z, target_z, acceleration * delta)
	var effective_speed := walk_speed * (0.52 if crouched else 1.0)
	if input.length_squared() > 0.001 and visual:
		var target_yaw := atan2(-input.x, -input.y)
		visual.rotation.y = lerp_angle(visual.rotation.y, target_yaw, minf(delta * 10.0, 1.0))
	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = 0.0
	move_and_slide()
