extends Node3D

const PlayerScript = preload("res://scripts/player.gd")
var player: CharacterBody3D
var message_label: Label
var menu_layer: CanvasLayer
var menu_panel: Control
var hint_label: Label
var fragment_collected := false
var started := false
var enemy: Node3D
var elder_spoken := false
var inside_hide_zone := false
var player_hidden := false
var distraction_active := false
var distraction_target := Vector3.ZERO
var distraction_time := 0.0
var hide_button: Button
var distract_button: Button
var memory_door_used := false
var chapter_two := false
var echoes_found := 0
var last_safe_position := Vector3(0, 0.1, 5)
var creature_cooldown := false

func _ready() -> void:
	_setup_environment()
	_build_ambience()
	_build_world()
	_build_ui()
	_show_menu()

func _setup_environment() -> void:
	var world_env := WorldEnvironment.new()
	var env := Environment.new()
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
	env.fog_density = 0.035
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
	var ambience := AudioStreamPlayer.new()
	ambience.stream = wave
	ambience.volume_db = -21.0
	ambience.autoplay = true
	add_child(ambience)

func _add_grass(parent: Node3D, count: int, center: Vector3, spread: Vector2, height_min: float, height_max: float, width: float, material: Material) -> void:
	# One MultiMesh batches hundreds of blades into a single draw call.
	var blade_mesh := BoxMesh.new()
	blade_mesh.size = Vector3(width, 0.7, width)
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
	var ground := _mat(Color(0.48, 0.48, 0.48), 1.0, _noise_texture(0.055))
	var dark := _mat(Color(0.16, 0.16, 0.16), 1.0, _noise_texture(0.08))
	var wall := _mat(Color(0.58, 0.58, 0.58), 1.0, _noise_texture(0.035))
	var roof := _mat(Color(0.25, 0.25, 0.25), 1.0, _noise_texture(0.07))
	var grass_mat := _mat(Color(0.62, 0.62, 0.62), 1.0, _noise_texture(0.12))
	_box(self, Vector3(180, 1, 180), Vector3(0, -0.55, 0), ground, true)
	# A pale, uneven-looking field of knee-high grass, batched for mobile GPUs.
	_add_grass(self, 260, Vector3.ZERO, Vector2(48, 48), 0.35, 0.85, 0.055, grass_mat)
	# A small house and a warm, isolated porch light.
	var house := Node3D.new()
	house.position = Vector3(0, 0, -13)
	add_child(house)
	_box(house, Vector3(7, 3.4, 6), Vector3(0, 1.7, 0), wall, true)
	_box(house, Vector3(7.8, 0.35, 6.8), Vector3(0, 3.55, 0), roof)
	_box(house, Vector3(1.2, 2.2, 0.18), Vector3(0, 1.1, 3.08), dark)
	_box(house, Vector3(2.5, 0.18, 2), Vector3(0, 0.9, 4.1), roof, true)
	var porch_light := OmniLight3D.new()
	porch_light.position = Vector3(0, 3.2, 3.7)
	porch_light.light_color = Color(1.0, 0.88, 0.66)
	porch_light.light_energy = 1.7
	porch_light.omni_range = 8
	house.add_child(porch_light)
	var elder := _make_figure(Color(0.30, 0.30, 0.30))
	elder.position = Vector3(1.0, 0, 4.0)
	house.add_child(elder)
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
	fragment_area.position = Vector3(2.2, 0.55, -5.0)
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
	_add_grass(self, 90, Vector3(-7, 0.35, -11), Vector2(2.2, 2.2), 0.9, 1.45, 0.09, grass_mat)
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

func _make_figure(color: Color, monster := false) -> Node3D:
	var root := Node3D.new()
	var material := _mat(color)
	var torso := MeshInstance3D.new()
	var body_mesh := CapsuleMesh.new()
	body_mesh.radius = 0.42 if monster else 0.32
	body_mesh.height = 1.65 if monster else 1.35
	torso.mesh = body_mesh
	torso.position.y = 1.0
	torso.material_override = material
	root.add_child(torso)
	var head := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.28 if monster else 0.22
	head.mesh = sphere
	head.position.y = 1.95
	head.material_override = material
	root.add_child(head)
	if monster:
		for side in [-1.0, 1.0]:
			var limb := MeshInstance3D.new()
			var limb_mesh := BoxMesh.new()
			limb_mesh.size = Vector3(0.16, 1.3, 0.18)
			limb.mesh = limb_mesh
			limb.position = Vector3(side * 0.65, 0.55, 0)
			limb.material_override = material
			root.add_child(limb)
	return root

