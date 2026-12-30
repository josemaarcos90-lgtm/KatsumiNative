extends Node

# ============================================================
# KASUMI MOTION CONTROLLER V5.3
#
# - Procura automaticamente o Skeleton3D
# - Respiracao suave
# - Movimento suave dos ombros/bracos
# - Mudancas voluntarias de postura
# - SpringBone continua independente
# ============================================================


# ============================================================
# CONFIGURACAO
# ============================================================

@export_category("Geral")
@export var ativo := true


@export_category("Respiracao")
@export var respiracao_periodo := 4.8

@export var respiracao_chest := 0.28
@export var respiracao_upper := 0.48
@export var respiracao_neck := 0.05
@export var respiracao_head := 0.07


@export_category("Bracos")
@export var bracos_ativos := true

@export var braco_movimento := 0.32
@export var ombro_movimento := 0.16

@export var braco_esquerdo_periodo := 7.7
@export var braco_direito_periodo := 8.6

@export var ombro_esquerdo_periodo := 9.2
@export var ombro_direito_periodo := 10.1


@export_category("Mudanca de postura")
@export var poses_ativas := true

@export var pausa_min := 5.0
@export var pausa_max := 10.0

@export var movimento_min := 1.8
@export var movimento_max := 3.2

@export var yaw_max := 3.0
@export var pitch_max := 1.6
@export var roll_max := 1.3


# ============================================================
# SKELETON
# ============================================================

var skeleton: Skeleton3D

var head_id := -1
var neck_id := -1

var upper_chest_id := -1
var chest_id := -1

var left_shoulder_id := -1
var right_shoulder_id := -1

var left_arm_id := -1
var right_arm_id := -1


# ============================================================
# ROTACOES ORIGINAIS
# ============================================================

var head_base := Quaternion.IDENTITY
var neck_base := Quaternion.IDENTITY

var upper_base := Quaternion.IDENTITY
var chest_base := Quaternion.IDENTITY

var left_shoulder_base := Quaternion.IDENTITY
var right_shoulder_base := Quaternion.IDENTITY

var left_arm_base := Quaternion.IDENTITY
var right_arm_base := Quaternion.IDENTITY


# ============================================================
# ESTADO
# ============================================================

var tempo := 0.0

var pose_inicio := Vector3.ZERO
var pose_destino := Vector3.ZERO
var pose_atual := Vector3.ZERO

var tempo_movimento := 0.0
var duracao_movimento := 2.0

var tempo_pausa := 3.0

var movimentando := false

const TAU_F := PI * 2.0


# ============================================================
# READY
# ============================================================

