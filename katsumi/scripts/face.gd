extends MeshInstance3D

# ============================================================
# KASUMI FACE V3
#
# - Blink independente
# - Lip-sync pelo áudio REAL
# - A/I/U/E/O com transições suaves
# - Pausas fecham a boca
# - Mantém o Spectrum que já funcionou no Android
#
# Colocar SOMENTE no Face.
# ============================================================


# ============================================================
# BLINK
# ============================================================

@export_category("Blink")

@export var blink_min_interval: float = 4.5
@export var blink_max_interval: float = 9.0

@export var blink_close_time: float = 0.075
@export var blink_hold_time: float = 0.045
@export var blink_open_time: float = 0.105


# ============================================================
# LIP SYNC
# ============================================================

@export_category("Lip Sync")

@export var lip_sync_enabled: bool = true

# O teste funcionou com ganho alto.
@export var voice_gain: float = 80.0

@export_range(0.0, 1.0, 0.05)
var mouth_max: float = 0.88

# Valores abaixo disso são tratados como silêncio.
@export var silence_threshold: float = 0.012

# Suavização da abertura.
@export var mouth_attack: float = 13.0
@export var mouth_release: float = 9.0

# Velocidade da transição entre formatos.
@export var vowel_speed: float = 11.0

# Tempo entre mudanças de formato.
@export var vowel_change_min: float = 0.10
@export var vowel_change_max: float = 0.22


# ============================================================
# PUPILA
# ============================================================

@export_category("Pupila")

@export var pupil_effect_enabled: bool = false
@export var pupil_return_delay: float = 0.15


# ============================================================
# BLENDSHAPES
# ============================================================

var blink_index: int = -1

var mouth_close: int = -1

var mouth_a: int = -1
var mouth_i: int = -1
var mouth_u: int = -1
var mouth_e: int = -1
var mouth_o: int = -1


# ============================================================
# AUDIO
# ============================================================

var spectrum: AudioEffectSpectrumAnalyzerInstance = null

var current_energy: float = 0.0

var current_vowel: int = 0
var previous_vowel: int = -1

var vowel_timer: float = 0.0
var next_vowel_change: float = 0.15

var piscando: bool = false


# ============================================================
# READY
# ============================================================

func _ready() -> void:
	randomize()

	_encontrar_blendshapes()
	_configurar_spectrum()
	_fechar_boca_imediato()

	if blink_index < 0:
		push_error(
			"KASUMI FACE V3 | Fcl_EYE_Close nao encontrado"
		)
	else:
		set_blend_shape_value(
			blink_index,
			0.0
		)

		_blink_loop()

	print("================================")
	print("KASUMI FACE V3")
	print("BLINK: ", blink_index)

	print(
		"MOUTH A/I/U/E/O: ",
		mouth_a, " / ",
		mouth_i, " / ",
		mouth_u, " / ",
		mouth_e, " / ",
		mouth_o
	)

	if spectrum != null:
		print("SPECTRUM: OK")
	else:
		print("SPECTRUM: NAO ENCONTRADO")

	print("VOICE GAIN: ", voice_gain)
	print("================================")


# ============================================================
# PROCESS
# ============================================================

func _process(delta: float) -> void:
	if not lip_sync_enabled:
		_fechar_boca_suave(delta)
		return

	if spectrum == null:
		_fechar_boca_suave(delta)
		return

	var energia: float = _ler_energia()

	var target_energy: float = energia * voice_gain

	target_energy = clamp(
		target_energy,
		0.0,
		mouth_max
	)

	if target_energy < silence_threshold:
		target_energy = 0.0

	var speed: float = mouth_release

	if target_energy > current_energy:
		speed = mouth_attack

	current_energy = move_toward(
		current_energy,
		target_energy,
		speed * delta
	)

	_atualizar_vogal(delta)

	_aplicar_lip_sync(delta)


# ============================================================
# LEITURA DO AUDIO
# ============================================================

func _ler_energia() -> float:
	if spectrum == null:
		return 0.0

	var magnitude: Vector2 = (
		spectrum.get_magnitude_for_frequency_range(
			80.0,
			8000.0,
			AudioEffectSpectrumAnalyzerInstance.MAGNITUDE_MAX
		)
	)

	return max(
		magnitude.x,
		magnitude.y
	)


# ============================================================
# VOGAIS
# ============================================================

func _atualizar_vogal(delta: float) -> void:
	# Durante silêncio não precisamos trocar formato.
	if current_energy <= 0.025:
		vowel_timer = 0.0
		return

	vowel_timer += delta

	if vowel_timer < next_vowel_change:
		return

	vowel_timer = 0.0

	next_vowel_change = randf_range(
		vowel_change_min,
		vowel_change_max
	)

	previous_vowel = current_vowel

	var nova: int = current_vowel

	while nova == current_vowel:
		nova = randi_range(0, 4)

	current_vowel = nova


# ============================================================
# APLICA LIP SYNC
# ============================================================

