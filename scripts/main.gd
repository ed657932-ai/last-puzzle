extends Node3D
# Startup camera is kept independent from the player spring arm for Android reliability.

const PlayerScript = preload("res://scripts/player.gd")
var player: CharacterBody3D
var menu_camera: Camera3D
var pause_panel: Control
var exit_dialog: ConfirmationDialog
var message_label: Label
var menu_layer: CanvasLayer
var menu_panel: Control
var hint_label: Label
var mobile_joystick: Control
var mobile_joystick_knob: Control
var intro_fade: ColorRect
var intro_active := false
var fragment_collected := false
var started := false
var enemy: Node3D
var enemy_limbs: Array[Node3D] = []
var elder_figure: Node3D
var elder_arms: Array[Node3D] = []
var elder_spoken := false
var inside_hide_zone := false
var player_hidden := false
var distraction_active := false
var distraction_target := Vector3.ZERO
var distraction_time := 0.0
var stone_cooldown := 0.0
var hide_button: Button
var crouch_button: Button
var distract_button: Button
var pause_button: Button
var memory_door_used := false
var chapter_two := false
var echoes_found := 0
var last_safe_position := Vector3(0, 0.1, 5)
var creature_cooldown := false
var settings_file := ConfigFile.new()
var settings := {"language": 0, "graphics": 1, "master": 0.8, "ambience": 0.65, "voices": 0.8, "sensitivity": 0.004, "walk_speed": 3.2, "invert_y": false}
var settings_panel: Control
var settings_menu_button: Button
var graphics_option: OptionButton
var language_option: OptionButton
var master_slider: HSlider
var ambience_slider: HSlider
var voices_slider: HSlider
var sensitivity_slider: HSlider
var speed_slider: HSlider
var invert_check: CheckButton
var ambience_player: AudioStreamPlayer
var wind_player: AudioStreamPlayer
var environment_ref: Environment
var skitterers: Array[Node3D] = []
var fireflies: Array[Node3D] = []
var butterflies: Array[Node3D] = []
var grass_material: Material
var grass_chunks: Dictionary = {}
var grass_chunk_queue: Array[Vector2i] = []
var grass_chunk_size := 16.0
var grass_chunk_radius := 1
var last_grass_center := Vector2i(99999, 99999)
var whisper_timer := 13.0
var safe_position_timer := 0.0

func _ready() -> void:
	menu_camera = get_node_or_null("TitleCamera") as Camera3D
	if menu_camera:
		menu_camera.make_current()
	_load_settings()
	_setup_environment()
	_ensure_audio_buses()
	_build_ambience()
	_build_world()
	_build_ui()
	_show_menu()
	# Re-assert the active camera after every scene node has entered the tree.
	call_deferred("_ensure_startup_camera")

func _ensure_startup_camera() -> void:
	# TitleCamera is authored in Main.tscn, so a valid camera exists before scripts run.
	if menu_camera == null or not is_instance_valid(menu_camera):
		menu_camera = Camera3D.new()
		menu_camera.name = "TitleCameraFallback"
		menu_camera.position = Vector3(4.2, 3.0, 9.0)
		add_child(menu_camera)
		menu_camera.look_at(Vector3(0.0, 1.25, -11.5), Vector3.UP)
	menu_camera.near = 0.05
	menu_camera.far = 180.0
	menu_camera.make_current()
	if player != null and is_instance_valid(player) and player.camera != null and is_instance_valid(player.camera):
		player.camera.near = 0.05
		player.camera.far = 180.0
		player.camera.current = false

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST or what == NOTIFICATION_WM_CLOSE_REQUEST:
		_handle_back_request()

func _setup_environment() -> void:
	var world_env := WorldEnvironment.new()
	var env := Environment.new()
	environment_ref = env
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.10, 0.10, 0.10)
	sky_mat.sky_horizon_color = Color(0.24, 0.24, 0.24)
	sky_mat.ground_bottom_color = Color(0.035, 0.035, 0.035)
	sky_mat.ground_horizon_color = Color(0.18, 0.18, 0.18)
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.42, 0.42)
	env.ambient_light_energy = 0.55
	env.fog_enabled = true
	env.fog_light_color = Color(0.32, 0.32, 0.32)
	env.fog_density = 0.068
	env.fog_sky_affect = 0.28
	env.fog_aerial_perspective = 0.18
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world_env.environment = env
	add_child(world_env)
	var moon := DirectionalLight3D.new()
	moon.rotation_degrees = Vector3(-48, -28, 0)
	moon.light_color = Color(0.72, 0.72, 0.72)
	moon.light_energy = 0.38
	moon.shadow_enabled = false
	add_child(moon)

func _mat(color: Color, roughness := 1.0, texture: Texture2D = null) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	if texture != null:
		m.albedo_texture = texture
	return m

func _noise_texture(frequency: float, contrast: float = 1.0) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	noise.frequency = frequency
	noise.fractal_octaves = 3
	var texture := NoiseTexture2D.new()
	texture.width = 128
	texture.height = 128
	texture.seamless = true
	texture.noise = noise
	return texture

func _play_soft_tone(frequency: float, duration: float, gain: float = 0.12) -> void:
	var rate := 11025
	var sample_count := maxi(1, int(rate * duration))
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = rate
	wave.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(sample_count * 2)
	for i in range(sample_count):
		var t := float(i) / float(rate)
		var fade := pow(1.0 - float(i) / float(sample_count), 2.2)
		var swell := 0.72 + 0.28 * sin(TAU * t / duration)
		var sample := sin(TAU * frequency * t) * 0.72 + sin(TAU * frequency * 1.503 * t) * 0.18
		bytes.encode_s16(i * 2, int(sample * fade * swell * 5200.0))
	wave.data = bytes
	var sound := AudioStreamPlayer.new()
	sound.stream = wave
	sound.bus = "Ambience"
	sound.volume_db = linear_to_db(maxf(gain, 0.001))
	sound.finished.connect(sound.queue_free)
	add_child(sound)
	sound.play()

func _play_distant_whisper() -> void:
	# A brief, wordless formant-like breath. Kept rare and quiet so it never becomes a looped annoyance.
	var rate := 11025
	var count := int(rate * 1.9)
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = rate
	wave.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	var breath := 0.0
	for i in range(count):
		var t := float(i) / float(rate)
		var envelope := minf(t / 0.24, 1.0) * minf((1.9 - t) / 0.48, 1.0)
		var drift := sin(TAU * 0.31 * t)
		breath = lerpf(breath, randf_range(-1.0, 1.0), 0.018)
		var voice := sin(TAU * (178.0 + drift * 13.0) * t) * 0.36
		voice += sin(TAU * (510.0 + drift * 42.0) * t) * 0.16
		voice += sin(TAU * (735.0 - drift * 28.0) * t) * 0.08
		voice += breath * 0.22
		bytes.encode_s16(i * 2, int(clampf(voice * envelope, -1.0, 1.0) * 3100.0))
	wave.data = bytes
	var sound := AudioStreamPlayer.new()
	sound.stream = wave
	sound.bus = "Voices"
	sound.volume_db = -20.0
	sound.finished.connect(sound.queue_free)
	add_child(sound)
	sound.play()

func _build_ambience() -> void:
	# A quiet, synthesized low drone: generated at runtime, so the APK stays small.
	var rate := 11025
	var seconds := 6
	var count := rate * seconds
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = rate
	wave.stereo = false
	wave.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wave.loop_begin = 0
	wave.loop_end = count
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	for i in range(count):
		var t := float(i) / float(rate)
		var swell := 0.65 + 0.35 * sin(TAU * t / float(seconds))
		var sample := (sin(TAU * 47.0 * t) * 0.55 + sin(TAU * 52.5 * t) * 0.25 + sin(TAU * 91.0 * t) * 0.08) * swell
		bytes.encode_s16(i * 2, int(sample * 2600.0))
	wave.data = bytes
	ambience_player = AudioStreamPlayer.new()
	ambience_player.stream = wave
	ambience_player.bus = "Ambience"
	ambience_player.volume_db = -21.0
	ambience_player.autoplay = true
	add_child(ambience_player)

	# Soft, filtered wind-like noise gives the fog a living sound without speech loops.
	var wind_wave := AudioStreamWAV.new()
	wind_wave.format = AudioStreamWAV.FORMAT_16_BITS
	wind_wave.mix_rate = rate
	wind_wave.stereo = false
	wind_wave.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wind_wave.loop_begin = 0
	wind_wave.loop_end = count
	var wind_bytes := PackedByteArray()
	wind_bytes.resize(count * 2)
	var filtered_noise := 0.0
	for i in range(count):
		var t := float(i) / float(rate)
		filtered_noise = lerpf(filtered_noise, randf_range(-1.0, 1.0), 0.028)
		var breath := 0.55 + 0.45 * sin(TAU * t / 8.0 - 0.8)
		var sample := (filtered_noise * 0.34 + sin(TAU * 73.0 * t + sin(TAU * 0.13 * t)) * 0.045 + sin(TAU * 118.0 * t) * 0.018) * breath
		wind_bytes.encode_s16(i * 2, int(clampf(sample, -1.0, 1.0) * 1800.0))
	wind_wave.data = wind_bytes
	wind_player = AudioStreamPlayer.new()
	wind_player.stream = wind_wave
	wind_player.bus = "Ambience"
	wind_player.volume_db = -28.0
	wind_player.autoplay = true
	add_child(wind_player)