func _ready() -> void:

	# Procura automaticamente o esqueleto correto.
	skeleton = _procurar_skeleton(
		get_tree().current_scene
	)

	if skeleton == null:
		push_error(
			"KASUMI V5.3 | Skeleton humano nao encontrado"
		)
		return


	# --------------------------------------------------------
	# Bones principais
	# --------------------------------------------------------

	head_id = skeleton.find_bone("Head")
	neck_id = skeleton.find_bone("Neck")

	upper_chest_id = skeleton.find_bone(
		"UpperChest"
	)

	chest_id = skeleton.find_bone(
		"Chest"
	)


	# --------------------------------------------------------
	# Ombros
	# --------------------------------------------------------

	left_shoulder_id = skeleton.find_bone(
		"LeftShoulder"
	)

	right_shoulder_id = skeleton.find_bone(
		"RightShoulder"
	)


	# --------------------------------------------------------
	# Bracos
	# --------------------------------------------------------

	left_arm_id = skeleton.find_bone(
		"LeftUpperArm"
	)

	right_arm_id = skeleton.find_bone(
		"RightUpperArm"
	)


	# --------------------------------------------------------
	# Verificacao
	# --------------------------------------------------------

	if head_id < 0:
		push_error(
			"KASUMI V5.3 | Head nao encontrado"
		)
		return

	if neck_id < 0:
		push_error(
			"KASUMI V5.3 | Neck nao encontrado"
		)
		return


	# --------------------------------------------------------
	# Guardar rotacoes originais
	# --------------------------------------------------------

	head_base = skeleton.get_bone_pose_rotation(
		head_id
	)

	neck_base = skeleton.get_bone_pose_rotation(
		neck_id
	)


	if upper_chest_id >= 0:
		upper_base = skeleton.get_bone_pose_rotation(
			upper_chest_id
		)


	if chest_id >= 0:
		chest_base = skeleton.get_bone_pose_rotation(
			chest_id
		)


	if left_shoulder_id >= 0:
		left_shoulder_base = skeleton.get_bone_pose_rotation(
			left_shoulder_id
		)


	if right_shoulder_id >= 0:
		right_shoulder_base = skeleton.get_bone_pose_rotation(
			right_shoulder_id
		)


	if left_arm_id >= 0:
		left_arm_base = skeleton.get_bone_pose_rotation(
			left_arm_id
		)


	if right_arm_id >= 0:
		right_arm_base = skeleton.get_bone_pose_rotation(
			right_arm_id
		)


	tempo_pausa = randf_range(
		2.5,
		5.0
	)


	print("==============================")
	print("KASUMI MOTION V5.3")
	print("==============================")

	print(
		"Skeleton: ",
		skeleton.get_path()
	)

	print("Head: ", head_id)
	print("Neck: ", neck_id)

	print("Chest: ", chest_id)
	print("UpperChest: ", upper_chest_id)

	print(
		"LeftShoulder: ",
		left_shoulder_id
	)

	print(
		"RightShoulder: ",
		right_shoulder_id
	)

	print(
		"LeftUpperArm: ",
		left_arm_id
	)

	print(
		"RightUpperArm: ",
		right_arm_id
	)

	print("==============================")


# ============================================================
# PROCESS
# ============================================================

func _process(delta: float) -> void:

	if not ativo:
		return

	if skeleton == null:
		return

	tempo += delta


	# --------------------------------------------------------
	# Movimento voluntario
	# --------------------------------------------------------

	if poses_ativas:

		if movimentando:
			_processar_movimento(
				delta
			)

		else:
			_processar_pausa(
				delta
			)


	# --------------------------------------------------------
	# Respiracao
	# --------------------------------------------------------

	var respiracao := _calcular_respiracao()


	# --------------------------------------------------------
	# Corpo
	# --------------------------------------------------------

	_aplicar_corpo(
		respiracao
	)


	# --------------------------------------------------------
	# Bracos
	# --------------------------------------------------------

	_aplicar_bracos(
		respiracao
	)


# ============================================================
# RESPIRACAO
# ============================================================

func _calcular_respiracao() -> float:

	var principal := sin(
		(
			tempo
			/ respiracao_periodo
		)
		* TAU_F
	)


	var secundaria := sin(
		(
			tempo
			/ (
				respiracao_periodo
				* 2.0
			)
		)
		* TAU_F
		+ 0.65
	)


	return (
		principal * 0.86
		+ secundaria * 0.14
	)


# ============================================================
# CORPO
# ============================================================

func _aplicar_corpo(
	respiracao: float
) -> void:


	# --------------------------------------------------------
	# Chest
	# --------------------------------------------------------

	if chest_id >= 0:

		var movimento := Vector3(
			deg_to_rad(
				respiracao
				* respiracao_chest
			),

			pose_atual.y * 0.025,

			pose_atual.z * 0.025
		)

		_aplicar_bone(
			chest_id,
			chest_base,
			movimento
		)


	# --------------------------------------------------------
	# UpperChest
	# --------------------------------------------------------

	if upper_chest_id >= 0:

		var movimento := Vector3(
			deg_to_rad(
				respiracao
				* respiracao_upper
			)
			+ pose_atual.x * 0.06,

			pose_atual.y * 0.07,

			pose_atual.z * 0.08
		)

		_aplicar_bone(
			upper_chest_id,
			upper_base,
			movimento
		)


	# --------------------------------------------------------
	# Neck
	# --------------------------------------------------------

	var neck_motion := Vector3(
		deg_to_rad(
			respiracao
				* respiracao_neck
		)
		+ pose_atual.x * 0.22,

		pose_atual.y * 0.22,

		pose_atual.z * 0.22
	)


	_aplicar_bone(
		neck_id,
		neck_base,
		neck_motion
	)


	# --------------------------------------------------------
	# Head
	# --------------------------------------------------------

	var head_motion := Vector3(
		pose_atual.x
		+ deg_to_rad(
			respiracao
				* respiracao_head
		),

		pose_atual.y,

		pose_atual.z
	)


	_aplicar_bone(
		head_id,
		head_base,
		head_motion
	)


