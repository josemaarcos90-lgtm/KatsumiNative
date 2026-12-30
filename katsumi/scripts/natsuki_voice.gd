extends Node

signal status_changed(text: String)

# Novos sinais para animação da Kasumi.
signal fala_iniciada(player: AudioStreamPlayer)
signal fala_finalizada


const DEFAULT_MODEL := "s2.1-pro-free"
const DEFAULT_REFERENCE := "d512c23d461945ec9ee579f8200ed245"


var api_key: String = ""
var model: String = DEFAULT_MODEL
var reference_id: String = DEFAULT_REFERENCE

var endpoint: String = "https://api.fish.audio/v1/tts"

var enabled: bool = true

var player: AudioStreamPlayer
var active_http: HTTPRequest

var generation: int = 0

var request_timeout: float = 60.0


# ============================================================
# READY
# ============================================================

func _ready() -> void:
	# Reaproveita o player se ele já tiver sido criado.
	var existente := get_node_or_null("KasumiVoicePlayer") as AudioStreamPlayer

	if existente != null:
		player = existente
	else:
		player = AudioStreamPlayer.new()
		player.name = "KasumiVoicePlayer"
		add_child(player)

	# Bus usado pelo lip-sync.
	if AudioServer.get_bus_index("KasumiVoice") >= 0:
		player.bus = "KasumiVoice"
	else:
		player.bus = "Master"
		push_warning(
			"KASUMI VOICE | Bus KasumiVoice não encontrado. Usando Master."
		)

	# Evita conectar finished duas vezes.
	if not player.finished.is_connected(_on_voice_finished):
		player.finished.connect(_on_voice_finished)

	print(
		"KASUMI VOICE | PLAYER OK | ",
		player.get_path(),
		" | BUS: ",
		player.bus
	)


func _on_voice_finished() -> void:
	fala_finalizada.emit()

	status_changed.emit("Voz concluída.")


# ============================================================
# PREPARAÇÃO DO TEXTO
# ============================================================

static func preparar_texto(
	text: String,
	humor: String = "neutro"
) -> String:

	text = text.strip_edges()

	if text.is_empty():
		return ""

	match humor.strip_edges().to_lower():

		"triste":
			return (
				"[extremely sad, devastated, speaking very softly] "
				+ text
			)

		"feliz":
			return "[excited] " + text

	return text


# ============================================================
# PARAR VOZ
# ============================================================

func parar() -> void:
	generation += 1

	var estava_falando := false

	if player != null:

		estava_falando = player.playing

		player.stop()
		player.stream = null


	# Se havia áudio tocando, avisamos os sistemas de animação.
	if estava_falando:
		fala_finalizada.emit()


	if is_instance_valid(active_http):

		var previous := active_http

		active_http = null

		previous.cancel_request()

		# Acorda a chamada suspensa.
		# O generation check descarta o resultado depois.
		previous.request_completed.emit(
			HTTPRequest.RESULT_REQUEST_FAILED,
			0,
			PackedStringArray(),
			PackedByteArray()
		)


	status_changed.emit("Voz parada.")


# ============================================================
# SAÍDA
# ============================================================

func _exit_tree() -> void:
	generation += 1

	if is_instance_valid(active_http):
		active_http.cancel_request()

	if player != null:
		player.stop()


# ============================================================
# FALAR
# ============================================================

