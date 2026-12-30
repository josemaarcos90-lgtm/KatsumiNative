extends Node


var opusencoder: TwovoipOpusEncoder = TwovoipOpusEncoder.new()
var chunkprefix: PackedByteArray = PackedByteArray([0, 0])


# ============================================================
# VOZ
# ============================================================

var leadtime: float = 0.15
var hangtime: float = 0.30
var voxthreshhold: float = 0.09

var microphone_gain: float = 0.25


# ============================================================
# FILTROS
# ============================================================

var high_pass_frequency: float = 120.0
var low_pass_frequency: float = 5000.0

var high_pass_alpha: float = 0.0
var low_pass_alpha: float = 0.0

var hp_previous_input: Vector2 = Vector2.ZERO
var hp_previous_output: Vector2 = Vector2.ZERO

var lp_previous_output: Vector2 = Vector2.ZERO

var filters_initialized: bool = false


# ============================================================
# NOISE GATE SUAVE
# ============================================================

# Quanto de sinal é necessário para abrir o gate
var noise_gate_threshold: float = 0.018

# Volume quando o gate está fechado
# 0.0 = silêncio total
# 0.15 = deixa 15% do ruído passar
var noise_gate_floor: float = 0.08

# Velocidade para abrir quando você começa a falar
var noise_gate_attack: float = 25.0

# Velocidade para fechar depois que você para
var noise_gate_release: float = 10.0

var noise_gate_gain: float = 1.0


# ============================================================
# OPUS
# ============================================================

var currentlytalking = false
var opusframecount = 0
var opusstreamcount = 0

var hangframes = 25
var hangframescountup = 0
var chunkmaxpersist = 0.0


# ============================================================
# VISUAL
# ============================================================

var audiosampleframetextureimage: Image
var audiosampleframetexture: ImageTexture
var audiosampleframematerial = null


# ============================================================
# SINAIS
# ============================================================

signal transmitaudiopacket(
	opuspacket: PackedByteArray,
	opusframecount: int
)

signal transmitaudiojsonpacket(
	audiostreampacketheader: Dictionary
)


const rootmeansquaremaxmeasurement = false


# ============================================================
# ESTATÍSTICAS
# ============================================================

var microphoneaudiosamplescountSeconds = 0.0
var microphoneaudiosamplescount = 0
var microphoneaudiosamplescountSecondsSampleWindow = 10.0


# ============================================================
# CONFIG OPUS
# ============================================================

var talkingtimestart = 0

var opus_chunk_size = 960
var audio_chunk_size = 882

var frametimesecs = 0.02
var opussamplerate = 48000
var opuschannels = 1


# ============================================================
# UI
# ============================================================

var miconbutton: Button = null
var optioninputdevice: OptionButton = null
var pttbutton: Button = null
var voxbutton: Button = null
var denoisebutton: Button = null


# ============================================================
# READY
# ============================================================

func _ready() -> void:
	set_process(false)


# ============================================================
# FILTROS
# ============================================================

func update_filter_coefficients() -> void:
	var sample_rate: float = float(AudioServer.get_input_mix_rate())

	if sample_rate <= 0.0:
		sample_rate = 48000.0

	var delta_time: float = 1.0 / sample_rate

	var high_pass_rc: float = 1.0 / (2.0 * PI * high_pass_frequency)
	high_pass_alpha = high_pass_rc / (high_pass_rc + delta_time)

	var low_pass_rc: float = 1.0 / (2.0 * PI * low_pass_frequency)
	low_pass_alpha = delta_time / (low_pass_rc + delta_time)

	reset_audio_filters()


func reset_audio_filters() -> void:
	hp_previous_input = Vector2.ZERO
	hp_previous_output = Vector2.ZERO
	lp_previous_output = Vector2.ZERO

	filters_initialized = false


