extends AudioStreamPlayer

# ============================================================
# KATSUMI MIC V3 - CAPTURA PCM
#
# 1. Captura o microfone pelo KasumiMic
# 2. Converte stereo -> mono
# 3. Guarda alguns segundos
# 4. Mostra estatisticas do PCM
#
# Ainda NAO e Whisper.
# ============================================================

@export var record_seconds: float = 4.0

var capture: AudioEffectCapture = null

var samples_mono: PackedFloat32Array = PackedFloat32Array()

var recording: bool = false
var elapsed: float = 0.0


func _ready() -> void:
	print("==============================")
	print("KATSUMI MIC V3 | PCM TEST")
	print("==============================")

	# -----------------------------
	# MICROFONE
	# -----------------------------

	stream = AudioStreamMicrophone.new()
	bus = "KasumiMic"

	# -----------------------------
	# BUS
	# -----------------------------

	var bus_index: int = AudioServer.get_bus_index(
		"KasumiMic"
	)

	if bus_index < 0:
		push_error(
			"KATSUMI MIC | Bus KasumiMic nao encontrado"
		)
		return

	# -----------------------------
	# PROCURA AUDIO EFFECT CAPTURE
	# -----------------------------

	for i in range(
		AudioServer.get_bus_effect_count(bus_index)
	):
		var effect: AudioEffect = (
			AudioServer.get_bus_effect(
				bus_index,
				i
			)
		)

		if effect is AudioEffectCapture:
			capture = effect as AudioEffectCapture
			break

	if capture == null:
		push_error(
			"KATSUMI MIC | AudioEffectCapture nao encontrado"
		)
		return

	capture.clear_buffer()

	play()

	print("MIC PLAYER: ", playing)
	print("CAPTURE: OK")
	print("BUS: ", bus)
	print("")
	print(
		"Comecando gravacao de %.1f segundos..."
		% record_seconds
	)

	_start_recording()


func _start_recording() -> void:
	samples_mono.clear()

	elapsed = 0.0
	recording = true

	print("")
	print("🎙 FALE AGORA...")


func _process(delta: float) -> void:
	if capture == null:
		return

	if not recording:
		return

	# -----------------------------
	# PEGA FRAMES DISPONIVEIS
	# -----------------------------

	var available: int = (
		capture.get_frames_available()
	)

	if available > 0:
		var frames: PackedVector2Array = (
			capture.get_buffer(available)
		)

		# -----------------------------
		# STEREO -> MONO
		# -----------------------------

		for frame: Vector2 in frames:
			var mono: float = (
				(frame.x + frame.y) * 0.5
			)

			# Protecao contra clipping numerico.
			mono = clampf(
				mono,
				-1.0,
				1.0
			)

			samples_mono.append(mono)

	elapsed += delta

	if elapsed >= record_seconds:
		_finish_recording()


func _finish_recording() -> void:
	recording = false

	print("")
	print("⏹ GRAVACAO ENCERRADA")

	if samples_mono.is_empty():
		push_error(
			"KATSUMI MIC | Nenhum sample capturado"
		)
		return

	var input_rate: float = AudioServer.get_mix_rate()

	print("==============================")
	print("KATSUMI PCM V4 | RESAMPLE")
	print("==============================")
	print("ENTRADA: ", input_rate, " Hz")
	print("SAMPLES ENTRADA: ", samples_mono.size())

	# Converte a taxa atual para 16 kHz.
	var pcm_16k: PackedFloat32Array = (
		_resample_to_16k(
			samples_mono,
			input_rate
		)
	)

	if pcm_16k.is_empty():
		push_error(
			"KATSUMI | Falha no resample"
		)
		return

	var duration: float = (
		float(pcm_16k.size()) / 16000.0
	)

	var peak: float = 0.0
	var sum_square: float = 0.0

	for sample: float in pcm_16k:
		peak = max(
			peak,
			abs(sample)
		)

		sum_square += sample * sample

	var rms: float = sqrt(
		sum_square / float(pcm_16k.size())
	)

	print("")
	print("SAIDA: 16000 Hz")
	print("SAMPLES 16K: ", pcm_16k.size())
	print("DURACAO: %.2f s" % duration)
	print("PEAK: %.5f" % peak)
	print("RMS: %.5f" % rms)

	print("==============================")

	if peak <= 0.0001:
		print("❌ PCM 16K vazio")
	else:
		print("✅ PCM 16K PRONTO PARA WHISPER")

	print("==============================")


func _resample_to_16k(
	input: PackedFloat32Array,
	input_rate: float
) -> PackedFloat32Array:

	var output := PackedFloat32Array()

	if input.is_empty():
		return output

	if input_rate <= 0.0:
		return output

	const OUTPUT_RATE: float = 16000.0

	# Quantos samples de entrada correspondem
	# a um sample de saida.
	var step: float = input_rate / OUTPUT_RATE

	var output_size: int = int(
		floor(
			float(input.size()) / step
		)
	)

	output.resize(output_size)

	# Interpolacao linear.
	for i in range(output_size):
		var source_position: float = (
			float(i) * step
		)

		var index_a: int = int(
			floor(source_position)
		)

		var index_b: int = min(
			index_a + 1,
			input.size() - 1
		)

		var fraction: float = (
			source_position
			- float(index_a)
		)

		output[i] = lerpf(
			input[index_a],
			input[index_b],
			fraction
		)

	return output
