extends Node

# ============================================================
# KASUMI MOTION V8 NATURAL
#
# Sistema corporal refeito do zero.
#
# CAMADAS:
#   Pose base
#      +
#   Respiracao
#      +
#   Natural Idle
#      +
#   Reacao a voz
#      +
#   Gestos
#      =
#   Pose final
#
# NAO controla:
# - blink
# - boca
# - expressoes faciais
#
# Esses continuam no kasumi_face.gd.
# ============================================================


# ============================================================
# CONFIGURACAO GERAL
# ============================================================

@export_category("Geral")

@export var motion_enabled: bool = true

# Escala global de todos os movimentos extras.
@export_range(0.0, 2.0, 0.05)
var motion_scale: float = 1.0


# ============================================================
# RESPIRACAO
# ============================================================

@export_category("Respiracao")

@export var breathing_enabled: bool = true

@export var breathing_period: float = 5.4

@export var chest_breath_deg: float = 0.28
@export var upper_chest_breath_deg: float = 0.42

@export var neck_breath_deg: float = 0.035
@export var head_breath_deg: float = 0.045


# ============================================================
# NATURAL IDLE
# ============================================================

@export_category("Natural Idle")

@export var idle_enabled: bool = true

# Quanto tempo ela tende a permanecer quieta.
@export var idle_event_min: float = 4.0
@export var idle_event_max: float = 9.0

# Movimento maximo da cabeca.
@export var idle_head_yaw_deg: float = 4.0
@export var idle_head_pitch_deg: float = 2.0
@export var idle_head_roll_deg: float = 1.5

# Movimento maximo do torso.
@export var idle_torso_yaw_deg: float = 1.15
@export var idle_torso_pitch_deg: float = 0.65
@export var idle_torso_roll_deg: float = 0.70


# ============================================================
# FALA
# ============================================================

@export_category("Fala")

@export var voice_motion_enabled: bool = true

# Mesmo bus usado pelo lip-sync.
@export var voice_bus_name: String = "KasumiVoice"

# Ganho para transformar magnitude do Spectrum em 0..1.
# Pode ser ajustado no Inspector.
@export var voice_energy_gain: float = 75.0

@export var voice_noise_floor: float = 0.008

# Suavizacao da energia.
@export var voice_attack: float = 12.0
@export var voice_release: float = 6.0

# Movimento produzido pela fala.
@export var speech_head_pitch_deg: float = 1.65
@export var speech_head_yaw_deg: float = 0.75
@export var speech_head_roll_deg: float = 0.45

@export var speech_torso_pitch_deg: float = 0.50
@export var speech_torso_yaw_deg: float = 0.35

# Quanto um pico forte da fala precisa superar a energia anterior.
@export var emphasis_threshold: float = 0.17

# Tempo minimo entre enfases.
@export var emphasis_cooldown: float = 0.42


# ============================================================
# GESTOS
# ============================================================

@export_category("Gestos")

@export var gestures_enabled: bool = true

# Chance de uma enfase vocal gerar um pequeno gesto.
@export_range(0.0, 1.0, 0.05)
var speech_gesture_chance: float = 0.30

# Bracos deliberadamente discretos.
@export var gesture_arm_deg: float = 2.5
@export var gesture_shoulder_deg: float = 0.8


# ============================================================
# FOLLOW THROUGH
# ============================================================

@export_category("Suavidade")

# Cada regiao responde numa velocidade diferente.
# Isso impede todos os bones de chegarem juntos.

@export var head_response: float = 11.0
@export var neck_response: float = 8.0
@export var upper_response: float = 6.5
@export var chest_response: float = 5.0

@export var shoulder_response: float = 4.5
@export var arm_response: float = 3.8

# Amortecimento.
@export var damping: float = 0.78


# ============================================================
# REFERENCIAS
# ============================================================

var skeleton: Skeleton3D = null

var spectrum: AudioEffectSpectrumAnalyzerInstance = null


# ============================================================
# BONES
# ============================================================

var bone_head: int = -1
var bone_neck: int = -1

var bone_chest: int = -1
var bone_upper_chest: int = -1

var bone_left_shoulder: int = -1
var bone_right_shoulder: int = -1

var bone_left_arm: int = -1
var bone_right_arm: int = -1


# ============================================================
# POSE BASE
# ============================================================