func filter_audio_chunk(input_chunk: PackedVector2Array) -> PackedVector2Array:
	if input_chunk.is_empty():
		return input_chunk

	var output_chunk: PackedVector2Array = input_chunk

	for i in range(output_chunk.size()):
		var input_sample: Vector2 = output_chunk[i]

		if not filters_initialized:
			hp_previous_input = input_sample
			hp_previous_output = Vector2.ZERO
			lp_previous_output = Vector2.ZERO
			filters_initialized = true

		var high_pass_sample: Vector2 = high_pass_alpha * (
			hp_previous_output
			+ input_sample
			- hp_previous_input
		)

		hp_previous_input = input_sample
		hp_previous_output = high_pass_sample

		var low_pass_sample: Vector2 = lp_previous_output + (
			high_pass_sample - lp_previous_output
		) * low_pass_alpha

		lp_previous_output = low_pass_sample

		output_chunk[i] = low_pass_sample

	return output_chunk


# ============================================================
# MEDIR VOLUME
# ============================================================

func get_chunk_level(input_chunk: PackedVector2Array) -> float:
	if input_chunk.is_empty():
		return 0.0

	var total: float = 0.0

	for sample in input_chunk:
		var mono: float = (abs(sample.x) + abs(sample.y)) * 0.5
		total += mono

	return total / float(input_chunk.size())


# ============================================================
# NOISE GATE
# ============================================================

func apply_noise_gate(
	input_chunk: PackedVector2Array,
	delta: float
) -> PackedVector2Array:
	if input_chunk.is_empty():
		return input_chunk

	var level: float = get_chunk_level(input_chunk)

	var target_gain: float

	if level >= noise_gate_threshold:
		target_gain = 1.0
	else:
		target_gain = noise_gate_floor

	var speed: float

	if target_gain > noise_gate_gain:
		speed = noise_gate_attack
	else:
		speed = noise_gate_release

	noise_gate_gain = move_toward(
		noise_gate_gain,
		target_gain,
		speed * delta
	)

	var output_chunk: PackedVector2Array = input_chunk

	for i in range(output_chunk.size()):
		output_chunk[i] *= noise_gate_gain

	return output_chunk


# ============================================================
# OPUS SETUP
# ============================================================

func setopusvalues(
	p_opussamplerate,
	opusframedurationms,
	p_channels,
	opusbitrate,
	opuscomplexity,
	opusoptimizeforvoice
) -> void:
	processtalkstreamends(false)

	assert(not currentlytalking)

	opussamplerate = p_opussamplerate
	opuschannels = p_channels

	update_filter_coefficients()

	opusencoder.create_sampler(
		AudioServer.get_input_mix_rate(),
		opussamplerate,
		opuschannels,
		false
	)

	opusencoder.create_opus_encoder(
		opusbitrate,
		opuscomplexity,
		opusoptimizeforvoice
	)

	opus_chunk_size = int(
		opussamplerate * opusframedurationms / 1000.0
	)

	audio_chunk_size = opusencoder.calc_audio_chunk_size(
		opus_chunk_size
	)

	frametimesecs = opusframedurationms / 1000.0

	if audiosampleframematerial:
		var audiosampleframedata = PackedVector2Array()

		audiosampleframedata.resize(audio_chunk_size)

		for j in range(audio_chunk_size):
			audiosampleframedata.set(
				j,
				Vector2(-0.5, 0.9)
				if (j % 10) < 5
				else Vector2(0.6, 0.1)
			)

		audiosampleframetextureimage = Image.create_from_data(
			audio_chunk_size,
			1,
			false,
			Image.FORMAT_RGF,
			audiosampleframedata.to_byte_array()
		)

		audiosampleframetexture = ImageTexture.create_from_image(
			audiosampleframetextureimage
		)

		audiosampleframematerial.set_shader_parameter(
			"chunktexture",
			audiosampleframetexture
		)


# ============================================================
# MIC ON/OFF
# ============================================================