# ============================================================
# BRACOS / OMBROS
# ============================================================

func _aplicar_bracos(
	respiracao: float
) -> void:

	if not bracos_ativos:
		return


	# --------------------------------------------------------
	# Cada lado tem seu proprio ritmo.
	# --------------------------------------------------------

	var left_arm_wave := sin(
		(
			tempo
			/ braco_esquerdo_periodo
		)
		* TAU_F
		+ 0.4
	)


	var right_arm_wave := sin(
		(
			tempo
			/ braco_direito_periodo
		)
		* TAU_F
		+ 2.1
	)


	var left_shoulder_wave := sin(
		(
			tempo
			/ ombro_esquerdo_periodo
		)
		* TAU_F
		+ 1.0
	)


	var right_shoulder_wave := sin(
		(
			tempo
			/ ombro_direito_periodo
		)
		* TAU_F
		+ 2.8
	)


	# ========================================================
	# OMBRO ESQUERDO
	# ========================================================

	if left_shoulder_id >= 0:

		var movimento := Vector3(
			deg_to_rad(
				left_shoulder_wave
					* ombro_movimento
			),

			deg_to_rad(
				respiracao * 0.05
			),

			deg_to_rad(
				left_shoulder_wave
					* ombro_movimento
					* 0.35
			)
		)


		_aplicar_bone(
			left_shoulder_id,
			left_shoulder_base,
			movimento
		)


	# ========================================================
	# OMBRO DIREITO
	# ========================================================

	if right_shoulder_id >= 0:

		var movimento := Vector3(
			deg_to_rad(
				right_shoulder_wave
					* ombro_movimento
			),

			deg_to_rad(
				-respiracao * 0.04
			),

			deg_to_rad(
				-right_shoulder_wave
					* ombro_movimento
					* 0.35
			)
		)


		_aplicar_bone(
			right_shoulder_id,
			right_shoulder_base,
			movimento
		)


	# ========================================================
	# BRACO ESQUERDO
	# ========================================================

	if left_arm_id >= 0:

		var movimento := Vector3(
			deg_to_rad(
				left_arm_wave
					* braco_movimento
			),

			deg_to_rad(
				left_arm_wave
					* braco_movimento
					* 0.22
			),

			deg_to_rad(
				left_arm_wave
					* braco_movimento
					* 0.30
			)
		)


		_aplicar_bone(
			left_arm_id,
			left_arm_base,
			movimento
		)


	# ========================================================
	# BRACO DIREITO
	# ========================================================

	if right_arm_id >= 0:

		var movimento := Vector3(
			deg_to_rad(
				right_arm_wave
					* braco_movimento
			),

			deg_to_rad(
				-right_arm_wave
					* braco_movimento
					* 0.22
			),

			deg_to_rad(
				-right_arm_wave
					* braco_movimento
					* 0.30
			)
		)


		_aplicar_bone(
			right_arm_id,
			right_arm_base,
			movimento
		)


# ============================================================
# PAUSA ENTRE POSTURAS
# ============================================================

func _processar_pausa(
	delta: float
) -> void:

	tempo_pausa -= delta

	if tempo_pausa <= 0.0:
		_iniciar_novo_movimento()