func _build_ui() -> void:
	menu_layer = CanvasLayer.new()
	add_child(menu_layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_layer.add_child(root)
	menu_panel = root
	var title := Label.new()
	title.text = "THE LAST PUZZLE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 34)
	title.set_anchors_preset(Control.PRESET_CENTER_TOP)
	title.position = Vector2(-220, 95)
	title.size = Vector2(440, 60)
	root.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "You have been here before."
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.set_anchors_preset(Control.PRESET_CENTER_TOP)
	subtitle.position = Vector2(-220, 155)
	subtitle.size = Vector2(440, 40)
	root.add_child(subtitle)
	var start := Button.new()
	start.text = "BEGIN"
	start.custom_minimum_size = Vector2(190, 54)
	start.set_anchors_preset(Control.PRESET_CENTER)
	start.position = Vector2(-95, 10)
	start.pressed.connect(_start_game)
	root.add_child(start)
	message_label = Label.new()
	message_label.text = ""
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	message_label.position = Vector2(-280, -110)
	message_label.size = Vector2(560, 50)
	var hud := Control.new()
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_layer.add_child(hud)
	hud.add_child(message_label)
	hint_label = Label.new()
	hint_label.text = "LEFT SIDE: MOVE     RIGHT SIDE: LOOK"
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint_label.position = Vector2(-250, -42)
	hint_label.size = Vector2(500, 30)
	hint_label.add_theme_font_size_override("font_size", 14)
	hud.add_child(hint_label)
	hint_label.visible = false
	hide_button = Button.new()
	hide_button.text = "HIDE"
	hide_button.position = Vector2(22, -142)
	hide_button.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hide_button.custom_minimum_size = Vector2(112, 54)
	hide_button.pressed.connect(_toggle_hide)
	hud.add_child(hide_button)
	hide_button.visible = false
	distract_button = Button.new()
	distract_button.text = "THROW STONE"
	distract_button.position = Vector2(-154, -142)
	distract_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	distract_button.custom_minimum_size = Vector2(132, 54)
	distract_button.pressed.connect(_distract_enemy)
	hud.add_child(distract_button)
	distract_button.visible = false

func _show_menu() -> void:
	menu_layer.visible = true

func _start_game() -> void:
	started = true
	menu_panel.visible = false
	hint_label.visible = true
	distract_button.visible = true
	if not OS.has_feature("mobile"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	message_label.text = "There is no sky here. Only a place you have forgotten."
	await get_tree().create_timer(5.0).timeout
	message_label.text = ""

func _process(delta: float) -> void:
	if not started or player == null:
		return
	if distraction_active:
		distraction_time -= delta
		if distraction_time <= 0.0:
			distraction_active = false
	if enemy and fragment_collected:
		var target := player.global_position
		if distraction_active:
			target = distraction_target
		elif player_hidden:
			target = enemy.global_position
		var distance := enemy.global_position.distance_to(target)
		if distance > 1.4 and not player_hidden:
			var flat_target := target
			flat_target.y = enemy.global_position.y
			enemy.look_at(flat_target, Vector3.UP)
			enemy.global_position = enemy.global_position.move_toward(target, delta * (1.0 if distraction_active else 0.72))
		elif not player_hidden and not distraction_active and not creature_cooldown and enemy.global_position.distance_to(player.global_position) < 1.7:
			_creature_caught_player()
		enemy.rotation.z = sin(Time.get_ticks_msec() * 0.0017) * 0.025
	if not elder_spoken and player.global_position.distance_to(Vector3(1,0,-9)) < 5.0:
		elder_spoken = true
		message_label.text = "The old man places a small key in your hand. It is warm."
		await get_tree().create_timer(4.0).timeout
		message_label.text = "“You don't remember anything?”"
		await get_tree().create_timer(4.0).timeout
		message_label.text = "“Then find the door that has no handle.”"
		await get_tree().create_timer(4.0).timeout
		message_label.text = ""


func _on_fragment_found(body: Node3D) -> void:
	if fragment_collected or body != player:
		return
	fragment_collected = true
	message_label.text = "A piece of something. It feels familiar. The house is waiting."
	if enemy:
		enemy.global_position = player.global_position + Vector3(0, 0, -13)
	await get_tree().create_timer(4.0).timeout
	message_label.text = "A voice, somewhere in the grass: “...cry...”"
	await get_tree().create_timer(4.0).timeout
	message_label.text = ""


func _on_hide_zone_entered(body: Node3D) -> void:
	if body == player:
		inside_hide_zone = true
		if hide_button:
			hide_button.visible = true
		message_label.text = "The grass is high enough to hide you. Be still."

func _on_hide_zone_exited(body: Node3D) -> void:
	if body == player:
		inside_hide_zone = false
		player_hidden = false
		if hide_button:
			hide_button.visible = false
		message_label.text = "You step out of the grass. It begins to follow again."

func _toggle_hide() -> void:
	if not inside_hide_zone:
		return
	player_hidden = not player_hidden
	message_label.text = "You hold your breath. The footsteps pass nearby." if player_hidden else "You move again. The thing turns toward you."

func _distract_enemy() -> void:
	if not started or not enemy or player_hidden:
		return
	var forward := -player.global_transform.basis.z
	distraction_target = player.global_position + forward * 13.0
	distraction_target.y = 0.0
	var stone := MeshInstance3D.new()
	var stone_mesh := SphereMesh.new()
	stone_mesh.radius = 0.12
	stone_mesh.height = 0.24
	stone.mesh = stone_mesh
	stone.material_override = _mat(Color(0.18, 0.18, 0.18))
	stone.global_position = player.global_position + Vector3(0, 1.2, 0)
	add_child(stone)
	var flight := create_tween()
	flight.tween_property(stone, "global_position", distraction_target, 0.55)
	flight.tween_callback(stone.queue_free)
	distraction_active = true
	distraction_time = 6.0
	message_label.text = "A stone cuts through the silence. Something follows the sound."

func _on_memory_door_entered(body: Node3D) -> void:
	if body != player or memory_door_used:
		return
	if not fragment_collected or not elder_spoken:
		message_label.text = "The door is only a dark outline. Something is still missing."
		return
	memory_door_used = true
	player_hidden = false
	distraction_active = false
	message_label.text = "The key turns, though there is no lock. The world remembers you."
	await get_tree().create_timer(3.5).timeout
	player.global_position = Vector3(24, 0.1, -34)
	last_safe_position = player.global_position
	chapter_two = true
	echoes_found = 0
	if enemy:
		enemy.global_position = Vector3(42, 0, -48)
	message_label.text = "CHAPTER II — THE GARDEN OF ECHOES\nThree memories are missing. Find what the stones remember."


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
	var lines := [
		"An echo: a porch light in a room that no longer exists.",
		"An echo: someone laughing behind a closed door.",
		"An echo: your own voice, asking to be let out."
	]
	message_label.text = lines[index]
	if echoes_found == 3:
		await get_tree().create_timer(3.0).timeout
		message_label.text = "The three echoes fit together. The garden has been waiting for this sound."
		await get_tree().create_timer(3.0).timeout
		message_label.text = "The far doorway is open. Do not look back."

func _on_garden_exit_entered(body: Node3D) -> void:
	if body != player:
		return
	if echoes_found < 3:
		message_label.text = "The doorway has no voice yet. Three echoes are missing."
		return
	message_label.text = "Beyond the doorway, the grass is growing upside down. Your journey continues."


func _creature_caught_player() -> void:
	if creature_cooldown:
		return
	creature_cooldown = true
	message_label.text = "A cold hand touches your shoulder. The place folds shut."
	player.global_position = last_safe_position
	player.velocity = Vector3.ZERO
	if enemy:
		enemy.global_position = Vector3(8, 0, -28) if not chapter_two else Vector3(42, 0, -48)
	distraction_active = false
	await get_tree().create_timer(2.8).timeout
	message_label.text = "You are still here. It has gone back into the fog."
	await get_tree().create_timer(2.5).timeout
	message_label.text = ""
	creature_cooldown = false