func _add_grass(parent: Node3D, count: int, center: Vector3, spread: Vector2, height_min: float, height_max: float, width: float, material: Material) -> void:
	# A pair of tapered triangular leaves, crossed at 90 degrees; never square pipe-like boxes.
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for angle in [0.0, PI * 0.5]:
		var rot := Basis(Vector3.UP, angle)
		var a := rot * Vector3(-width * 0.5, 0.0, 0.0)
		var b := rot * Vector3(width * 0.5, 0.0, 0.0)
		var tip := rot * Vector3(0.0, 0.7, 0.0)
		var bend := rot * Vector3(width * 0.12, 0.38, width * 0.06)
		surface.add_vertex(a)
		surface.add_vertex(b)
		surface.add_vertex(bend)
		surface.add_vertex(bend)
		surface.add_vertex(b)
		surface.add_vertex(tip)
		surface.add_vertex(b)
		surface.add_vertex(a)
		surface.add_vertex(tip)
	surface.generate_normals()
	var blade_mesh := surface.commit()
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = blade_mesh
	batch.instance_count = count
	for i in range(count):
		var h := randf_range(height_min, height_max)
		var tilt := randf_range(-0.22, 0.22)
		var basis := Basis().rotated(Vector3.FORWARD, tilt).scaled(Vector3(1.0, h / 0.7, 1.0))
		var position := center + Vector3(randf_range(-spread.x, spread.x), h * 0.5, randf_range(-spread.y, spread.y))
		batch.set_instance_transform(i, Transform3D(basis, position))
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = batch
	instance.material_override = material
	parent.add_child(instance)

func _box(parent: Node3D, size: Vector3, pos: Vector3, material: Material, collision := false) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = size
	mesh.mesh = shape
	mesh.position = pos
	mesh.material_override = material
	parent.add_child(mesh)
	if collision:
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		body.position = pos
		body.add_child(cs)
		parent.add_child(body)
	return mesh

func _build_world() -> void:
	var ground_texture := load("res://assets/textures/ground_grain.svg") as Texture2D
	var wall_texture := load("res://assets/textures/wall_plaster.svg") as Texture2D
	var stone_texture := load("res://assets/textures/stone_dark.svg") as Texture2D
	var ground := _mat(Color(0.48, 0.48, 0.48), 1.0, ground_texture if ground_texture else _noise_texture(0.055))
	var dark := _mat(Color(0.16, 0.16, 0.16), 1.0, stone_texture if stone_texture else _noise_texture(0.08))
	var wall := _mat(Color(0.58, 0.58, 0.58), 1.0, wall_texture if wall_texture else _noise_texture(0.035))
	var roof := _mat(Color(0.25, 0.25, 0.25), 1.0, stone_texture if stone_texture else _noise_texture(0.07))
	var grass_shader := Shader.new()
	grass_shader.code = """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 blade_tone : source_color = vec3(0.68, 0.68, 0.68);
void vertex() {
	float sway = sin(TIME * 0.72 + MODEL_MATRIX[3].x * 0.17 + MODEL_MATRIX[3].z * 0.13 + VERTEX.y * 2.4);
	VERTEX.x += sway * 0.075 * VERTEX.y;
	VERTEX.z += cos(TIME * 0.51 + MODEL_MATRIX[3].z * 0.11) * 0.035 * VERTEX.y;
}
void fragment() {
	float grain = fract(sin(dot(UV * 180.0, vec2(12.9898, 78.233))) * 43758.5453);
	ALBEDO = blade_tone * (0.88 + grain * 0.12);
	ROUGHNESS = 0.96;
}
"""
	var grass_shader_material := ShaderMaterial.new()
	grass_shader_material.shader = grass_shader
	grass_shader_material.set_shader_parameter("blade_tone", Color(0.68, 0.68, 0.68))
	var grass_mat: Material = grass_shader_material
	_box(self, Vector3(180, 1, 180), Vector3(0, -0.55, 0), ground, true)
	# A pale, uneven-looking field of knee-high grass, batched for mobile GPUs.
	grass_material = grass_mat
	# Nearby grass is streamed in small patches around the player.
	# A small house and a warm, isolated porch light.
	var house := Node3D.new()
	house.position = Vector3(0, 0, -13)
	add_child(house)
	# Broken cottage walls frame a real, walk-through doorway instead of a solid cube.
	_box(house, Vector3(7, 3.4, 0.24), Vector3(0, 1.7, -2.88), wall, true)
	_box(house, Vector3(0.24, 3.4, 5.8), Vector3(-3.38, 1.7, 0), wall, true)
	_box(house, Vector3(0.24, 3.4, 5.8), Vector3(3.38, 1.7, 0), wall, true)
	_box(house, Vector3(2.85, 1.2, 0.24), Vector3(-2.075, 2.8, 2.88), wall, true)
	_box(house, Vector3(2.85, 1.2, 0.24), Vector3(2.075, 2.8, 2.88), wall, true)
	_box(house, Vector3(7.8, 0.35, 6.8), Vector3(0, 3.55, 0), roof)
	_box(house, Vector3(1.2, 0.18, 0.18), Vector3(0, 2.2, 3.08), dark)
	_box(house, Vector3(2.5, 0.18, 2), Vector3(0, 0.9, 4.1), roof, true)
	var porch_light := OmniLight3D.new()
	porch_light.position = Vector3(0, 3.2, 3.7)
	porch_light.light_color = Color(1.0, 0.88, 0.66)
	porch_light.light_energy = 1.7
	porch_light.omni_range = 8
	house.add_child(porch_light)
	elder_figure = _make_figure(Color(0.30, 0.30, 0.30))
	elder_figure.position = Vector3(1.0, 0, 0.8)
	elder_figure.set_meta("idle_phase", randf_range(0.0, TAU))
	house.add_child(elder_figure)
	# Sparse lamps fade into the fog.
	for p in [Vector3(-8,0,-4), Vector3(11,0,-24), Vector3(-15,0,-30), Vector3(18,0,9)]:
		_box(self, Vector3(0.12, 4.5, 0.12), p + Vector3(0,2.25,0), dark)
		var bulb := OmniLight3D.new()
		bulb.position = p + Vector3(0,4.2,0)
		bulb.light_color = Color(0.78,0.78,0.78)
		bulb.light_energy = 0.65
		bulb.omni_range = 7
		add_child(bulb)
	# A strange pale fragment lies in the grass near the path.
	var fragment_area := Area3D.new()
	fragment_area.position = Vector3(-8.5, 0.55, -23.0)
	var fragment_shape := CollisionShape3D.new()
	var fragment_sphere := SphereShape3D.new()
	fragment_sphere.radius = 1.15
	fragment_shape.shape = fragment_sphere
	fragment_area.add_child(fragment_shape)
	var fragment_mesh := MeshInstance3D.new()
	var fragment_model := SphereMesh.new()
	fragment_model.radius = 0.22
	fragment_model.height = 0.44
	fragment_mesh.mesh = fragment_model
	fragment_mesh.material_override = _mat(Color(0.92, 0.92, 0.92), 0.18)
	fragment_area.add_child(fragment_mesh)
	var fragment_glow := OmniLight3D.new()
	fragment_glow.light_color = Color(0.78, 0.82, 0.88)
	fragment_glow.light_energy = 0.65
	fragment_glow.omni_range = 3.5
	fragment_area.add_child(fragment_glow)
	fragment_area.body_entered.connect(_on_fragment_found)
	add_child(fragment_area)
	# A dense patch of pale grass where the player can disappear from sight.
	var hide_area := Area3D.new()
	hide_area.position = Vector3(-7, 0.0, -11)
	var hide_shape := CollisionShape3D.new()
	var hide_sphere := SphereShape3D.new()
	hide_sphere.radius = 2.7
	hide_shape.shape = hide_sphere
	hide_area.add_child(hide_shape)
	hide_area.body_entered.connect(_on_hide_zone_entered)
	hide_area.body_exited.connect(_on_hide_zone_exited)
	add_child(hide_area)
	_add_grass(self, 260, Vector3(-7, 0.18, -11), Vector2(3.2, 3.2), 0.65, 1.05, 0.16, grass_mat)
	# A doorframe standing in the fog, behind the house.
	var door_mat := _mat(Color(0.035, 0.035, 0.035))
	_box(self, Vector3(0.28, 3.4, 0.35), Vector3(-1.15, 1.7, -17.5), door_mat)
	_box(self, Vector3(0.28, 3.4, 0.35), Vector3(1.15, 1.7, -17.5), door_mat)
	_box(self, Vector3(2.55, 0.28, 0.35), Vector3(0, 3.35, -17.5), door_mat)
	var door_light := OmniLight3D.new()
	door_light.position = Vector3(0, 1.6, -18.0)
	door_light.light_color = Color(0.72, 0.72, 0.72)
	door_light.light_energy = 0.45
	door_light.omni_range = 4.5
	add_child(door_light)
	var door_area := Area3D.new()
	door_area.position = Vector3(0, 1.0, -18.0)
	var door_shape := CollisionShape3D.new()
	var door_box := BoxShape3D.new()
	door_box.size = Vector3(2.0, 2.5, 2.0)
	door_shape.shape = door_box
	door_area.add_child(door_shape)
	door_area.body_entered.connect(_on_memory_door_entered)
	add_child(door_area)
	_build_memory_garden()
	# A distant creature silhouette.
	enemy = _make_figure(Color(0.10, 0.10, 0.10), true)
	enemy.position = Vector3(8, 0, -28)
	add_child(enemy)
	player = CharacterBody3D.new()
	player.set_script(PlayerScript)
	player.position = Vector3(0, 0.1, 5)
	add_child(player)
	# Keep the protagonist still on the title screen and during the opening shot.
	player.set_physics_process(false)
	_build_ambient_life()
	# Populate the starting clearing while the title screen is visible.
	_update_grass_streaming()