var base_head := Quaternion.IDENTITY
var base_neck := Quaternion.IDENTITY

var base_chest := Quaternion.IDENTITY
var base_upper_chest := Quaternion.IDENTITY

var base_left_shoulder := Quaternion.IDENTITY
var base_right_shoulder := Quaternion.IDENTITY

var base_left_arm := Quaternion.IDENTITY
var base_right_arm := Quaternion.IDENTITY


# ============================================================
# ALVOS
# ============================================================

# Idle
var idle_head_target := Vector3.ZERO
var idle_torso_target := Vector3.ZERO

# Voz
var speech_head_target := Vector3.ZERO
var speech_torso_target := Vector3.ZERO

# Gestos
var gesture_head_target := Vector3.ZERO

var gesture_left_shoulder_target := Vector3.ZERO
var gesture_right_shoulder_target := Vector3.ZERO

var gesture_left_arm_target := Vector3.ZERO
var gesture_right_arm_target := Vector3.ZERO


# ============================================================
# POSES SUAVIZADAS
# ============================================================

var current_head := Vector3.ZERO
var current_neck := Vector3.ZERO

var current_chest := Vector3.ZERO
var current_upper := Vector3.ZERO

var current_left_shoulder := Vector3.ZERO
var current_right_shoulder := Vector3.ZERO

var current_left_arm := Vector3.ZERO
var current_right_arm := Vector3.ZERO


# ============================================================
# VELOCIDADES DAS MOLAS
# ============================================================

var velocity_head := Vector3.ZERO
var velocity_neck := Vector3.ZERO

var velocity_chest := Vector3.ZERO
var velocity_upper := Vector3.ZERO

var velocity_left_shoulder := Vector3.ZERO
var velocity_right_shoulder := Vector3.ZERO

var velocity_left_arm := Vector3.ZERO
var velocity_right_arm := Vector3.ZERO


# ============================================================
# ESTADO
# ============================================================

var breathing_time: float = 0.0

var idle_timer: float = 0.0
var idle_hold_timer: float = 0.0

var voice_energy: float = 0.0
var previous_voice_energy: float = 0.0

var speech_phase: float = 0.0
var speech_direction: float = 0.0

var emphasis_timer: float = 0.0

var gesture_timer: float = 0.0
var gesture_returning: bool = false

var falando: bool = false

var emotion_name: String = "neutral"
var emotion_strength: float = 0.0


# ============================================================
# READY
# ============================================================

func _ready() -> void:
	randomize()

	skeleton = _find_skeleton(
		get_tree().current_scene
	)

	if skeleton == null:
		push_error(
			"KASUMI V8 | GeneralSkeleton nao encontrado"
		)
		return

	_cache_bones()
	_cache_base_pose()

	_setup_spectrum()

	_reset_idle_timer()

	print("================================")
	print("KASUMI MOTION V8 NATURAL")
	print("SKELETON: ", skeleton.get_path())
	print("HEAD: ", bone_head)
	print("NECK: ", bone_neck)
	print("CHEST: ", bone_chest)
	print("UPPER CHEST: ", bone_upper_chest)
	print("LEFT ARM: ", bone_left_arm)
	print("RIGHT ARM: ", bone_right_arm)

	if spectrum != null:
		print("VOICE SPECTRUM: OK")
	else:
		print("VOICE SPECTRUM: NAO ENCONTRADO")

	print("================================")


# ============================================================
# PROCESS
# ============================================================

func _process(delta: float) -> void:
	if skeleton == null:
		return

	if not motion_enabled:
		return

	breathing_time += delta
	speech_phase += delta

	if emphasis_timer > 0.0:
		emphasis_timer -= delta

	_update_voice(delta)
	_update_idle(delta)
	_update_gesture(delta)

	_build_targets(delta)
	_update_springs(delta)

	_apply_pose()


# ============================================================
# SKELETON
# ============================================================

func _find_skeleton(
	node: Node
) -> Skeleton3D:

	if node is Skeleton3D:
		var candidate := node as Skeleton3D

		if (
			candidate.find_bone("Head") >= 0
			and candidate.find_bone("Hips") >= 0
		):
			return candidate

	for child in node.get_children():
		var result := _find_skeleton(child)

		if result != null:
			return result

	return null