# ============================================================
# INICIAR MOVIMENTO VOLUNTARIO
# ============================================================

func _iniciar_novo_movimento() -> void:

	pose_inicio = pose_atual

	pose_destino = _escolher_pose()

	tempo_movimento = 0.0


	duracao_movimento = randf_range(
		movimento_min,
		movimento_max
	)


	movimentando = true


# ============================================================
# TRANSICAO
# ============================================================

func _processar_movimento(
	delta: float
) -> void:

	tempo_movimento += delta


	var t := clampf(
		tempo_movimento
			/ duracao_movimento,
		0.0,
		1.0
	)


	# Smootherstep
	#
	# Comeca devagar,
	# acelera no meio,
	# desacelera no final.

	var suave := (
		t * t * t
		* (
			t
			* (
				t * 6.0
				- 15.0
			)
			+ 10.0
		)
	)


	pose_atual = pose_inicio.lerp(
		pose_destino,
		suave
	)


	if t >= 1.0:

		pose_atual = pose_destino

		movimentando = false


		tempo_pausa = randf_range(
			pausa_min,
			pausa_max
		)


# ============================================================
# ESCOLHER POSTURA
# ============================================================

func _escolher_pose() -> Vector3:

	var tipo := randf()


	# --------------------------------------------------------
	# 30% - voltar ao centro
	# --------------------------------------------------------

	if tipo < 0.30:
		return Vector3.ZERO


	# --------------------------------------------------------
	# 30% - olhar para um lado
	# --------------------------------------------------------

	if tipo < 0.60:

		var lado := (
			-1.0
			if randf() < 0.5
			else 1.0
		)


		return Vector3(
			deg_to_rad(
				randf_range(
					-0.45,
					0.45
				)
			),

			deg_to_rad(
				randf_range(
					1.3,
					yaw_max
				)
				* lado
			),

			deg_to_rad(
				randf_range(
					-0.30,
					0.30
				)
			)
		)


	# --------------------------------------------------------
	# 25% - inclinacao da cabeca
	# --------------------------------------------------------

	if tipo < 0.85:

		var lado := (
			-1.0
			if randf() < 0.5
			else 1.0
		)


		return Vector3(
			deg_to_rad(
				randf_range(
					-0.4,
					0.5
				)
			),

			deg_to_rad(
				randf_range(
					-0.7,
					0.7
				)
			),

			deg_to_rad(
				randf_range(
					0.6,
					roll_max
				)
				* lado
			)
		)


	# --------------------------------------------------------
	# 15% - olhar levemente para cima/baixo
	# --------------------------------------------------------

	var direcao := (
		-1.0
		if randf() < 0.5
		else 1.0
	)


	return Vector3(
		deg_to_rad(
			randf_range(
				0.7,
				pitch_max
			)
			* direcao
		),

		deg_to_rad(
			randf_range(
				-0.5,
				0.5
			)
		),

		deg_to_rad(
			randf_range(
				-0.35,
				0.35
			)
		)
	)


# ============================================================
# APLICAR ROTACAO EM UM BONE
# ============================================================

func _aplicar_bone(
	bone_id: int,
	base: Quaternion,
	movimento: Vector3
) -> void:

	if bone_id < 0:
		return


	var rotacao := (
		base
		* Quaternion.from_euler(
			movimento
		)
	)


	skeleton.set_bone_pose_rotation(
		bone_id,
		rotacao
	)


# ============================================================
# PROCURAR SKELETON
#
# Nao depende do nome/caminho da instancia do VRM.
# Procura um Skeleton3D que tenha Head + Hips.
# ============================================================

func _procurar_skeleton(
	node: Node
) -> Skeleton3D:

	if node == null:
		return null


	if node is Skeleton3D:

		var skel := node as Skeleton3D


		if (
			skel.find_bone("Head") >= 0
			and skel.find_bone("Hips") >= 0
		):
			return skel


	for child in node.get_children():

		var encontrado := _procurar_skeleton(
			child
		)


		if encontrado != null:
			return encontrado


	return null