func _make_figure(color: Color, monster := false) -> Node3D:
	var root: Node3D
	if monster:
		root = CharacterBody3D.new()
		var body_collision := CollisionShape3D.new()
		var body_capsule := CapsuleShape3D.new()
		body_capsule.radius = 0.48
		body_capsule.height = 2.25
		body_collision.shape = body_capsule
		body_collision.position.y = 1.05
		root.add_child(body_collision)
	else:
		root = Node3D.new()
	var material := _mat(color)
	var torso := MeshInstance3D.new()
	var body_mesh := CapsuleMesh.new()
	body_mesh.radius = 0.43 if monster else 0.31
	body_mesh.height = 1.72 if monster else 1.18
	torso.mesh = body_mesh
	torso.position.y = 1.0 if monster else 0.88
	torso.material_override = material
	if not monster:
		torso.scale = Vector3(1.0, 1.0, 0.82)
	root.add_child(torso)
	var head := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.31 if monster else 0.205
	head.mesh = sphere
	head.position.y = 1.98 if monster else 1.72
	head.material_override = material
	if not monster:
		head.scale = Vector3(0.9, 1.15, 0.95)
	root.add_child(head)
	if monster:
		var eye_material := StandardMaterial3D.new()
		eye_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		eye_material.albedo_color = Color(0.78, 0.78, 0.76)
		eye_material.emission_enabled = true
		eye_material.emission = Color(0.24, 0.24, 0.22)
		eye_material.emission_energy_multiplier = 0.5
		for side in [-1.0, 1.0]:
			var eye := MeshInstance3D.new()
			var eye_mesh := SphereMesh.new()
			eye_mesh.radius = 0.045
			eye.mesh = eye_mesh
			eye.position = Vector3(side * 0.14, 2.01, -0.285)
			eye.material_override = eye_material
			root.add_child(eye)
		var maw := MeshInstance3D.new()
		var maw_mesh := SphereMesh.new()
		maw_mesh.radius = 0.19
		maw.mesh = maw_mesh
		maw.position = Vector3(0, 1.78, -0.26)
		maw.scale = Vector3(1.0, 0.38, 0.22)
		maw.material_override = _mat(Color(0.008, 0.008, 0.008))
		root.add_child(maw)
		# Long uneven limbs and a hunched back break the toy-like capsule silhouette.
		for side in [-1.0, 1.0]:
			var limb := MeshInstance3D.new()
			var limb_mesh := CapsuleMesh.new()
			limb_mesh.radius = 0.105
			limb_mesh.height = 1.45
			limb.mesh = limb_mesh
			limb.position = Vector3(side * 0.62, 0.68, -0.08)
			limb.rotation.z = side * -0.18
			limb.material_override = material
			root.add_child(limb)
			enemy_limbs.append(limb)
		for side in [-1.0, 1.0]:
			var leg := MeshInstance3D.new()
			var leg_mesh := CapsuleMesh.new()
			leg_mesh.radius = 0.14
			leg_mesh.height = 1.0
			leg.mesh = leg_mesh
			leg.position = Vector3(side * 0.28, 0.42, 0.03)
			leg.material_override = material
			root.add_child(leg)
			enemy_limbs.append(leg)
		var back := MeshInstance3D.new()
		var back_mesh := SphereMesh.new()
		back_mesh.radius = 0.42
		back.mesh = back_mesh
		back.position = Vector3(0, 1.42, 0.28)
		back.scale = Vector3(0.9, 1.2, 0.8)
		back.material_override = material
		root.add_child(back)
	else:
		# The old man is seated: folded legs, narrow shoulders and a heavy hooded coat.
		var hood := MeshInstance3D.new()
		var hood_mesh := SphereMesh.new()
		hood_mesh.radius = 0.235
		hood.mesh = hood_mesh
		hood.position = Vector3(0, 1.73, 0.035)
		hood.scale = Vector3(1.0, 1.12, 0.92)
		hood.material_override = _mat(Color(0.12, 0.12, 0.12))
		root.add_child(hood)
		for side in [-1.0, 1.0]:
			var arm := MeshInstance3D.new()
			var arm_mesh := CapsuleMesh.new()
			arm_mesh.radius = 0.095
			arm_mesh.height = 0.78
			arm.mesh = arm_mesh
			arm.position = Vector3(side * 0.34, 1.08, 0.03)
			arm.rotation.z = side * -0.22
			arm.material_override = material
			root.add_child(arm)
			elder_arms.append(arm)
			var leg := MeshInstance3D.new()
			var leg_mesh := CapsuleMesh.new()
			leg_mesh.radius = 0.13
			leg_mesh.height = 0.72
			leg.mesh = leg_mesh
			leg.position = Vector3(side * 0.17, 0.35, 0.22)
			leg.rotation.x = 1.05
			leg.material_override = material
			root.add_child(leg)
	return root