func _cache_bones() -> void:
	bone_head = skeleton.find_bone("Head")
	bone_neck = skeleton.find_bone("Neck")

	bone_chest = skeleton.find_bone("Chest")
	bone_upper_chest = skeleton.find_bone("UpperChest")

	bone_left_shoulder = skeleton.find_bone(
		"LeftShoulder"
	)

	bone_right_shoulder = skeleton.find_bone(
		"RightShoulder"
	)

	bone_left_arm = skeleton.find_bone(
		"LeftUpperArm"
	)

	bone_right_arm = skeleton.find_bone(
		"RightUpperArm"
	)


func _cache_base_pose() -> void:
	base_head = _get_pose(bone_head)
	base_neck = _get_pose(bone_neck)

	base_chest = _get_pose(bone_chest)
	base_upper_chest = _get_pose(
		bone_upper_chest
	)

	base_left_shoulder = _get_pose(
		bone_left_shoulder
	)

	base_right_shoulder = _get_pose(
		bone_right_shoulder
	)

	base_left_arm = _get_pose(
		bone_left_arm
	)

	base_right_arm = _get_pose(
		bone_right_arm
	)


func _get_pose(index: int) -> Quaternion:
	if index < 0:
		return Quaternion.IDENTITY

	return skeleton.get_bone_pose_rotation(
		index
	)


# ============================================================
# SPECTRUM
# ============================================================

func _setup_spectrum() -> void:
	var bus_index := AudioServer.get_bus_index(
		voice_bus_name
	)

	if bus_index < 0:
		push_warning(
			"KASUMI V8 | Bus "
			+ voice_bus_name
			+ " nao encontrado"
		)
		return

	for i in range(
		AudioServer.get_bus_effect_count(
			bus_index
		)
	):
		var effect := AudioServer.get_bus_effect(
			bus_index,
			i
		)

		if effect is AudioEffectSpectrumAnalyzer:
			spectrum = AudioServer.get_bus_effect_instance(
				bus_index,
				i
			)

			return


# ============================================================
# ENERGIA DA VOZ
# ============================================================

func _get_voice_energy() -> float:
	if spectrum == null:
		return 0.0

	var magnitude := spectrum.get_magnitude_for_frequency_range(
		80.0,
		8000.0,
		AudioEffectSpectrumAnalyzerInstance.MAGNITUDE_MAX
	)

	var raw: float = max(
		magnitude.x,
		magnitude.y
	)

	if raw < voice_noise_floor:
		return 0.0

	return clamp(
		raw * voice_energy_gain,
		0.0,
		1.0
	)


func _update_voice(delta: float) -> void:
	if not voice_motion_enabled:
		voice_energy = 0.0
		falando = false
		return

	var raw_energy := _get_voice_energy()

	var speed := voice_release

	if raw_energy > voice_energy:
		speed = voice_attack

	voice_energy = lerpf(
		voice_energy,
		raw_energy,
		1.0 - exp(-speed * delta)
	)

	var was_speaking := falando

	falando = voice_energy > 0.025

	if falando != was_speaking:
		if falando:
			print(
				"KASUMI V8 | FALANDO"
			)
		else:
			print(
				"KASUMI V8 | IDLE"
			)

	# Detecta uma subida forte de energia.
	var energy_jump := (
		voice_energy
		- previous_voice_energy
	)

	if (
		falando
		and energy_jump > emphasis_threshold
		and emphasis_timer <= 0.0
	):
		_voice_emphasis()

		emphasis_timer = emphasis_cooldown

	previous_voice_energy = voice_energy


# ============================================================
# MOVIMENTO DA FALA
# ============================================================

func _build_speech_motion() -> void:
	if not falando:
		speech_head_target = speech_head_target.lerp(
			Vector3.ZERO,
			0.15
		)

		speech_torso_target = speech_torso_target.lerp(
			Vector3.ZERO,
			0.10
		)

		return

	var e := voice_energy

	# Frequencias diferentes evitam um unico balanco
	# sincronizado em todos os eixos.

	var pitch_wave := sin(
		speech_phase * 5.1
	)

	var yaw_wave := sin(
		speech_phase * 2.15 + 1.3
	)

	var roll_wave := sin(
		speech_phase * 1.65 + 0.4
	)

	# A energia da voz determina a amplitude.
	speech_head_target.x = deg_to_rad(
		speech_head_pitch_deg
		* pitch_wave
		* e
	)

	speech_head_target.y = deg_to_rad(
		speech_head_yaw_deg
		* yaw_wave
		* e
	)

	speech_head_target.z = deg_to_rad(
		speech_head_roll_deg
		* roll_wave
		* e
	)

	# Torso acompanha menos e mais lentamente.
	speech_torso_target.x = deg_to_rad(
		speech_torso_pitch_deg
		* sin(speech_phase * 2.0 + 0.8)
		* e
	)

	speech_torso_target.y = deg_to_rad(
		speech_torso_yaw_deg
		* sin(speech_phase * 1.25)
		* e
	)