func _on_miconbutton(toggled_on) -> void:
	if toggled_on:
		if OS.get_name() == "Android" and not OS.request_permission(
			"android.permission.RECORD_AUDIO"
		):
			var x = await get_tree().on_request_permissions_result

			var permission: String = x[0]
			var granted: bool = x[1]

			assert(
				permission == "android.permission.RECORD_AUDIO"
			)

			print(
				"Android Audio permission granted: ",
				granted
			)

		var err = AudioServer.set_input_device_active(true)

		if err != OK:
			print("Mic input err: ", err)
			miconbutton.set_pressed_no_signal(false)

	else:
		AudioServer.set_input_device_active(false)


# ============================================================
# INPUT DEVICE
# ============================================================

func _on_optioninputdevice(index: int) -> void:
	var micwason = miconbutton.button_down

	if micwason:
		miconbutton.set_pressed(false)

	var input_device: String = optioninputdevice.get_item_text(index)

	AudioServer.set_input_device(input_device)

	if micwason:
		miconbutton.set_pressed(true)


# ============================================================
# VOX
# ============================================================

func _on_vox_toggled(toggled_on) -> void:
	pttbutton.toggle_mode = toggled_on
	pttbutton.set_pressed(false)


# ============================================================
# INIT
# ============================================================

func initvoipmic(
	lmiconbutton: Button,
	loptioninputdevice: OptionButton,
	lpttbutton: Button,
	lvoxbutton: Button,
	ldenoisebutton: Button,
	laudiosampleframematerial: Material
) -> void:
	miconbutton = lmiconbutton

	if miconbutton == null:
		miconbutton = Button.new()
		miconbutton.toggle_mode = true
		miconbutton.button_pressed = true

	assert(
		miconbutton.toggle_mode,
		"MicOn must be a toggle button"
	)

	miconbutton.connect(
		"toggled",
		_on_miconbutton
	)

	_on_miconbutton(
		miconbutton.button_pressed
	)


	pttbutton = lpttbutton if lpttbutton else Button.new()


	voxbutton = lvoxbutton

	if voxbutton == null:
		voxbutton = Button.new()
		voxbutton.toggle_mode = true
		voxbutton.button_pressed = true

	assert(
		voxbutton.toggle_mode,
		"Vox must be a toggle button"
	)

	voxbutton.connect(
		"toggled",
		_on_vox_toggled
	)

	_on_vox_toggled(
		voxbutton.button_pressed
	)


	denoisebutton = ldenoisebutton

	if denoisebutton == null:
		denoisebutton = Button.new()
		denoisebutton.toggle_mode = true

	assert(
		denoisebutton.toggle_mode,
		"Denoise must be a toggle button"
	)


	audiosampleframematerial = laudiosampleframematerial


	optioninputdevice = (
		loptioninputdevice
		if loptioninputdevice
		else OptionButton.new()
	)

	assert(
		optioninputdevice.item_count == 0
	)

	for d in AudioServer.get_input_device_list():
		optioninputdevice.add_item(d)

	optioninputdevice.connect(
		"item_selected",
		_on_optioninputdevice
	)

	set_process(true)


# ============================================================
# STREAM START / END
# ============================================================

func processtalkstreamends(talking: bool) -> void:
	if talking and not currentlytalking:
		talkingtimestart = Time.get_ticks_msec() * 0.001

		hangframes = hangtime / frametimesecs

		var audiostreampacketheader = {
			"opusframesize": opus_chunk_size,
			"opussamplerate": opussamplerate,
			"opuschannels": opuschannels,
			"lenchunkprefix": len(chunkprefix),
			"opusstreamcount": opusstreamcount,
			"opusframecount": 0,
			"talkingtimestart": talkingtimestart
		}

		opusencoder.reset_opus_encoder()

		transmitaudiojsonpacket.emit(
			audiostreampacketheader
		)

		opusframecount = 0
		currentlytalking = true

	elif not talking and currentlytalking:
		currentlytalking = false

		var talkingtimeend: float = Time.get_ticks_msec() * 0.001
		var talkingtimeduration: float = talkingtimeend - talkingtimestart

		var audiopacketstreamfooter = {
			"opusstreamcount": opusstreamcount,
			"opusframecount": opusframecount,
			"talkingtimeduration": talkingtimeduration,
			"talkingtimeend": talkingtimeend
		}

		transmitaudiojsonpacket.emit(
			audiopacketstreamfooter
		)

		opusstreamcount += 1