func _ensure_audio_buses() -> void:
	for bus_name in ["Ambience", "Voices"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			var idx := AudioServer.bus_count
			AudioServer.add_bus(idx)
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")

func _load_settings() -> void:
	settings_file.load("user://settings.cfg")
	for key in settings.keys():
		settings[key] = settings_file.get_value("game", key, settings[key])

func _save_settings() -> void:
	for key in settings.keys():
		settings_file.set_value("game", key, settings[key])
	settings_file.save("user://settings.cfg")

func _ui(key: String) -> String:
	var words := {
		"en": {"begin":"BEGIN","subtitle":"You have been here before.","settings":"SETTINGS","back":"BACK","graphics":"GRAPHICS","language":"LANGUAGE","sound":"SOUND","controls":"CONTROLS","low":"LOW","medium":"MEDIUM","high":"HIGH","master":"MASTER VOLUME","ambience":"AMBIENCE","voices":"VOICES","sensitivity":"LOOK SENSITIVITY","speed":"MOVEMENT SPEED","invert":"INVERT VERTICAL LOOK","move_hint":"LEFT SIDE: MOVE     RIGHT SIDE: LOOK","hide":"HIDE","crouch":"CROUCH","throw":"THROW STONE","resume":"RESUME"},
		"uk": {"begin":"ПОЧАТИ","subtitle":"Ти вже бував тут раніше.","settings":"НАЛАШТУВАННЯ","back":"НАЗАД","graphics":"ГРАФІКА","language":"МОВА","sound":"ЗВУК","controls":"КЕРУВАННЯ","low":"НИЗЬКА","medium":"СЕРЕДНЯ","high":"ВИСОКА","master":"ЗАГАЛЬНА ГУЧНІСТЬ","ambience":"АТМОСФЕРА","voices":"ГОЛОСИ","sensitivity":"ЧУТЛИВІСТЬ ОГЛЯДУ","speed":"ШВИДКІСТЬ РУХУ","invert":"ІНВЕРТУВАТИ ВЕРТИКАЛЬНИЙ ОГЛЯД","move_hint":"ЛІВА ЧАСТИНА: РУХ     ПРАВА: ОГЛЯД","hide":"ПРИСІСТИ","crouch":"ПРИСІСТИ","throw":"КИНУТИ КАМІНЬ","resume":"ПРОДОВЖИТИ"},
		"pl": {"begin":"ROZPOCZNIJ","subtitle":"Już tu kiedyś byłeś.","settings":"USTAWIENIA","back":"WRÓĆ","graphics":"GRAFIKA","language":"JĘZYK","sound":"DŹWIĘK","controls":"STEROWANIE","low":"NISKA","medium":"ŚREDNIA","high":"WYSOKA","master":"GŁOŚNOŚĆ GŁÓWNA","ambience":"ATMOSFERA","voices":"GŁOSY","sensitivity":"CZUŁOŚĆ ROZGLĄDANIA","speed":"PRĘDKOŚĆ RUCHU","invert":"ODWRÓĆ OŚ PIONOWĄ","move_hint":"LEWA STRONA: RUCH     PRAWA: ROZGLĄDANIE","hide":"KUCNIJ","crouch":"KUCNIJ","throw":"RZUĆ KAMIENIEM","resume":"WRÓĆ DO GRY"},
		"ru": {"begin":"НАЧАТЬ","subtitle":"Ты уже бывал здесь раньше.","settings":"НАСТРОЙКИ","back":"НАЗАД","graphics":"ГРАФИКА","language":"ЯЗЫК","sound":"ЗВУК","controls":"УПРАВЛЕНИЕ","low":"НИЗКАЯ","medium":"СРЕДНЯЯ","high":"ВЫСОКАЯ","master":"ОБЩАЯ ГРОМКОСТЬ","ambience":"АТМОСФЕРА","voices":"ГОЛОСА","sensitivity":"ЧУВСТВИТЕЛЬНОСТЬ ОБЗОРА","speed":"СКОРОСТЬ ДВИЖЕНИЯ","invert":"ИНВЕРТИРОВАТЬ ВЕРТИКАЛЬНЫЙ ОБЗОР","move_hint":"СЛЕВА: ДВИЖЕНИЕ     СПРАВА: ОБЗОР","hide":"ПРИСЕСТЬ","crouch":"ПРИСЕСТЬ","throw":"БРОСИТЬ КАМЕНЬ","resume":"ПРОДОЛЖИТЬ"},
		"zh": {"begin":"开始","subtitle":"你以前来过这里。","settings":"设置","back":"返回","graphics":"画面","language":"语言","sound":"声音","controls":"控制","low":"低","medium":"中","high":"高","master":"主音量","ambience":"环境音","voices":"人声","sensitivity":"视角灵敏度","speed":"移动速度","invert":"反转垂直视角","move_hint":"左侧：移动     右侧：视角","hide":"蹲下","crouch":"蹲下","throw":"扔石头","resume":"继续"},
		"ja": {"begin":"はじめる","subtitle":"ここに来たことがある。","settings":"設定","back":"戻る","graphics":"グラフィック","language":"言語","sound":"サウンド","controls":"操作","low":"低","medium":"中","high":"高","master":"全体音量","ambience":"環境音","voices":"声","sensitivity":"視点感度","speed":"移動速度","invert":"上下視点を反転","move_hint":"左側：移動     右側：視点操作","hide":"しゃがむ","crouch":"しゃがむ","throw":"石を投げる","resume":"再開"}
	}
	var lang: String = ["uk", "pl", "en", "ru", "zh", "ja"][clampi(int(settings.language), 0, 5)]
	return words[lang].get(key, key)

func _build_ui() -> void:
	menu_layer = CanvasLayer.new()
	menu_layer.layer = 10
	menu_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(menu_layer)
	menu_panel = Control.new()
	menu_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_layer.add_child(menu_panel)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_panel.add_child(center)
	var menu_box := VBoxContainer.new()
	menu_box.custom_minimum_size = Vector2(320, 0)
	menu_box.add_theme_constant_override("separation", 14)
	center.add_child(menu_box)
	var title := Label.new()
	title.text = "THE LAST PUZZLE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 38)
	title.add_theme_color_override("font_color", Color(0.94, 0.94, 0.94))
	menu_box.add_child(title)
	var subtitle := Label.new()
	subtitle.text = _ui("subtitle")
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_color_override("font_color", Color(0.72, 0.72, 0.72))
	subtitle.add_theme_font_size_override("font_size", 17)
	menu_box.add_child(subtitle)
	var start := Button.new()
	start.text = _ui("begin")
	start.custom_minimum_size = Vector2(240, 52)
	start.pressed.connect(_start_game)
	menu_box.add_child(start)
	settings_menu_button = Button.new()
	settings_menu_button.text = _ui("settings")
	settings_menu_button.custom_minimum_size = Vector2(240, 48)
	settings_menu_button.pressed.connect(_show_settings)
	menu_box.add_child(settings_menu_button)

	settings_panel = PanelContainer.new()
	settings_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	settings_panel.offset_left = 14
	settings_panel.offset_top = 14
	settings_panel.offset_right = -14
	settings_panel.offset_bottom = -14
	menu_layer.add_child(settings_panel)
	var settings_scroll := ScrollContainer.new()
	settings_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	settings_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	settings_panel.add_child(settings_scroll)
	var settings_box := VBoxContainer.new()
	settings_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_box.add_theme_constant_override("separation", 10)
	settings_scroll.add_child(settings_box)
	var settings_title := Label.new()
	settings_title.text = _ui("settings")
	settings_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	settings_title.add_theme_font_size_override("font_size", 25)
	settings_box.add_child(settings_title)
	_add_section(settings_box, "graphics")
	graphics_option = OptionButton.new()
	for option in [_ui("low"), _ui("medium"), _ui("high")]:
		graphics_option.add_item(option)
	graphics_option.selected = int(settings.graphics)
	graphics_option.item_selected.connect(_on_graphics_changed)
	settings_box.add_child(graphics_option)
	_add_section(settings_box, "language")
	language_option = OptionButton.new()
	language_option.add_item("Українська")
	language_option.add_item("Polski")
	language_option.add_item("English")
	language_option.add_item("Русский")
	language_option.add_item("简体中文")
	language_option.add_item("日本語")
	language_option.selected = int(settings.language)
	language_option.item_selected.connect(_on_language_changed)
	settings_box.add_child(language_option)
	_add_section(settings_box, "sound")
	master_slider = _add_slider(settings_box, "master", 0.0, 1.0, float(settings.master), 0.05, _on_master_changed)
	ambience_slider = _add_slider(settings_box, "ambience", 0.0, 1.0, float(settings.ambience), 0.05, _on_ambience_changed)
	voices_slider = _add_slider(settings_box, "voices", 0.0, 1.0, float(settings.voices), 0.05, _on_voices_changed)
	_add_section(settings_box, "controls")
	sensitivity_slider = _add_slider(settings_box, "sensitivity", 0.001, 0.01, float(settings.sensitivity), 0.0005, _on_sensitivity_changed)
	speed_slider = _add_slider(settings_box, "speed", 2.0, 5.0, float(settings.walk_speed), 0.1, _on_speed_changed)
	invert_check = CheckButton.new()
	invert_check.text = _ui("invert")
	invert_check.button_pressed = bool(settings.invert_y)
	invert_check.toggled.connect(_on_invert_changed)
	settings_box.add_child(invert_check)
	var back := Button.new()
	back.text = _ui("back")
	back.pressed.connect(_close_settings)
	settings_box.add_child(back)
	settings_panel.visible = false

	pause_panel = PanelContainer.new()
	pause_panel.set_anchors_preset(Control.PRESET_CENTER)
	pause_panel.position = Vector2(-170, -145)
	pause_panel.size = Vector2(340, 290)
	menu_layer.add_child(pause_panel)
	var pause_box := VBoxContainer.new()
	pause_box.alignment = BoxContainer.ALIGNMENT_CENTER
	pause_box.add_theme_constant_override("separation", 14)
	pause_panel.add_child(pause_box)
	var pause_title := Label.new()
	pause_title.text = "PAUSED"
	pause_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pause_title.add_theme_font_size_override("font_size", 28)
	pause_box.add_child(pause_title)
	var resume_button := Button.new()
	resume_button.text = "Continue"
	resume_button.custom_minimum_size = Vector2(260, 48)
	resume_button.pressed.connect(_resume_game)
	pause_box.add_child(resume_button)
	var pause_settings := Button.new()
	pause_settings.text = _ui("settings")
	pause_settings.custom_minimum_size = Vector2(260, 48)
	pause_settings.pressed.connect(_show_settings)
	pause_box.add_child(pause_settings)
	var title_button := Button.new()
	title_button.text = "Main menu"
	title_button.custom_minimum_size = Vector2(260, 48)
	title_button.pressed.connect(_return_to_title)
	pause_box.add_child(title_button)
	pause_panel.visible = false

	exit_dialog = ConfirmationDialog.new()
	exit_dialog.title = "The Last Puzzle"
	exit_dialog.dialog_text = "Exit the game?"
	exit_dialog.ok_button_text = "Exit"
	exit_dialog.cancel_button_text = "Cancel"
	exit_dialog.confirmed.connect(func(): get_tree().quit())
	menu_layer.add_child(exit_dialog)

	var hud := Control.new()
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Layout-only layer: do not swallow taps meant for the title menu.
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_layer.add_child(hud)
	message_label = Label.new()
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	message_label.position = Vector2(-280, -110)
	message_label.size = Vector2(560, 50)
	hud.add_child(message_label)
	intro_fade = ColorRect.new()
	intro_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	intro_fade.color = Color(0, 0, 0, 1)
	intro_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	intro_fade.visible = false
	intro_fade.z_index = 4
	hud.add_child(intro_fade)
	message_label.z_index = 5
	hint_label = Label.new()
	hint_label.text = _ui("move_hint")
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint_label.position = Vector2(-250, -42)
	hint_label.size = Vector2(500, 30)
	hint_label.add_theme_font_size_override("font_size", 14)
	hud.add_child(hint_label)
	hint_label.visible = false

	# A translucent touch pad makes the left-side movement area obvious on phones.
	mobile_joystick = Panel.new()
	mobile_joystick.name = "TouchMovePad"
	mobile_joystick.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	mobile_joystick.position = Vector2(24, -166)
	mobile_joystick.size = Vector2(140, 140)
	mobile_joystick.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pad_style := StyleBoxFlat.new()
	pad_style.bg_color = Color(0.035, 0.035, 0.035, 0.28)
	pad_style.border_color = Color(0.82, 0.82, 0.82, 0.34)
	pad_style.set_border_width_all(2)
	pad_style.set_corner_radius_all(70)
	mobile_joystick.add_theme_stylebox_override("panel", pad_style)
	hud.add_child(mobile_joystick)
	mobile_joystick_knob = Panel.new()
	mobile_joystick_knob.position = Vector2(47, 47)
	mobile_joystick_knob.size = Vector2(46, 46)
	mobile_joystick_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var center_style := StyleBoxFlat.new()
	center_style.bg_color = Color(0.75, 0.75, 0.75, 0.18)
	center_style.border_color = Color(0.92, 0.92, 0.92, 0.48)
	center_style.set_border_width_all(1)
	center_style.set_corner_radius_all(23)
	mobile_joystick_knob.add_theme_stylebox_override("panel", center_style)
	mobile_joystick.add_child(mobile_joystick_knob)
	var pad_label := Label.new()
	pad_label.text = "MOVE"
	pad_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pad_label.position = Vector2(0, 112)
	pad_label.size = Vector2(140, 20)
	pad_label.add_theme_font_size_override("font_size", 10)
	pad_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.58))
	mobile_joystick.add_child(pad_label)
	mobile_joystick.visible = false

	crouch_button = Button.new()
	crouch_button.text = _ui("crouch")
	crouch_button.position = Vector2(-150, -220)
	crouch_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	crouch_button.custom_minimum_size = Vector2(112, 54)
	crouch_button.pressed.connect(_toggle_crouch)
	hud.add_child(crouch_button)
	crouch_button.visible = false
	distract_button = Button.new()
	distract_button.text = _ui("throw")
	distract_button.position = Vector2(-154, -142)
	distract_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	distract_button.custom_minimum_size = Vector2(132, 54)
	distract_button.pressed.connect(_distract_enemy)
	hud.add_child(distract_button)
	distract_button.visible = false
	pause_button = Button.new()
	pause_button.text = "Ⅱ"
	pause_button.position = Vector2(-72, 18)
	pause_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	pause_button.custom_minimum_size = Vector2(54, 48)
	pause_button.pressed.connect(_toggle_pause_menu)
	hud.add_child(pause_button)
	pause_button.visible = false
	_apply_settings()

func _add_section(parent: VBoxContainer, key: String) -> void:
	var label := Label.new()
	label.text = _ui(key)
	label.add_theme_font_size_override("font_size", 15)
	parent.add_child(label)

func _add_slider(parent: VBoxContainer, key: String, min_value: float, max_value: float, initial: float, step: float, callback: Callable) -> HSlider:
	var row := VBoxContainer.new()
	var label := Label.new()
	label.text = _ui(key)
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.value = initial
	slider.custom_minimum_size = Vector2(260, 28)
	slider.value_changed.connect(callback)
	row.add_child(slider)
	parent.add_child(row)
	return slider

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_BACK:
			_handle_back_request()
			get_viewport().set_input_as_handled()

func _handle_back_request() -> void:
	if not started:
		if exit_dialog and not exit_dialog.visible:
			exit_dialog.popup_centered()
		return
	if settings_panel and settings_panel.visible:
		_close_settings()
	elif pause_panel and pause_panel.visible:
		_resume_game()
	else:
		_show_pause_menu()