func _aplicar_lip_sync(delta: float) -> void:
	var indices: Array[int] = [
		mouth_a,
		mouth_i,
		mouth_u,
		mouth_e,
		mouth_o
	]

	var targets: Array[float] = [
		0.0,
		0.0,
		0.0,
		0.0,
		0.0
	]

	if current_energy > 0.01:
		# Formato principal.
		targets[current_vowel] = current_energy

		# Uma pequena mistura com o formato anterior deixa
		# a troca menos "quadrada".
		if (
			previous_vowel >= 0
			and previous_vowel != current_vowel
		):
			targets[previous_vowel] = (
				current_energy * 0.12
			)

	for i in range(indices.size()):
		var index: int = indices[i]

		if index < 0:
			continue

		var atual: float = (
			get_blend_shape_value(index)
		)

		var target: float = targets[i]

		var speed: float = vowel_speed

		if target <= 0.0:
			speed = mouth_release

		var novo: float = move_toward(
			atual,
			target,
			speed * delta
		)

		set_blend_shape_value(
			index,
			novo
		)

	# Evita Fcl_MTH_Close brigando com as vogais.
	if mouth_close >= 0:
		set_blend_shape_value(
			mouth_close,
			0.0
		)


# ============================================================
# ENCONTRA BLENDSHAPES
# ============================================================

func _encontrar_blendshapes() -> void:
	blink_index = _find_blend_shape(
		"Fcl_EYE_Close"
	)

	mouth_close = _find_blend_shape(
		"Fcl_MTH_Close"
	)

	mouth_a = _find_blend_shape(
		"Fcl_MTH_A"
	)

	mouth_i = _find_blend_shape(
		"Fcl_MTH_I"
	)

	mouth_u = _find_blend_shape(
		"Fcl_MTH_U"
	)

	mouth_e = _find_blend_shape(
		"Fcl_MTH_E"
	)

	mouth_o = _find_blend_shape(
		"Fcl_MTH_O"
	)


func _find_blend_shape(nome: String) -> int:
	if mesh == null:
		return -1

	for i in range(
		mesh.get_blend_shape_count()
	):
		if str(
			mesh.get_blend_shape_name(i)
		) == nome:
			return i

	return -1


# ============================================================
# SPECTRUM
# ============================================================

func _configurar_spectrum() -> void:
	var bus_index: int = (
		AudioServer.get_bus_index(
			"KasumiVoice"
		)
	)

	if bus_index < 0:
		push_error(
			"KASUMI FACE V3 | "
			+ "Bus KasumiVoice nao encontrado"
		)
		return

	var effect_count: int = (
		AudioServer.get_bus_effect_count(
			bus_index
		)
	)

	if effect_count <= 0:
		push_error(
			"KASUMI FACE V3 | "
			+ "Spectrum Analyzer nao encontrado"
		)
		return

	var instance: AudioEffectInstance = (
		AudioServer.get_bus_effect_instance(
			bus_index,
			0
		)
	)

	if (
		instance
		is AudioEffectSpectrumAnalyzerInstance
	):
		spectrum = (
			instance
			as AudioEffectSpectrumAnalyzerInstance
		)

		print(
			"KASUMI FACE | "
			+ "Spectrum conectado ao KasumiVoice"
		)

	else:
		push_error(
			"KASUMI FACE V3 | "
			+ "Efeito 0 nao e Spectrum Analyzer"
		)


# ============================================================
# FECHAR BOCA
# ============================================================

func _fechar_boca_suave(delta: float) -> void:
	current_energy = move_toward(
		current_energy,
		0.0,
		mouth_release * delta
	)

	for index in [
		mouth_a,
		mouth_i,
		mouth_u,
		mouth_e,
		mouth_o
	]:
		if index < 0:
			continue

		var atual: float = (
			get_blend_shape_value(index)
		)

		set_blend_shape_value(
			index,
			move_toward(
				atual,
				0.0,
				mouth_release * delta
			)
		)


func _fechar_boca_imediato() -> void:
	current_energy = 0.0

	for index in [
		mouth_a,
		mouth_i,
		mouth_u,
		mouth_e,
		mouth_o
	]:
		if index >= 0:
			set_blend_shape_value(
				index,
				0.0
			)


# ============================================================
# BLINK
# ============================================================

func _blink_loop() -> void:
	while is_inside_tree():
		await get_tree().create_timer(
			randf_range(
				blink_min_interval,
				blink_max_interval
			)
		).timeout

		if not is_inside_tree():
			return

		await _blink()


func _blink() -> void:
	if piscando:
		return

	if blink_index < 0:
		return

	piscando = true

	if pupil_effect_enabled:
		_pupil_dilate()

	await _animate_blink(
		0.0,
		1.0,
		blink_close_time
	)

	await get_tree().create_timer(
		blink_hold_time
	).timeout

	await _animate_blink(
		1.0,
		0.0,
		blink_open_time
	)

	if pupil_effect_enabled:
		await get_tree().create_timer(
			pupil_return_delay
		).timeout

		_pupil_normal()

	piscando = false


func _animate_blink(
	from_value: float,
	to_value: float,
	duration: float
) -> void:

	var elapsed: float = 0.0

	while elapsed < duration:
		if not is_inside_tree():
			return

		await get_tree().process_frame

		elapsed += get_process_delta_time()

		var t: float = clamp(
			elapsed / max(duration, 0.001),
			0.0,
			1.0
		)

		# smootherstep
		t = (
			t * t * t
			* (
				t * (t * 6.0 - 15.0)
				+ 10.0
			)
		)

		set_blend_shape_value(
			blink_index,
			lerp(
				from_value,
				to_value,
				t
			)
		)

	set_blend_shape_value(
		blink_index,
		to_value
	)


# ============================================================
# PUPILA
# ============================================================

func _pupil_dilate() -> void:
	# Vamos implementar quando identificarmos
	# o controle real da pupila deste VRM.
	pass


func _pupil_normal() -> void:
	pass