# ============================================================
# ENFASE VOCAL
# ============================================================

func _voice_emphasis() -> void:
	# Pequeno aceno.
	gesture_head_target.x += deg_to_rad(
		randf_range(
			0.7,
			1.6
		)
	)

	gesture_timer = randf_range(
		0.22,
		0.38
	)

	gesture_returning = false

	if (
		gestures_enabled
		and randf() < speech_gesture_chance
	):
		_start_arm_gesture()


# ============================================================
# NATURAL IDLE
# ============================================================

func _reset_idle_timer() -> void:
	idle_timer = randf_range(
		idle_event_min,
		idle_event_max
	)


func _update_idle(delta: float) -> void:
	if not idle_enabled:
		idle_head_target = Vector3.ZERO
		idle_torso_target = Vector3.ZERO
		return

	# Durante fala, nao inicia uma nova mudanca grande
	# de postura.
	if falando:
		return

	if idle_hold_timer > 0.0:
		idle_hold_timer -= delta

		if idle_hold_timer <= 0.0:
			# Retorna ao centro lentamente.
			idle_head_target = Vector3.ZERO
			idle_torso_target = Vector3.ZERO

			_reset_idle_timer()

		return

	idle_timer -= delta

	if idle_timer <= 0.0:
		_start_idle_event()


func _start_idle_event() -> void:
	# Em vez de sortear 3 eixos independentes,
	# escolhe um COMPORTAMENTO.

	var event := randi_range(0, 3)

	match event:

		# Pequena virada de cabeca.
		0:
			var side := (
				-1.0
				if randf() < 0.5
				else 1.0
			)

			idle_head_target = Vector3(
				deg_to_rad(
					randf_range(-0.4, 0.7)
				),
				deg_to_rad(
					randf_range(1.8, idle_head_yaw_deg)
					* side
				),
				deg_to_rad(
					randf_range(0.2, 0.7)
					* -side
				)
			)

			idle_torso_target = Vector3(
				0.0,
				idle_head_target.y * 0.18,
				0.0
			)


		# Leve inclinacao.
		1:
			var side := (
				-1.0
				if randf() < 0.5
				else 1.0
			)

			idle_head_target = Vector3(
				deg_to_rad(
					randf_range(-0.4, 0.5)
				),
				0.0,
				deg_to_rad(
					randf_range(
						0.5,
						idle_head_roll_deg
					)
					* side
				)
			)

			idle_torso_target = Vector3(
				0.0,
				0.0,
				idle_head_target.z * 0.18
			)


		# Pequeno ajuste de postura.
		2:
			var side := randf_range(
				-1.0,
				1.0
			)

			idle_head_target = Vector3(
				deg_to_rad(
					randf_range(-0.5, 0.5)
				),
				deg_to_rad(
					side * 0.7
				),
				0.0
			)

			idle_torso_target = Vector3(
				deg_to_rad(
					randf_range(
						-idle_torso_pitch_deg,
						idle_torso_pitch_deg
					)
				),
				deg_to_rad(
					side
					* idle_torso_yaw_deg
				),
				deg_to_rad(
					randf_range(
						-idle_torso_roll_deg,
						idle_torso_roll_deg
					)
					* 0.4
				)
			)


		# Quase nenhum movimento.
		# Importante para ela nao parecer inquieta.
		3:
			idle_head_target = Vector3(
				deg_to_rad(
					randf_range(-0.35, 0.35)
				),
				deg_to_rad(
					randf_range(-0.55, 0.55)
				),
				deg_to_rad(
					randf_range(-0.25, 0.25)
				)
			)

			idle_torso_target = Vector3.ZERO


	idle_hold_timer = randf_range(
		1.2,
		3.2
	)


# ============================================================
# GESTO DE BRACO
# ============================================================