func _show_pause_menu() -> void:
	if not started:
		return
	get_tree().paused = true
	menu_panel.visible = false
	settings_panel.visible = false
	pause_panel.visible = true
	mobile_joystick.visible = false
	pause_button.visible = false

func _resume_game() -> void:
	pause_panel.visible = false
	settings_panel.visible = false
	menu_panel.visible = false
	get_tree().paused = false
	mobile_joystick.visible = OS.has_feature("mobile")
	pause_button.visible = true

func _return_to_title() -> void:
	# Return to a clean title state instead of leaving the paused run moving behind the menu.
	get_tree().paused = false
	started = false
	intro_active = false
	fragment_collected = false
	elder_spoken = false
	memory_door_used = false
	chapter_two = false
	echoes_found = 0
	player_hidden = false
	inside_hide_zone = false
	distraction_active = false
	creature_cooldown = false
	last_safe_position = Vector3(0, 0.1, 5)
	if player and is_instance_valid(player):
		player.set_physics_process(false)
		player.joystick = Vector2.ZERO
		player.velocity = Vector3.ZERO
		player.global_position = last_safe_position
		player.rotation = Vector3.ZERO
		if player.crouched:
			player.set_crouched(false)
		if player.camera:
			player.camera.current = false
	if enemy and is_instance_valid(enemy):
		enemy.global_position = Vector3(8, 0, -28)
	if menu_camera and is_instance_valid(menu_camera):
		menu_camera.make_current()
	menu_panel.visible = true
	pause_panel.visible = false
	settings_panel.visible = false
	mobile_joystick.visible = false
	pause_button.visible = false
	hint_label.visible = false
	crouch_button.visible = false
	distract_button.visible = false
	message_label.text = ""
	message_label.modulate.a = 1.0
	if intro_fade:
		intro_fade.visible = false
		intro_fade.color = Color(0, 0, 0, 0)

func _show_menu() -> void:
	# Fail-safe: never leave a full-screen fade covering the title screen after startup.
	if intro_fade:
		intro_fade.visible = false
		intro_fade.color = Color(0, 0, 0, 0)
	if menu_camera and is_instance_valid(menu_camera):
		menu_camera.make_current()
	elif player and player.camera:
		player.camera.make_current()
	menu_layer.layer = 10
	menu_layer.visible = true
	mobile_joystick.visible = false
	pause_button.visible = false
	menu_layer.visible = true
	menu_panel.visible = true
	settings_panel.visible = false
	get_tree().paused = false

func _show_settings() -> void:
	mobile_joystick.visible = false
	pause_button.visible = false
	settings_panel.visible = true
	menu_panel.visible = false
	pause_panel.visible = false
	if started:
		get_tree().paused = true

func _close_settings() -> void:
	settings_panel.visible = false
	if started:
		pause_panel.visible = true
		menu_panel.visible = false
		get_tree().paused = true
	else:
		menu_panel.visible = true

func _on_graphics_changed(value: int) -> void:
	settings.graphics = value
	_apply_settings()
	_save_settings()

func _on_language_changed(value: int) -> void:
	settings.language = value
	_save_settings()
	# Language changes must never restart the world or reset the player's position.
	if settings_menu_button:
		settings_menu_button.text = _ui("settings")
	if crouch_button:
		crouch_button.text = _ui("crouch")
	if distract_button:
		distract_button.text = _ui("throw")
	if hint_label:
		hint_label.text = _ui("move_hint")
	var settings_box := settings_panel.get_child(0).get_child(0) as VBoxContainer
	if settings_box and settings_box.get_child_count() >= 14:
		var section_keys := ["settings", "graphics", "language", "sound", "controls"]
		var section_indices := [0, 1, 3, 5, 9]
		for i in range(section_indices.size()):
			var label := settings_box.get_child(section_indices[i]) as Label
			if label:
				label.text = _ui(section_keys[i])
		var slider_keys := ["master", "ambience", "voices", "sensitivity", "speed"]
		var slider_indices := [6, 7, 8, 10, 11]
		for i in range(slider_indices.size()):
			var row := settings_box.get_child(slider_indices[i]) as VBoxContainer
			if row and row.get_child_count() > 0:
				(row.get_child(0) as Label).text = _ui(slider_keys[i])
		var invert := settings_box.get_child(12) as CheckButton
		if invert:
			invert.text = _ui("invert")
		var back := settings_box.get_child(13) as Button
		if back:
			back.text = _ui("back")

func _on_master_changed(value: float) -> void:
	settings.master = value
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Master"), linear_to_db(maxf(value, 0.001)))
	_save_settings()

func _on_ambience_changed(value: float) -> void:
	settings.ambience = value
	if ambience_player:
		ambience_player.volume_db = -21.0 + linear_to_db(maxf(value, 0.001))
	if wind_player:
		wind_player.volume_db = -28.0 + linear_to_db(maxf(value, 0.001))
	_save_settings()

func _on_voices_changed(value: float) -> void:
	settings.voices = value
	var idx := AudioServer.get_bus_index("Voices")
	if idx >= 0:
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(value, 0.001)))
	_save_settings()

func _on_sensitivity_changed(value: float) -> void:
	settings.sensitivity = value
	if player:
		player.touch_sensitivity = value
		player.mouse_sensitivity = value * 0.625
	_save_settings()

func _on_speed_changed(value: float) -> void:
	settings.walk_speed = value
	if player:
		player.walk_speed = value
	_save_settings()

func _on_invert_changed(value: bool) -> void:
	settings.invert_y = value
	if player:
		player.invert_look = value
	_save_settings()

func _apply_settings() -> void:
	var quality := clampi(int(settings.graphics), 0, 2)
	Engine.max_fps = [30, 45, 60][quality]
	if environment_ref:
		environment_ref.fog_density = [0.085, 0.065, 0.045][quality]
	get_viewport().scaling_3d_scale = [0.7, 0.85, 1.0][quality]
	if ambience_player:
		ambience_player.volume_db = -21.0 + linear_to_db(maxf(float(settings.ambience), 0.001))
	if wind_player:
		wind_player.volume_db = -28.0 + linear_to_db(maxf(float(settings.ambience), 0.001))
	var master_idx := AudioServer.get_bus_index("Master")
	if master_idx >= 0:
		AudioServer.set_bus_volume_db(master_idx, linear_to_db(maxf(float(settings.master), 0.001)))
	var voices_idx := AudioServer.get_bus_index("Voices")
	if voices_idx >= 0:
		AudioServer.set_bus_volume_db(voices_idx, linear_to_db(maxf(float(settings.voices), 0.001)))
	if player:
		player.touch_sensitivity = float(settings.sensitivity)
		player.mouse_sensitivity = float(settings.sensitivity) * 0.625
		player.walk_speed = float(settings.walk_speed)
		player.invert_look = bool(settings.invert_y)