# ============================================================
# SETTINGS
# ============================================================

func set_voxthreshhold(lvoxthreshhold) -> void:
	voxthreshhold = lvoxthreshhold

	if audiosampleframematerial:
		audiosampleframematerial.set_shader_parameter(
			"voxthreshhold",
			voxthreshhold
		)


func set_gain(gain) -> void:
	microphone_gain = gain


# ============================================================
# VOX PROCESS
# ============================================================

func processvox(
	chunkmax,
	processed_audio_chunk
) -> void:
	if chunkmax >= voxthreshhold:
		if voxbutton.button_pressed and not pttbutton.button_pressed:
			pttbutton.button_pressed = true
			hangframescountup = 0

	else:
		if hangframescountup >= hangframes:
			if voxbutton.button_pressed:
				pttbutton.button_pressed = false

		hangframescountup += 1


	if audiosampleframematerial:
		if pttbutton.button_pressed:
			audiosampleframematerial.set_shader_parameter(
				"chunktexenabled",
				true
			)

			audiosampleframetextureimage.set_data(
				audio_chunk_size,
				1,
				false,
				Image.FORMAT_RGF,
				processed_audio_chunk.to_byte_array()
			)

			audiosampleframetexture.update(
				audiosampleframetextureimage
			)

		else:
			audiosampleframematerial.set_shader_parameter(
				"chunktexenabled",
				false
			)


# ============================================================
# ENCODE
# ============================================================

func processopuschunk() -> void:
	assert(currentlytalking)

	if len(chunkprefix) == 2:
		chunkprefix.set(
			0,
			opusframecount % 256
		)

		chunkprefix.set(
			1,
			(int(opusframecount / 256) & 127)
			+ (opusstreamcount % 2) * 128
		)

	else:
		assert(
			len(chunkprefix) == 0
		)

	var opuspacket: PackedByteArray = opusencoder.encode_chunk(
		chunkprefix,
		microphone_gain
	)

	transmitaudiopacket.emit(
		opuspacket,
		opusframecount
	)

	opusframecount += 1


# ============================================================
# PROCESS
# ============================================================

var audio_chunk = null
var last_chunkmax = 0.0


func _process(delta: float) -> void:
	microphoneaudiosamplescountSeconds += delta

	processtalkstreamends(
		pttbutton.button_pressed
	)

	while true:
		audio_chunk = AudioServer.get_input_frames(
			opusencoder.calc_audio_chunk_size(
				opus_chunk_size
			)
		)

		if len(audio_chunk) == 0:
			break


		# ----------------------------------------------------
		# HIGH PASS + LOW PASS
		# ----------------------------------------------------

		audio_chunk = filter_audio_chunk(
			audio_chunk
		)


		# ----------------------------------------------------
		# NOISE GATE
		# ----------------------------------------------------

		audio_chunk = apply_noise_gate(
			audio_chunk,
			delta
		)


		# ----------------------------------------------------
		# TWOVOIP
		# Denoise forçado OFF
		# ----------------------------------------------------

		last_chunkmax = opusencoder.process_pre_encoded_chunk(
			audio_chunk,
			opus_chunk_size,
			false,
			rootmeansquaremaxmeasurement
		)


		processvox(
			last_chunkmax,
			audio_chunk
		)


		if currentlytalking:
			processopuschunk()


	audio_chunk = null