func _start_arm_gesture() -> void:
	var use_left := randf() < 0.5

	var amount := deg_to_rad(
		randf_range(
			gesture_arm_deg * 0.55,
			gesture_arm_deg
		)
	)

	var shoulder_amount := deg_to_rad(
		randf_range(
			gesture_shoulder_deg * 0.45,
			gesture_shoulder_deg
		)
	)

	if use_left:
		gesture_left_arm_target = Vector3(
			-amount,
			amount * 0.12,
			-amount * 0.22
		)

		gesture_left_shoulder_target = Vector3(
			-shoulder_amount,
			0.0,
			-shoulder_amount * 0.30
		)

	else:
		gesture_right_arm_target = Vector3(
			-amount,
			-amount * 0.12,
			amount * 0.22
		)

		gesture_right_shoulder_target = Vector3(
			-shoulder_amount,
			0.0,
			shoulder_amount * 0.30
		)

	gesture_timer = randf_range(
		0.35,
		0.60
	)

	gesture_returning = false


func _update_gesture(delta: float) -> void:
	if gesture_timer > 0.0:
		gesture_timer -= delta

		if gesture_timer <= 0.0:
			gesture_returning = true

	if gesture_returning:
		var return_speed := (
			1.0 - exp(-5.0 * delta)
		)

		gesture_head_target = (
			gesture_head_target.lerp(
				Vector3.ZERO,
				return_speed
			)
		)

		gesture_left_shoulder_target = (
			gesture_left_shoulder_target.lerp(
				Vector3.ZERO,
				return_speed
			)
		)

		gesture_right_shoulder_target = (
			gesture_right_shoulder_target.lerp(
				Vector3.ZERO,
				return_speed
			)
		)

		gesture_left_arm_target = (
			gesture_left_arm_target.lerp(
				Vector3.ZERO,
				return_speed
			)
		)

		gesture_right_arm_target = (
			gesture_right_arm_target.lerp(
				Vector3.ZERO,
				return_speed
			)
		)

		if (
			gesture_head_target.length() < 0.001
			and gesture_left_arm_target.length() < 0.001
			and gesture_right_arm_target.length() < 0.001
		):
			gesture_returning = false


# ============================================================
# CONSTRUCAO DOS TARGETS
# ============================================================

func _build_targets(_delta: float) -> void:
	_build_speech_motion()


# ============================================================
# RESPIRACAO
# ============================================================

func _breathing_value() -> float:
	if not breathing_enabled:
		return 0.0

	if breathing_period <= 0.0:
		return 0.0

	var phase := (
		breathing_time
		/ breathing_period
	)

	var wave := sin(
		phase * TAU
	)

	# Inspiracao e expiracao levemente diferentes.
	if wave >= 0.0:
		return pow(
			wave,
			0.85
		)

	return -pow(
		abs(wave),
		1.18
	)


# ============================================================
# TARGET FINAL DE CADA REGIAO
# ============================================================

func _target_head() -> Vector3:
	var result := (
		idle_head_target
		+ speech_head_target
		+ gesture_head_target
	)

	return result * motion_scale


func _target_neck() -> Vector3:
	var head := _target_head()

	return Vector3(
		head.x * 0.28,
		head.y * 0.38,
		head.z * 0.42
	)


func _target_torso() -> Vector3:
	return (
		idle_torso_target
		+ speech_torso_target
	) * motion_scale


# ============================================================
# MOLAS / FOLLOW THROUGH
# ============================================================

func _spring_vector(
	current: Vector3,
	velocity: Vector3,
	target: Vector3,
	response: float,
	delta: float
) -> Array:

	# Spring criticamente amortecida aproximada.
	var force := (
		target - current
	) * response * response

	velocity += force * delta

	var decay := exp(
		-response
		* damping
		* delta
	)

	velocity *= decay

	current += velocity * delta

	return [
		current,
		velocity
	]