func _translate_line(source: String) -> String:
	var lang := clampi(int(settings.language), 0, 5)
	var translations := {
		"There is no sky here. Only a place you have forgotten.": ["Тут немає неба. Є лише місце, яке ти забув.","Nie ma tu nieba. Jest tylko miejsce, o którym zapomniałeś.","There is no sky here. Only a place you have forgotten.","Здесь нет неба. Есть только место, которое ты забыл.","这里没有天空。只有一个你已经遗忘的地方。","ここには空がない。あるのは、君が忘れてしまった場所だけ。"],
		"A piece of something. It feels familiar. The house is waiting.": ["Уламок чогось. Він здається знайомим. Будинок чекає.","Fragment czegoś. Wydaje się znajomy. Dom czeka.","A piece of something. It feels familiar. The house is waiting.","Часть чего-то. Она кажется знакомой. Дом ждёт.","某个东西的碎片。感觉似曾相识。那栋房子正在等待。","何かのかけら。どこか懐かしい。あの家が待っている。"],
		"A voice, somewhere in the grass: “...cry...”": ["Голос десь у траві: «...cry...»","Głos gdzieś w trawie: „...cry...”","A voice, somewhere in the grass: “...cry...”","Голос где-то в траве: «...cry...»","草丛深处传来一个声音：「……cry……」","草むらのどこかから声がする。「……cry……」"],
		"You lower yourself into the grass. The world grows quiet.": ["Ти опускаєшся в траву. Світ стихає.","Opadasz w trawę. Świat cichnie.","You lower yourself into the grass. The world grows quiet.","Ты опускаешься в траву. Мир затихает.","你伏进草丛。世界安静下来。","草むらに身を沈める。世界が静かになる。"],
		"The grass parts around you.": ["Трава розступається навколо тебе.","Trawa rozstępuje się wokół ciebie.","The grass parts around you.","Трава расступается вокруг тебя.","草叶在你周围分开。","草が君の周りで分かれる。"],
		"The grass is high enough to hide you. Be still.": ["Трава достатньо висока, щоб сховати тебе. Не рухайся.","Trawa jest dość wysoka, by cię ukryć. Nie ruszaj się.","The grass is high enough to hide you. Be still.","Трава достаточно высокая, чтобы скрыть тебя. Не двигайся.","草足够高，可以藏住你。不要动。","草は身を隠すのに十分な高さだ。じっとして。"],
		"You step out of the grass. It begins to follow again.": ["Ти виходиш із трави. Воно знову починає йти за тобою.","Wychodzisz z trawy. To znów zaczyna za tobą podążać.","You step out of the grass. It begins to follow again.","Ты выходишь из травы. Оно снова начинает следовать за тобой.","你走出草丛。它又开始跟着你。","草むらから出ると、それはまた君を追い始める。"],
		"You hold your breath. The footsteps pass nearby.": ["Ти затримуєш подих. Кроки проходять зовсім поруч.","Wstrzymujesz oddech. Kroki przechodzą tuż obok.","You hold your breath. The footsteps pass nearby.","Ты затаил дыхание. Шаги проходят совсем рядом.","你屏住呼吸。脚步声从附近经过。","息を止める。足音がすぐそばを通り過ぎる。"],
		"You move again. The thing turns toward you.": ["Ти знову рухаєшся. Істота повертається до тебе.","Znów się poruszasz. Stworzenie odwraca się w twoją stronę.","You move again. The thing turns toward you.","Ты снова двигаешься. Существо поворачивается к тебе.","你再次移动。那个东西转向了你。","再び動くと、それはこちらを向く。"],
		"A stone cuts through the silence. Something follows the sound.": ["Камінь розтинає тишу. Щось іде на цей звук.","Kamień przecina ciszę. Coś podąża za dźwiękiem.","A stone cuts through the silence. Something follows the sound.","Камень разрезает тишину. Что-то идёт на звук.","一块石头打破寂静。有什么东西循声而来。","石が静寂を破る。何かがその音を追ってくる。"],
		"The key turns, though there is no lock. The world remembers you.": ["Ключ повертається, хоча замка немає. Світ тебе пам'ятає.","Klucz obraca się, choć nie ma zamka. Świat cię pamięta.","The key turns, though there is no lock. The world remembers you.","Ключ поворачивается, хотя замка нет. Мир помнит тебя.","钥匙转动了，尽管这里没有锁。这个世界还记得你。","鍵が回る。鍵穴などないのに。この世界は君を覚えている。"],
		"CHAPTER II — THE GARDEN OF ECHOES\nThree memories are missing. Find what the stones remember.": ["РОЗДІЛ II — САД ВІДЛУНЬ\nБракує трьох спогадів. Знайди те, що пам'ятають камені.","ROZDZIAŁ II — OGRÓD ECH\nBrakuje trzech wspomnień. Znajdź to, co pamiętają kamienie.","CHAPTER II — THE GARDEN OF ECHOES\nThree memories are missing. Find what the stones remember.","ГЛАВА II — САД ЭХА\nНе хватает трёх воспоминаний. Узнай, что помнят камни.","第二章——回声花园\n缺失了三段记忆。寻找石头所记得的东西。","第2章 — こだまの庭\n三つの記憶が失われている。石が覚えているものを探せ。"],
		"A cold hand touches your shoulder. The place folds shut.": ["Холодна рука торкається твого плеча. Простір згортається.","Zimna dłoń dotyka twojego ramienia. Przestrzeń się zamyka.","A cold hand touches your shoulder. The place folds shut.","Холодная рука касается твоего плеча. Пространство складывается.","一只冰冷的手碰了碰你的肩膀。空间合拢了。","冷たい手が肩に触れる。空間が閉じていく。"],
		"You are still here. It has gone back into the fog.": ["Ти все ще тут. Воно повернулося в туман.","Nadal tu jesteś. To wróciło we mgłę.","You are still here. It has gone back into the fog.","Ты всё ещё здесь. Оно вернулось в туман.","你还在这里。它已经退回雾中。","まだここにいる。それは霧の中へ戻っていった。"],
		"The old man places a small key in your hand. It is warm.": ["Він залишає щось у твоїй долоні. Воно пам'ятає твою руку.","Starzec zostawia coś na twojej dłoni. To pamięta twój dotyk.","He leaves something in your palm. It remembers your hand.","Он оставляет что-то у тебя на ладони. Оно помнит твою руку.","他把某样东西放在你掌心。它记得你的手。","老人は何かを手のひらに残す。それは君の手を覚えている。"],
		"“You don't remember anything?”": ["«Ти повернувся не з тією кількістю тіней».","„Wróciłeś z niewłaściwą liczbą cieni.”","“You came back with the wrong number of shadows.”","«Ты вернулся с неправильным числом теней».","「你带回来的影子数量不对。」","「影の数が合わないまま戻ってきたな。」"],
		"“Then find the door that has no handle.”": ["«Двері самі впізнають те, що ти забув».","„Drzwi rozpoznają to, o czym zapomniałeś.”","“The door will know what you forgot.”","«Дверь узнает то, что ты забыл».","「那扇门会认出你遗忘的东西。」","「扉は君が忘れたものを知っている。」"],
		"The door is only a dark outline. Something is still missing.": ["Двері — лише темний контур. Чогось іще бракує.","Drzwi są tylko ciemnym zarysem. Czegoś jeszcze brakuje.","The door is only a dark outline. Something is still missing.","Дверь — лишь тёмный контур. Чего-то всё ещё не хватает.","那扇门只是一道黑色轮廓。还缺少什么。","扉は暗い輪郭にすぎない。まだ何かが足りない。"],
		"An echo: a porch light in a room that no longer exists.": ["Відлуння: світло на ґанку кімнати, якої більше немає.","Echo: światło na werandzie pokoju, który już nie istnieje.","An echo: a porch light in a room that no longer exists.","Эхо: свет на крыльце комнаты, которой больше нет.","回声：一间早已不存在的房间里，门廊上的灯光。","こだま：もう存在しない部屋の、玄関灯。"],
		"An echo: someone laughing behind a closed door.": ["Відлуння: хтось сміється за зачиненими дверима.","Echo: ktoś śmieje się za zamkniętymi drzwiami.","An echo: someone laughing behind a closed door.","Эхо: кто-то смеётся за закрытой дверью.","回声：有人在紧闭的门后笑着。","こだま：閉ざされた扉の向こうで誰かが笑っている。"],
		"An echo: your own voice, asking to be let out.": ["Відлуння: твій власний голос просить випустити його.","Echo: twój własny głos prosi, by go wypuścić.","An echo: your own voice, asking to be let out.","Эхо: твой собственный голос просит выпустить его.","回声：你自己的声音，正在请求别人放你出去。","こだま：外へ出してほしいと訴える、自分自身の声。"],
		"The three echoes fit together. The garden has been waiting for this sound.": ["Три відлуння склалися докупи. Сад чекав на цей звук.","Trzy echa połączyły się. Ogród czekał na ten dźwięk.","The three echoes fit together. The garden has been waiting for this sound.","Три эха соединились. Сад ждал этого звука.","三段回声合在了一起。花园一直在等待这个声音。","三つのこだまが重なった。庭はこの音を待っていた。"],
		"The far doorway is open. Do not look back.": ["Далекі двері відчинені. Не озирайся.","Odległe drzwi są otwarte. Nie oglądaj się.","The far doorway is open. Do not look back.","Дальняя дверь открыта. Не оглядывайся.","远处的门已经打开。不要回头。","遠くの扉が開いた。振り返るな。"],
		"The doorway has no voice yet. Three echoes are missing.": ["У дверей ще немає голосу. Бракує трьох відлунь.","Przejście wciąż milczy. Brakuje trzech ech.","The doorway has no voice yet. Three echoes are missing.","У прохода пока нет голоса. Не хватает трёх эхо.","门仍然沉默。还缺少三段回声。","その扉はまだ声を持たない。三つのこだまが足りない。"],
		"Beyond the doorway, the grass is growing upside down. Your journey continues.": ["За дверима трава росте догори корінням. Твоя подорож триває.","Za drzwiami trawa rośnie do góry korzeniami. Twoja podróż trwa.","Beyond the doorway, the grass is growing upside down. Your journey continues.","За дверью трава растёт корнями вверх. Твоё путешествие продолжается.","门的另一边，草正倒着生长。你的旅程还在继续。","扉の向こうでは、草が逆さまに生えている。旅は続く。"]
	}
	if translations.has(source):
		return translations[source][lang]
	return source