func falar(
	text: String,
	humor: String = "neutro"
) -> Dictionary:

	parar()


	if not enabled:
		return {
			"ok": false,
			"skipped": true
		}


	if api_key.strip_edges().is_empty():

		return _error(
			"Configure a chave Fish para ouvir a voz."
		)


	if (
		model.strip_edges().is_empty()
		or reference_id.strip_edges().is_empty()
	):

		return _error(
			"Configure o modelo Fish e o ID da voz."
		)


	var prepared := preparar_texto(
		text,
		humor
	)


	if prepared.is_empty():

		return {
			"ok": false,
			"skipped": true
		}


	var ticket := generation


	# ========================================================
	# HTTP
	# ========================================================

	var request := HTTPRequest.new()

	request.timeout = request_timeout
	request.use_threads = true

	request.body_size_limit = 16 * 1024 * 1024

	add_child(request)

	active_http = request


	status_changed.emit(
		"Gerando voz..."
	)


	var payload := {
		"text": prepared,
		"reference_id": reference_id.strip_edges(),
		"format": "mp3"
	}


	var headers := PackedStringArray([
		"Authorization: Bearer " + api_key.strip_edges(),
		"Content-Type: application/json",
		"model: " + model.strip_edges()
	])


	var error := request.request(
		endpoint,
		headers,
		HTTPClient.METHOD_POST,
		JSON.stringify(payload)
	)


	if error != OK:

		active_http = null

		request.queue_free()

		return _error(
			"Não foi possível iniciar a conexão com a Fish (%s)."
			% error
		)


	# ========================================================
	# ESPERA RESPOSTA
	# ========================================================

	var result: Array = await request.request_completed


	if active_http == request:
		active_http = null


	request.queue_free()


	# A chamada foi cancelada/substituída.
	if ticket != generation:

		return {
			"ok": false,
			"cancelled": true
		}


	# ========================================================
	# VERIFICA RESULTADO
	# ========================================================

	if int(result[0]) != HTTPRequest.RESULT_SUCCESS:

		return _error(
			"Falha de conexão ou tempo esgotado ao gerar a voz (%s)."
			% result[0]
		)


	var code := int(result[1])


	if code < 200 or code >= 300:

		var message := (
			"Fish retornou HTTP %s. "
			+ "Confira modelo, ID da voz e acesso da conta."
		) % code


		if code == 401:

			message = (
				"Chave Fish inválida ou expirada. "
				+ "A chave Groq é diferente."
			)


		elif code == 402:

			message = (
				"Fish informou falta de crédito "
				+ "ou acesso ao modelo."
			)


		elif code == 429:

			message = (
				"Limite da Fish atingido. "
				+ "Aguarde antes de testar novamente."
			)


		return _error(message)


	# ========================================================
	# MP3
	# ========================================================

	var bytes: PackedByteArray = result[3]


	if bytes.size() < 1000:

		return _error(
			"A Fish não retornou um MP3 válido "
			+ "(resposta muito curta)."
		)


	# Rejeita JSON/HTML caso o servidor envie erro
	# usando HTTP 200.
	if not _looks_like_mp3(bytes):

		return _error(
			"A Fish retornou dados que não parecem MP3."
		)


	var stream := AudioStreamMP3.load_from_buffer(
		bytes
	)


	if (
		stream == null
		or stream.get_length() <= 0
	):

		return _error(
			"O Godot não conseguiu decodificar "
			+ "o MP3 da Fish."
		)


	# ========================================================
	# TOCA VOZ
	# ========================================================

	player.stream = stream

	player.play()


	# AVISA FACE E CORPO:
	# Kasumi começou a falar.
	fala_iniciada.emit(player)


	status_changed.emit(
		"Kasumi falando..."
	)


	return {
		"ok": true,
		"duration": stream.get_length(),
		"bytes": bytes.size()
	}


# ============================================================
# VERIFICA MP3
# ============================================================

static func _looks_like_mp3(
	bytes: PackedByteArray
) -> bool:

	if bytes.size() < 3:
		return false


	# ID3
	if (
		bytes[0] == 0x49
		and bytes[1] == 0x44
		and bytes[2] == 0x33
	):
		return true


	# MPEG frame
	return (
		bytes[0] == 0xff
		and (bytes[1] & 0xe0) == 0xe0
	)


# ============================================================
# ERRO
# ============================================================

func _error(
	message: String
) -> Dictionary:

	status_changed.emit(message)

	return {
		"ok": false,
		"error": message
	}