func _update_springs(delta: float) -> void:
	var result: Array


	# HEAD
	result = _spring_vector(
		current_head,
		velocity_head,
		_target_head(),
		head_response,
		delta
	)

	current_head = result[0]
	velocity_head = result[1]


	# NECK - propositalmente mais lento.
	result = _spring_vector(
		current_neck,
		velocity_neck,
		_target_neck(),
		neck_response,
		delta
	)

	current_neck = result[0]
	velocity_neck = result[1]


	var torso := _target_torso()


	# UPPER CHEST
	result = _spring_vector(
		current_upper,
		velocity_upper,
		torso,
		upper_response,
		delta
	)

	current_upper = result[0]
	velocity_upper = result[1]


	# CHEST
	result = _spring_vector(
		current_chest,
		velocity_chest,
		torso * 0.45,
		chest_response,
		delta
	)

	current_chest = result[0]
	velocity_chest = result[1]


	# SHOULDERS
	result = _spring_vector(
		current_left_shoulder,
		velocity_left_shoulder,
		gesture_left_shoulder_target,
		shoulder_response,
		delta
	)

	current_left_shoulder = result[0]
	velocity_left_shoulder = result[1]


	result = _spring_vector(
		current_right_shoulder,
		velocity_right_shoulder,
		gesture_right_shoulder_target,
		shoulder_response,
		delta
	)

	current_right_shoulder = result[0]
	velocity_right_shoulder = result[1]


	# ARMS
	result = _spring_vector(
		current_left_arm,
		velocity_left_arm,
		gesture_left_arm_target,
		arm_response,
		delta
	)

	current_left_arm = result[0]
	velocity_left_arm = result[1]


	result = _spring_vector(
		current_right_arm,
		velocity_right_arm,
		gesture_right_arm_target,
		arm_response,
		delta
	)

	current_right_arm = result[0]
	velocity_right_arm = result[1]


# ============================================================
# APLICAR NO SKELETON
# ============================================================

func _apply_pose() -> void:
	var breath := _breathing_value()

	var head_final := current_head

	head_final.x += deg_to_rad(
		head_breath_deg
		* breath
	)

	var neck_final := current_neck

	neck_final.x += deg_to_rad(
		neck_breath_deg
		* breath
	)


	var chest_final := current_chest

	chest_final.x += deg_to_rad(
		chest_breath_deg
		* breath
	)


	var upper_final := current_upper

	upper_final.x += deg_to_rad(
		upper_chest_breath_deg
		* breath
	)


	_set_pose(
		bone_head,
		base_head,
		head_final
	)

	_set_pose(
		bone_neck,
		base_neck,
		neck_final
	)

	_set_pose(
		bone_chest,
		base_chest,
		chest_final
	)

	_set_pose(
		bone_upper_chest,
		base_upper_chest,
		upper_final
	)


	_set_pose(
		bone_left_shoulder,
		base_left_shoulder,
		current_left_shoulder
	)

	_set_pose(
		bone_right_shoulder,
		base_right_shoulder,
		current_right_shoulder
	)

	_set_pose(
		bone_left_arm,
		base_left_arm,
		current_left_arm
	)

	_set_pose(
		bone_right_arm,
		base_right_arm,
		current_right_arm
	)


func _set_pose(
	index: int,
	base: Quaternion,
	offset: Vector3
) -> void:

	if index < 0:
		return

	var extra := Quaternion.from_euler(
		offset
	)

	skeleton.set_bone_pose_rotation(
		index,
		base * extra
	)


# ============================================================
# API PARA O CEREBRO / EMOCOES
# ============================================================

func set_emotion(
	emotion: String,
	strength: float = 1.0
) -> void:

	emotion_name = emotion.to_lower()

	emotion_strength = clamp(
		strength,
		0.0,
		1.0
	)


func trigger_gesture(
	gesture: String
) -> void:

	if not gestures_enabled:
		return

	match gesture.to_lower():

		"nod":
			gesture_head_target.x = deg_to_rad(
				1.8
			)

			gesture_timer = 0.35
			gesture_returning = false


		"tilt":
			var side := (
				-1.0
				if randf() < 0.5
				else 1.0
			)

			gesture_head_target.z = deg_to_rad(
				1.6 * side
			)

			gesture_timer = 0.55
			gesture_returning = false


		"emphasis":
			_voice_emphasis()


		"arm":
			_start_arm_gesture()


		"neutral":
			gesture_head_target = Vector3.ZERO

			gesture_left_shoulder_target = (
				Vector3.ZERO
			)

			gesture_right_shoulder_target = (
				Vector3.ZERO
			)

			gesture_left_arm_target = Vector3.ZERO
			gesture_right_arm_target = Vector3.ZERO

			gesture_returning = true