func _start_game() -> void:
	if intro_fade:
		intro_fade.visible = true
		intro_fade.color = Color(0, 0, 0, 1)
	if menu_camera and is_instance_valid(menu_camera):
		menu_camera.make_current()
	if started:
		return
	started = true
	intro_active = true
	if player and player.camera_pivot:
		player.camera_pivot.rotation.y = 0.0
	mobile_joystick.visible = OS.has_feature("mobile")
	menu_panel.visible = false
	settings_panel.visible = false
	pause_panel.visible = false
	pause_button.visible = false
	hint_label.visible = false
	distract_button.visible = false
	if not OS.has_feature("mobile"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	intro_fade.visible = true
	intro_fade.color.a = 1.0
	message_label.modulate.a = 0.0
	message_label.text = _translate_line("There is no sky here. Only a place you have forgotten.")
	var fade_in := create_tween()
	fade_in.tween_property(intro_fade, "color:a", 0.0, 2.6)
	var intro_tween := create_tween()
	intro_tween.tween_property(message_label, "modulate:a", 1.0, 1.4)
	await intro_tween.finished
	await get_tree().create_timer(2.8).timeout
	message_label.text = _translate_line("A voice, somewhere in the grass: “...cry...”")
	await get_tree().create_timer(2.4).timeout
	var fade := create_tween()
	fade.tween_property(message_label, "modulate:a", 0.0, 1.5)
	await fade.finished
	# Hand over from the stable title camera only after the opening fade.
	if player and player.camera:
		player.camera.make_current()
	if menu_camera and is_instance_valid(menu_camera):
		menu_camera.current = false
	intro_fade.visible = false
	message_label.text = ""
	message_label.modulate.a = 1.0
	intro_active = false
	player.joystick = Vector2.ZERO
	player.set_physics_process(true)
	pause_button.visible = true
	hint_label.visible = true
	distract_button.visible = true
	crouch_button.visible = true

func _update_grass_streaming() -> void:
	if player == null or grass_material == null:
		return
	var center := Vector2i(
		floori(player.global_position.x / grass_chunk_size),
		floori(player.global_position.z / grass_chunk_size)
	)
	if center != last_grass_center:
		last_grass_center = center
		# Discard stale requests so the loader never builds grass far behind the player.
		grass_chunk_queue.clear()
		# Load the current patch first, then concentric rings into the fog.
		for radius in range(0, grass_chunk_radius + 1):
			for x in range(-radius, radius + 1):
				for z in range(-radius, radius + 1):
					if maxi(absi(x), absi(z)) != radius:
						continue
					var key := center + Vector2i(x, z)
					if not grass_chunks.has(key):
						grass_chunk_queue.append(key)
		# Release patches well behind the player to cap memory and draw calls.
		for key in grass_chunks.keys():
			var chunk_key: Vector2i = key
			if abs(chunk_key.x - center.x) > grass_chunk_radius + 1 or abs(chunk_key.y - center.y) > grass_chunk_radius + 1:
				var old_chunk: Node3D = grass_chunks[key]
				grass_chunks.erase(key)
				old_chunk.queue_free()
	# Build at most one patch per frame to avoid a visible loading spike.
	if not grass_chunk_queue.is_empty():
		var key: Vector2i = grass_chunk_queue.pop_front()
		if not grass_chunks.has(key):
			var chunk := Node3D.new()
			chunk.name = "GrassChunk_%d_%d" % [key.x, key.y]
			var center_pos := Vector3((float(key.x) + 0.5) * grass_chunk_size, 0.0, (float(key.y) + 0.5) * grass_chunk_size)
			chunk.position = Vector3.ZERO
			add_child(chunk)
			_add_grass(chunk, 260, center_pos, Vector2(grass_chunk_size * 0.5, grass_chunk_size * 0.5), 0.55, 1.0, 0.14, grass_material)
			grass_chunks[key] = chunk

func _build_ambient_life() -> void:
	# Tiny shy creatures: simple meshes, no navigation, collision, or shadows.
	for i in range(8):
		var home := Vector3(randf_range(-18, 18), 0.0, randf_range(-28, 12))
		if i >= 5:
			home = Vector3(randf_range(12, 38), 0.0, randf_range(-48, -28))
		var critter := Node3D.new()
		critter.name = "GrassSkitter_" + str(i)
		critter.position = home
		critter.set_meta("home", home)
		var shell := MeshInstance3D.new()
		var shell_mesh := CapsuleMesh.new()
		shell_mesh.radius = 0.13
		shell_mesh.height = 0.32
		shell.mesh = shell_mesh
		shell.position.y = 0.16
		shell.scale = Vector3(1.0, 0.8, 1.35)
		shell.material_override = _mat(Color(0.20, 0.20, 0.20))
		shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		critter.add_child(shell)
		var head := MeshInstance3D.new()
		var head_mesh := SphereMesh.new()
		head_mesh.radius = 0.105
		head.mesh = head_mesh
		head.position = Vector3(0, 0.21, -0.17)
		head.material_override = _mat(Color(0.32, 0.32, 0.32))
		head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		critter.add_child(head)
		add_child(critter)
		skitterers.append(critter)

	# Emissive fireflies use no real lights, preserving mobile performance.
	for i in range(12):
		var home := Vector3(randf_range(-22, 22), randf_range(0.7, 2.0), randf_range(-35, 10))
		if i >= 8:
			home = Vector3(randf_range(12, 38), randf_range(0.7, 2.0), randf_range(-48, -26))
		var fly := Node3D.new()
		fly.position = home
		fly.set_meta("home", home)
		fly.set_meta("phase", randf_range(0.0, TAU))
		var glow := MeshInstance3D.new()
		var orb := SphereMesh.new()
		orb.radius = 0.045
		orb.height = 0.09
		glow.mesh = orb
		var glow_mat := StandardMaterial3D.new()
		glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glow_mat.albedo_color = Color(0.82, 0.88, 0.68)
		glow_mat.emission_enabled = true
		glow_mat.emission = Color(0.68, 0.82, 0.48)
		glow_mat.emission_energy_multiplier = 1.2
		glow.material_override = glow_mat
		glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fly.add_child(glow)
		add_child(fly)
		fireflies.append(fly)

	# Pale moth-like butterflies drift around the porch and the memory garden.
	for i in range(5):
		var home := Vector3(randf_range(-5, 6), randf_range(1.0, 2.2), randf_range(-18, -8))
		if i >= 3:
			home = Vector3(randf_range(16, 34), randf_range(1.0, 2.0), randf_range(-43, -30))
		var butterfly := Node3D.new()
		butterfly.position = home
		butterfly.set_meta("home", home)
		butterfly.set_meta("phase", randf_range(0.0, TAU))
		var body := MeshInstance3D.new()
		var body_mesh := SphereMesh.new()
		body_mesh.radius = 0.035
		body.mesh = body_mesh
		body.material_override = _mat(Color(0.22, 0.22, 0.22))
		butterfly.add_child(body)
		for side in [-1.0, 1.0]:
			var wing := MeshInstance3D.new()
			var wing_mesh := SphereMesh.new()
			wing_mesh.radius = 0.11
			wing_mesh.height = 0.025
			wing.mesh = wing_mesh
			wing.position = Vector3(side * 0.09, 0.015, 0)
			wing.scale = Vector3(1.0, 1.0, 1.35)
			wing.material_override = _mat(Color(0.72, 0.72, 0.72), 0.9)
			butterfly.add_child(wing)
		add_child(butterfly)
		butterflies.append(butterfly)

func _physics_process(delta: float) -> void:
	if started and not intro_active and enemy and fragment_collected:
		_update_enemy(delta)

func _update_enemy(delta: float) -> void:
	var target := player.global_position
	if distraction_active:
		target = distraction_target
	var enemy_body := enemy as CharacterBody3D
	if enemy_body:
		var to_target := target - enemy.global_position
		to_target.y = 0.0
		var distance := to_target.length()
		if player_hidden and not distraction_active:
			enemy_body.velocity = Vector3.ZERO
		elif distance > 1.35:
			var desired := to_target.normalized()
			var space := get_world_3d().direct_space_state
			var origin := enemy.global_position + Vector3.UP * 0.9
			var probe := PhysicsRayQueryParameters3D.create(origin, origin + desired * 1.8)
			probe.exclude = [enemy_body.get_rid()]
			if not space.intersect_ray(probe).is_empty():
				var side := Vector3(-desired.z, 0.0, desired.x)
				var left_probe := PhysicsRayQueryParameters3D.create(origin, origin + side * 2.0)
				left_probe.exclude = [enemy_body.get_rid()]
				var right_probe := PhysicsRayQueryParameters3D.create(origin, origin - side * 2.0)
				right_probe.exclude = [enemy_body.get_rid()]
				var left_blocked := not space.intersect_ray(left_probe).is_empty()
				var right_blocked := not space.intersect_ray(right_probe).is_empty()
				if left_blocked and not right_blocked:
					desired = -side
				elif right_blocked and not left_blocked:
					desired = side
				else:
					desired = side
			enemy_body.velocity.x = desired.x * (1.0 if distraction_active else 0.62)
			enemy_body.velocity.z = desired.z * (1.0 if distraction_active else 0.62)
			enemy_body.move_and_slide()
			enemy.look_at(enemy.global_position + desired, Vector3.UP)
		else:
			enemy_body.velocity = Vector3.ZERO
		if not player_hidden and not distraction_active and not creature_cooldown and distance < 1.55:
			_creature_caught_player()
		var gait := sin(float(Time.get_ticks_msec()) * 0.006) * (0.32 if enemy_body.velocity.length() > 0.08 else 0.04)
		for i in range(enemy_limbs.size()):
			enemy_limbs[i].rotation.x = gait if i % 2 == 0 else -gait
		enemy.rotation.z = sin(Time.get_ticks_msec() * 0.0017) * 0.025

func _process_ambient_life(delta: float) -> void:
	var now := float(Time.get_ticks_msec()) * 0.001
	if elder_figure:
		var elder_phase := float(elder_figure.get_meta("idle_phase"))
		elder_figure.rotation.y = sin(now * 0.22 + elder_phase) * 0.045
		elder_figure.position.y = sin(now * 0.8 + elder_phase) * 0.012
		for i in range(elder_arms.size()):
			elder_arms[i].rotation.x = sin(now * 0.65 + elder_phase + float(i)) * 0.08
	var player_moving := player != null and player.velocity.length() > 0.65
	for i in range(skitterers.size()):
		var creature := skitterers[i]
		var home: Vector3 = creature.get_meta("home")
		var flee_from := player.global_position if player != null else home
		var near_player := player != null and creature.global_position.distance_to(player.global_position) < 5.5
		var near_stone := distraction_active and creature.global_position.distance_to(distraction_target) < 7.0
		if (near_player and player_moving) or near_stone:
			if near_stone:
				flee_from = distraction_target
			var away := creature.global_position - flee_from
			away.y = 0.0
			if away.length() < 0.1:
				away = Vector3.RIGHT
			var destination := creature.global_position + away.normalized() * 5.0
			creature.global_position = creature.global_position.move_toward(destination, delta * 3.2)
			creature.rotation.y = atan2(away.x, away.z)
		else:
			creature.global_position = creature.global_position.move_toward(home, delta * 0.65)
		creature.position.y = absf(sin(now * 12.0 + float(i))) * 0.035
	for i in range(fireflies.size()):
		var fly := fireflies[i]
		var home: Vector3 = fly.get_meta("home")
		var phase := float(fly.get_meta("phase"))
		fly.position = home + Vector3(sin(now * 0.7 + phase) * 0.65, sin(now * 1.4 + phase) * 0.22, cos(now * 0.6 + phase) * 0.55)
	for i in range(butterflies.size()):
		var butterfly := butterflies[i]
		var home: Vector3 = butterfly.get_meta("home")
		var phase := float(butterfly.get_meta("phase"))
		butterfly.position = home + Vector3(sin(now * 0.55 + phase) * 1.1, sin(now * 1.1 + phase) * 0.35, cos(now * 0.48 + phase) * 0.8)
		butterfly.rotation.y = sin(now * 0.55 + phase) * 0.7


func _process(delta: float) -> void:
	if player == null:
		return
	# Keep the nearby world streamed even behind the title screen.
	_update_grass_streaming()
	if mobile_joystick_knob and player:
		mobile_joystick_knob.position = Vector2(47, 47) + player.joystick * 34.0
	if not started:
		if player and player.camera_pivot:
			var menu_time := float(Time.get_ticks_msec()) * 0.001
			player.camera_pivot.rotation.y = sin(menu_time * 0.18) * 0.055
		return
	_process_ambient_life(delta)
	whisper_timer -= delta
	if whisper_timer <= 0.0:
		_play_distant_whisper()
		whisper_timer = randf_range(24.0, 39.0)
	if distraction_active:
		distraction_time -= delta
		if distraction_time <= 0.0:
			distraction_active = false
	if stone_cooldown > 0.0:
		stone_cooldown = maxf(0.0, stone_cooldown - delta)
	# Move the soft checkpoint forward while the creature is far away.
	safe_position_timer += delta
	if safe_position_timer >= 2.0:
		safe_position_timer = 0.0
		if enemy and player.global_position.distance_to(enemy.global_position) > 13.0 and not player_hidden:
			last_safe_position = player.global_position
	if not elder_spoken and player.global_position.distance_to(Vector3(1,-0.0,-12.2)) < 3.8:
		elder_spoken = true
		message_label.text = _translate_line("The old man places a small key in your hand. It is warm.")
		await get_tree().create_timer(4.0).timeout
		message_label.text = _translate_line("“You don't remember anything?”")
		await get_tree().create_timer(4.0).timeout
		message_label.text = _translate_line("“Then find the door that has no handle.”")
		await get_tree().create_timer(4.0).timeout
		message_label.text = ""


func _on_fragment_found(body: Node3D) -> void:
	if fragment_collected or body != player:
		return
	fragment_collected = true
	_play_soft_tone(660.0, 1.35, 0.14)
	_play_soft_tone(43.0, 2.8, 0.16)
	_play_distant_whisper()
	message_label.text = _translate_line("A piece of something. It feels familiar. The house is waiting.")
	if enemy:
		# The shape remains a distant presence; the sound and its slow approach announce danger.
	await get_tree().create_timer(4.0).timeout
	message_label.text = _translate_line("A voice, somewhere in the grass: “...cry...”")
	await get_tree().create_timer(4.0).timeout
	message_label.text = ""


func _on_hide_zone_entered(body: Node3D) -> void:
	if body == player:
		inside_hide_zone = true
		player_hidden = player.crouched
		message_label.text = _translate_line("The grass is high enough to hide you. Be still.")

func _on_hide_zone_exited(body: Node3D) -> void:
	if body == player:
		inside_hide_zone = false
		player_hidden = false
		message_label.text = _translate_line("You step out of the grass. It begins to follow again.")

func _toggle_crouch() -> void:
	if not started or player == null:
		return
	player.set_crouched(not player.crouched)
	player_hidden = player.crouched and inside_hide_zone
	if player.crouched:
		message_label.text = _translate_line("You lower yourself into the grass. The world grows quiet.")
	else:
		message_label.text = _translate_line("The grass parts around you.")


func _distract_enemy() -> void:
	if not started or not enemy or player_hidden or stone_cooldown > 0.0:
		return
	stone_cooldown = 2.2
	var forward := -player.global_transform.basis.z
	distraction_target = player.global_position + forward * 13.0
	distraction_target.y = 0.0
	var stone := MeshInstance3D.new()
	var stone_mesh := SphereMesh.new()
	stone_mesh.radius = 0.12
	stone_mesh.height = 0.24
	stone.mesh = stone_mesh
	stone.material_override = _mat(Color(0.18, 0.18, 0.18), 0.92, _noise_texture(0.7))
	stone.scale = Vector3(1.25, 0.72, 0.9)
	stone.rotation = Vector3(randf_range(-0.5, 0.5), randf_range(0.0, TAU), randf_range(-0.5, 0.5))
	stone.global_position = player.global_position + Vector3(0, 1.15, 0)
	add_child(stone)
	var landing := distraction_target
	var flight := create_tween()
	flight.set_trans(Tween.TRANS_QUAD)
	flight.set_ease(Tween.EASE_OUT)
	flight.tween_property(stone, "global_position", (stone.global_position + landing) * 0.5 + Vector3(0, 2.0, 0), 0.28)
	flight.set_ease(Tween.EASE_IN)
	flight.tween_property(stone, "global_position", landing, 0.34)
	flight.tween_callback(_play_soft_tone.bind(145.0, 0.32, 0.10))
	flight.tween_callback(stone.queue_free)
	distraction_active = true
	distraction_time = 6.0
	message_label.text = _translate_line("A stone cuts through the silence. Something follows the sound.")

func _on_memory_door_entered(body: Node3D) -> void:
	if body != player or memory_door_used:
		return
	if not fragment_collected or not elder_spoken:
		message_label.text = _translate_line("The door is only a dark outline. Something is still missing.")
		return
	memory_door_used = true
	_play_soft_tone(92.0, 2.2, 0.18)
	player_hidden = false
	distraction_active = false
	message_label.text = _translate_line("The key turns, though there is no lock. The world remembers you.")
	await get_tree().create_timer(3.5).timeout
	player.global_position = Vector3(24, 0.1, -34)
	last_safe_position = player.global_position
	chapter_two = true
	echoes_found = 0
	if enemy:
		enemy.global_position = Vector3(42, 0, -48)
	message_label.text = _translate_line("CHAPTER II — THE GARDEN OF ECHOES\nThree memories are missing. Find what the stones remember.")


func _build_memory_garden() -> void:
	var stone_mat := _mat(Color(0.22, 0.22, 0.22))
	var echo_mat := _mat(Color(0.82, 0.84, 0.88), 0.12)
	var positions := [Vector3(24, 0.7, -43), Vector3(35, 0.7, -34), Vector3(13, 0.7, -34)]
	for i in range(3):
		var p: Vector3 = positions[i]
		var monolith := _box(self, Vector3(1.0, 3.0, 0.7), p + Vector3(0, 1.5, 0), stone_mat)
		monolith.rotation.y = float(i) * 0.8
		var echo_area := Area3D.new()
		echo_area.name = "EchoArea_" + str(i)
		echo_area.position = p + Vector3(0, 0.9, 0)
		var echo_collision := CollisionShape3D.new()
		var echo_sphere := SphereShape3D.new()
		echo_sphere.radius = 1.5
		echo_collision.shape = echo_sphere
		echo_area.add_child(echo_collision)
		var echo_mesh := MeshInstance3D.new()
		var echo_orb := SphereMesh.new()
		echo_orb.radius = 0.2
		echo_orb.height = 0.4
		echo_mesh.mesh = echo_orb
		echo_mesh.material_override = echo_mat
		echo_area.add_child(echo_mesh)
		var glow := OmniLight3D.new()
		glow.light_color = Color(0.72, 0.78, 0.9)
		glow.light_energy = 0.55
		glow.omni_range = 4.0
		echo_area.add_child(glow)
		echo_area.body_entered.connect(_on_echo_found.bind(i))
		add_child(echo_area)
	# The exit is visible from the garden, but remains silent until all echoes are found.
	var arch_mat := _mat(Color(0.08, 0.08, 0.08))
	_box(self, Vector3(0.3, 3.8, 0.4), Vector3(22.8, 1.9, -18.5), arch_mat)
	_box(self, Vector3(0.3, 3.8, 0.4), Vector3(25.2, 1.9, -18.5), arch_mat)
	_box(self, Vector3(2.7, 0.3, 0.4), Vector3(24, 3.8, -18.5), arch_mat)
	var exit_area := Area3D.new()
	exit_area.position = Vector3(24, 1.0, -18.5)
	var exit_shape := CollisionShape3D.new()
	var exit_box := BoxShape3D.new()
	exit_box.size = Vector3(2.2, 2.8, 2.0)
	exit_shape.shape = exit_box
	exit_area.add_child(exit_shape)
	exit_area.body_entered.connect(_on_garden_exit_entered)
	add_child(exit_area)

func _on_echo_found(body: Node3D, index: int) -> void:
	if body != player or not chapter_two:
		return
	var area := get_node_or_null("EchoArea_" + str(index))
	if area == null:
		return
	area.queue_free()
	echoes_found += 1
	_play_soft_tone(440.0 + float(index) * 110.0, 1.6, 0.12)
	var lines := [
		"An echo: a porch light in a room that no longer exists.",
		"An echo: someone laughing behind a closed door.",
		"An echo: your own voice, asking to be let out."
	]
	message_label.text = _translate_line(lines[index])
	if echoes_found == 3:
		await get_tree().create_timer(3.0).timeout
		message_label.text = _translate_line("The three echoes fit together. The garden has been waiting for this sound.")
		await get_tree().create_timer(3.0).timeout
		message_label.text = _translate_line("The far doorway is open. Do not look back.")

func _on_garden_exit_entered(body: Node3D) -> void:
	if body != player:
		return
	if echoes_found < 3:
		message_label.text = _translate_line("The doorway has no voice yet. Three echoes are missing.")
		return
	message_label.text = _translate_line("Beyond the doorway, the grass is growing upside down. Your journey continues.")


func _creature_caught_player() -> void:
	if creature_cooldown:
		return
	creature_cooldown = true
	message_label.text = _translate_line("A cold hand brushes your shoulder. The path disappears.")
	player.set_physics_process(false)
	var catch_fade := create_tween()
	catch_fade.tween_property(intro_fade, "color:a", 1.0, 0.65)
	intro_fade.visible = true
	await catch_fade.finished
	player.global_position = last_safe_position
	player.velocity = Vector3.ZERO
	if enemy:
		enemy.global_position = Vector3(8, 0, -28) if not chapter_two else Vector3(42, 0, -48)
	distraction_active = false
	await get_tree().create_timer(0.9).timeout
	var return_fade := create_tween()
	return_fade.tween_property(intro_fade, "color:a", 0.0, 1.0)
	await return_fade.finished
	intro_fade.visible = false
	player.set_physics_process(true)
	message_label.text = _translate_line("You are still here. It has gone back into the fog.")
	await get_tree().create_timer(2.5).timeout
	message_label.text = ""
	creature_cooldown = false
