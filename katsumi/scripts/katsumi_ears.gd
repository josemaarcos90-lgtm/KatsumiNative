extends Node

# ============================================================
# OUVIDOS DA KATSUMI (versão 3)
#
# - Fica SEMPRE ouvindo o microfone.
# - Só repassa a fala para a IA quando:
#     1) alguém cita o nome dela, ou
#     2) ela acabou de falar e você continua a conversa
#        (janela curta), ou
#     3) o assunto é ela (um classificador rápido da Groq decide).
# - Todo o resto ela ouve, mas ignora (não responde).
#
# O seu script principal NÃO precisa mudar.
# ============================================================

signal fala_reconhecida(texto: String)    # fala dirigida a ela
signal ouvida_ignorada(texto: String)     # ouviu, mas não era com ela
signal status_changed(texto: String)

var groq_key: String = "SUA_CHAVE_AQUI"
var modelo: String = "whisper-large-v3"

# Ligue para ver níveis, notas de confiança e salvar o último áudio.
var debug_db := false

# ---------------- QUANDO RESPONDER ----------------
var apenas_quando_chamada := true         # false = responde tudo (como antes)
var nomes: Array = ["katsumi", "kasumi", "natsuki"]
var apelidos: Array = []                  # ex.: ["kats", "kasu"]
var janela_conversa := 10.0               # segundos após ela falar; 0 = desliga
var usar_classificador := true            # decide "o assunto é ela?"
var modelo_classificador := "llama-3.1-8b-instant"

const PROMPT_CLASSIFICADOR := "Você filtra falas captadas por um microfone sempre ligado. Katsumi é uma IA/assistente virtual com avatar e voz. Responda somente SIM se a frase abaixo é dirigida a Katsumi (pergunta, pedido ou comentário falando com ela) ou se o assunto é a própria Katsumi (a IA, o avatar, a voz dela, algo que ela disse ou fez). Responda somente NAO se for conversa com outras pessoas, TV, música ou qualquer assunto sem relação com ela. Na dúvida, responda NAO."

# ---------------- AJUSTES DE ÁUDIO ----------------
const FRAME_SECS := 0.02          # tamanho de cada pedaço (20 ms)
const PREROLL_FRAMES := 20        # 0,4 s guardados antes da fala
const HANG_FRAMES := 40           # 0,8 s de silêncio encerra a fala
const TRIM_KEEP_FRAMES := 15      # mantém 0,3 s de silêncio no fim
const MIN_VOZ_FRAMES := 15        # mínimo 0,3 s de voz (ignora estalos)
const MAX_FRAMES := 1500          # fala máxima de 30 s
const ESPERA_MAX := 25.0          # espera máxima pela resposta dela

const FREQ_PASSA_ALTA := 100.0
const FREQ_PASSA_BAIXA := 7000.0
const TAXA_SAIDA := 16000.0

# A fala começa quando o nível passa de (ruído de fundo x mult_ruido),
# nunca abaixo de limiar_minimo. Ela só termina quando cai abaixo de
# 60% desse valor (para não cortar falas baixinhas).
# Se ela não te ouve falando baixo, diminua mult_ruido (ex.: 2.0).
var limiar_minimo := 0.008
var mult_ruido := 2.5
const FATOR_CONTINUAR := 0.6

# ---------------- ESTADO ----------------
var http: HTTPRequest
var http_cls: HTTPRequest

var ligado := true
var transcrevendo := false
var voz_tocando := false
var aguardando := 0.0
var _ultima_dela := -1000.0
var _texto_pendente := ""

var _ativo := false
var _frame_in := 960
var _passo := 3.0

var _hp_a := 0.0
var _lp_a := 0.0
var _hp_x := 0.0
var _hp_y := 0.0
var _lp_y := 0.0
var _acc := 0.0
var _cnt := 0.0

var _piso := 0.005
var _falando := false
var _seguidos := 0
var _voz_frames := 0
var _silencio_frames := 0
var _preroll: Array = []
var _utt: Array = []
var _t_debug := 0.0


# ============================================================
# INÍCIO
# ============================================================

func _ready() -> void:
	ProjectSettings.set_setting("audio/driver/enable_input", true)

	http = HTTPRequest.new()
	add_child(http)
	http.request_completed.connect(_on_transcrito)

	http_cls = HTTPRequest.new()
	add_child(http_cls)
	http_cls.request_completed.connect(_on_classificado)

	_iniciar()


func _iniciar() -> void:
	if OS.get_name() == "Android":
		if not OS.request_permission("android.permission.RECORD_AUDIO"):
			var r = await get_tree().on_request_permissions_result
			if r[0] != "android.permission.RECORD_AUDIO" or not r[1]:
				status_changed.emit("Permissão do microfone negada.")
				return

	var erro: Error = AudioServer.set_input_device_active(true)
	if erro != OK:
		push_error("KatsumiEars: erro ao ativar o microfone: " + str(erro))
		status_changed.emit("Não consegui ativar o microfone.")
		return

	var taxa := float(AudioServer.get_input_mix_rate())
	if taxa <= 0.0:
		taxa = 48000.0

	_frame_in = int(taxa * FRAME_SECS)
	_passo = taxa / TAXA_SAIDA

	var dt := 1.0 / taxa
	var rc_hp := 1.0 / (2.0 * PI * FREQ_PASSA_ALTA)
	_hp_a = rc_hp / (rc_hp + dt)
	var rc_lp := 1.0 / (2.0 * PI * FREQ_PASSA_BAIXA)
	_lp_a = dt / (rc_lp + dt)

	_ativo = true
	print("KATSUMI EARS | microfone ativo | taxa de entrada: ", taxa)


func _agora() -> float:
	return Time.get_ticks_msec() * 0.001


# Liga os ouvidos à voz dela, para ela não se ouvir.
func conectar_voz(voz: Node) -> void:
	voz.fala_iniciada.connect(_voz_comecou)
	voz.fala_finalizada.connect(_voz_terminou)


func _voz_comecou(_player) -> void:
	voz_tocando = true
	aguardando = 0.0


func _voz_terminou() -> void:
	voz_tocando = false
	aguardando = 0.8  # folga para o eco acabar
	_ultima_dela = _agora()


# Chame quando a resposta terminar sem voz (erro, voz desligada...).
func liberar() -> void:
	aguardando = 0.8
	_ultima_dela = _agora()


# ============================================================
# CAPTURA
# ============================================================

func _process(delta: float) -> void:
	if aguardando > 0.0:
		aguardando -= delta

	if not _ativo:
		return

	# Sempre lê o microfone (para o buffer não encher),
	# mesmo quando está bloqueado.
	var guarda := 0
	while guarda < 60:
		guarda += 1
		var chunk: PackedVector2Array = AudioServer.get_input_frames(_frame_in)
		if chunk.is_empty():
			break
		_processar_frame(chunk)


func _bloqueado() -> bool:
	return (
		not ligado or voz_tocando or transcrevendo or aguardando > 0.0
	)


func _processar_frame(chunk: PackedVector2Array) -> void:
	var f := PackedFloat32Array()
	var soma := 0.0

	for v in chunk:
		var x := (v.x + v.y) * 0.5

		# passa-alta
		var hp := _hp_a * (_hp_y + x - _hp_x)
		_hp_x = x
		_hp_y = hp

		# passa-baixa
		_lp_y += (hp - _lp_y) * _lp_a
		soma += absf(_lp_y)

		# reamostra para 16 kHz (média simples)
		_acc += _lp_y
		_cnt += 1.0
		if _cnt >= _passo:
			f.append(_acc / _cnt)
			_acc = 0.0
			_cnt -= _passo

	var nivel := soma / float(chunk.size())
	var limiar := maxf(limiar_minimo, _piso * mult_ruido)
	var voz := nivel > limiar
	var voz_cont := nivel > limiar * FATOR_CONTINUAR

	if debug_db:
		_t_debug += FRAME_SECS
		if _t_debug >= 0.25:
			_t_debug = 0.0
			print("MIC nivel: ", snappedf(nivel, 0.0001),
				" | limiar: ", snappedf(limiar, 0.0001),
				" | ruido de fundo: ", snappedf(_piso, 0.0001),
				" | falando: ", _falando)

	if _bloqueado():
		_resetar()
		return

	if not _falando:
		# Aprende o ruído de fundo enquanto está em silêncio.
		if not voz:
			_piso = lerpf(_piso, nivel, 0.02)

		_preroll.append(f)
		if _preroll.size() > PREROLL_FRAMES:
			_preroll.pop_front()

		if voz:
			_seguidos += 1
			if _seguidos >= 2:
				_falando = true
				_utt = _preroll.duplicate()
				_preroll.clear()
				_voz_frames = _seguidos
				_silencio_frames = 0
				status_changed.emit("Ouvindo...")
		else:
			_seguidos = 0
	else:
		_utt.append(f)
		if voz_cont:
			_voz_frames += 1
			_silencio_frames = 0
		else:
			_silencio_frames += 1

		if _silencio_frames >= HANG_FRAMES or _utt.size() >= MAX_FRAMES:
			if _utt.size() >= MAX_FRAMES:
				_piso = maxf(_piso, nivel)
			_finalizar()


func _resetar() -> void:
	_falando = false
	_seguidos = 0
	_voz_frames = 0
	_silencio_frames = 0
	_preroll.clear()
	_utt = []


func _finalizar() -> void:
	_falando = false

	var voz_ok := _voz_frames >= MIN_VOZ_FRAMES
	var corte := maxi(0, _silencio_frames - TRIM_KEEP_FRAMES)
	var frames: Array = _utt.slice(0, _utt.size() - corte)

	_seguidos = 0
	_voz_frames = 0
	_silencio_frames = 0
	_utt = []

	if not voz_ok:
		return

	var pcm := PackedFloat32Array()
	for fr in frames:
		pcm.append_array(fr)

	var wav := _montar_wav(pcm)

	if debug_db:
		_salvar_debug(wav)

	_transcrever(wav)


# Com debug ligado, salva o último áudio enviado para você ouvir
# exatamente o que o Whisper recebeu.
func _salvar_debug(wav: PackedByteArray) -> void:
	for pasta in [
		"/storage/emulated/0/Documents/katsumi/",
		"user://"
	]:
		var arq := FileAccess.open(pasta + "ultima_fala.wav", FileAccess.WRITE)
		if arq != null:
			arq.store_buffer(wav)
			arq.close()
			print("DEBUG | áudio salvo em: ", pasta, "ultima_fala.wav")
			return
	print("DEBUG | não consegui salvar o áudio de teste.")


# ============================================================
# WAV (16 kHz, mono, 16 bits, volume normalizado)
# ============================================================

func _montar_wav(pcm: PackedFloat32Array) -> PackedByteArray:
	var n := pcm.size()

	var pico := 0.0
	var soma2 := 0.0
	for s in pcm:
		pico = maxf(pico, absf(s))
		soma2 += s * s
	var rms := sqrt(soma2 / maxf(float(n), 1.0))

	# Sobe o volume de falas baixas (alvo: volume médio 0,12),
	# sem estourar o pico.
	var ganho := 1.0
	if pico > 0.0001 and rms > 0.0001:
		ganho = clampf(minf(0.12 / rms, 0.95 / pico), 0.5, 12.0)

	if debug_db:
		print("DEBUG | pico: ", snappedf(pico, 0.001),
			" | volume medio: ", snappedf(rms, 0.001),
			" | ganho aplicado: ", snappedf(ganho, 0.1))

	var dados := PackedByteArray()
	dados.resize(n * 2)
	for i in n:
		var v := int(clampf(pcm[i] * ganho, -1.0, 1.0) * 32767.0)
		dados.encode_s16(i * 2, v)

	var h := PackedByteArray()
	h.resize(44)
	_escrever_txt(h, 0, "RIFF")
	h.encode_u32(4, 36 + n * 2)
	_escrever_txt(h, 8, "WAVE")
	_escrever_txt(h, 12, "fmt ")
	h.encode_u32(16, 16)
	h.encode_u16(20, 1)
	h.encode_u16(22, 1)
	h.encode_u32(24, int(TAXA_SAIDA))
	h.encode_u32(28, int(TAXA_SAIDA) * 2)
	h.encode_u16(32, 2)
	h.encode_u16(34, 16)
	_escrever_txt(h, 36, "data")
	h.encode_u32(40, n * 2)

	h.append_array(dados)
	return h


func _escrever_txt(b: PackedByteArray, pos: int, txt: String) -> void:
	for i in txt.length():
		b[pos + i] = txt.unicode_at(i)


# ============================================================
# GROQ (Whisper)
# ============================================================

func _transcrever(wav: PackedByteArray) -> void:
	if groq_key.strip_edges() == "":
		status_changed.emit("Falta a chave da Groq nos ouvidos.")
		return

	transcrevendo = true
	status_changed.emit("Transcrevendo...")

	var b := "----katsumiboundary"
	var body := PackedByteArray()
	var campos := {
		"model": modelo,
		"language": "pt",
		"temperature": "0",
		"response_format": "verbose_json"
	}
	for nome in campos:
		body.append_array((
			"--%s\r\nContent-Disposition: form-data; name=\"%s\"\r\n\r\n%s\r\n"
			% [b, nome, campos[nome]]
		).to_utf8_buffer())

	body.append_array((
		"--%s\r\nContent-Disposition: form-data; name=\"file\"; filename=\"fala.wav\"\r\nContent-Type: audio/wav\r\n\r\n"
		% b
	).to_utf8_buffer())
	body.append_array(wav)
	body.append_array(("\r\n--%s--\r\n" % b).to_utf8_buffer())

	var headers := PackedStringArray([
		"Authorization: Bearer " + groq_key.strip_edges(),
		"Content-Type: multipart/form-data; boundary=" + b
	])

	var erro := http.request_raw(
		"https://api.groq.com/openai/v1/audio/transcriptions",
		headers,
		HTTPClient.METHOD_POST,
		body
	)
	if erro != OK:
		transcrevendo = false
		status_changed.emit("Não consegui enviar o áudio (%s)." % erro)


func _on_transcrito(result: int, code: int, _h, body: PackedByteArray) -> void:
	transcrevendo = false

	if result != HTTPRequest.RESULT_SUCCESS:
		status_changed.emit("Falha de conexão com a Groq.")
		return

	if code == 429:
		aguardando = 10.0
		status_changed.emit("Limite da Groq atingido. Esperando um pouco.")
		return

	if code != 200:
		print("GROQ ERRO ", code, ": ", body.get_string_from_utf8())
		status_changed.emit("Groq retornou erro %s." % code)
		return

	var dados = JSON.parse_string(body.get_string_from_utf8())
	if typeof(dados) != TYPE_DICTIONARY:
		return

	var texto := str(dados.get("text", "")).strip_edges()
	if _eh_lixo(texto):
		return

	# Descarta quando o Whisper "não tem certeza" de que havia fala.
	var segmentos = dados.get("segments", [])
	if typeof(segmentos) == TYPE_ARRAY and segmentos.size() > 0:
		var soma_nsp := 0.0
		var soma_lp := 0.0
		var maior_cr := 0.0
		for s in segmentos:
			soma_nsp += float(s.get("no_speech_prob", 0.0))
			soma_lp += float(s.get("avg_logprob", 0.0))
			maior_cr = maxf(maior_cr, float(s.get("compression_ratio", 0.0)))
		var n := float(segmentos.size())
		var nsp := soma_nsp / n
		var lp := soma_lp / n
		if debug_db:
			print("WHISPER | no_speech: ", snappedf(nsp, 0.01),
				" | logprob: ", snappedf(lp, 0.01),
				" | compressao: ", snappedf(maior_cr, 0.01),
				" | texto: ", texto)
		if nsp > 0.5 or lp < -1.0 or maior_cr > 2.4:
			status_changed.emit("Não entendi direito. Pode repetir?")
			return

	_decidir(texto)


# O Whisper às vezes inventa frases quando o áudio é quase vazio.
func _eh_lixo(texto: String) -> bool:
	var low := texto.to_lower()

	# Precisa ter pelo menos 2 letras ou números (descarta "...", "?", etc.).
	var letras := 0
	for i in low.length():
		var c := low.unicode_at(i)
		if (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c >= 192:
			letras += 1
	if letras < 2:
		return true

	for termo in [
		"obrigado por assistir", "obrigada por assistir",
		"legendas pela comunidade", "legendado por",
		"amara.org", "inscreva-se", "até a próxima"
	]:
		if low.contains(termo):
			return true
	return false


# ============================================================
# QUEM ESTÁ FALANDO COM ELA?
# ============================================================

func _decidir(texto: String) -> void:
	if not apenas_quando_chamada:
		_enviar(texto)
		return

	if _citou_nome(texto):
		_enviar(texto)
		return

	if janela_conversa > 0.0 and _agora() - _ultima_dela < janela_conversa:
		_enviar(texto)
		return

	if usar_classificador and groq_key.strip_edges() != "":
		_classificar(texto)
		return

	_ignorar(texto)


func _enviar(texto: String) -> void:
	aguardando = ESPERA_MAX
	_ultima_dela = _agora()
	print("OUVI (para ela): ", texto)
	fala_reconhecida.emit(texto)


func _ignorar(texto: String) -> void:
	print("OUVI (ignorado, não era com ela): ", texto)
	status_changed.emit("Ouvindo (não era comigo).")
	ouvida_ignorada.emit(texto)


# ---------- nome citado (aceita erros de transcrição) ----------

func _citou_nome(texto: String) -> bool:
	var limpo := _normalizar(texto)
	var todos: Array = nomes + apelidos

	for palavra in limpo.split(" ", false):
		for nome in todos:
			var n := _normalizar(str(nome)).strip_edges()
			if n == "":
				continue
			if palavra == n:
				return true
			var tol := 0
			if n.length() >= 7:
				tol = 2
			elif n.length() >= 5:
				tol = 1
			if tol > 0 and _distancia(palavra, n) <= tol:
				return true
	return false


func _normalizar(t: String) -> String:
	var s := t.to_lower()
	var de := "áàâãäéèêëíìîïóòôõöúùûüç"
	var para := "aaaaaeeeeiiiiooooouuuuc"
	var r := ""
	for i in s.length():
		var ch := s[i]
		var k := de.find(ch)
		if k >= 0:
			ch = para[k]
		var c := ch.unicode_at(0)
		if (c >= 97 and c <= 122) or (c >= 48 and c <= 57):
			r += ch
		else:
			r += " "
	return r


func _distancia(a: String, b: String) -> int:
	var la := a.length()
	var lb := b.length()
	if absi(la - lb) > 3:
		return 99

	var prev := PackedInt32Array()
	prev.resize(lb + 1)
	var cur := PackedInt32Array()
	cur.resize(lb + 1)

	for j in lb + 1:
		prev[j] = j

	for i in range(1, la + 1):
		cur[0] = i
		for j in range(1, lb + 1):
			var custo := 1
			if a[i - 1] == b[j - 1]:
				custo = 0
			cur[j] = mini(
				mini(prev[j] + 1, cur[j - 1] + 1),
				prev[j - 1] + custo
			)
		var tmp := prev
		prev = cur
		cur = tmp

	return prev[lb]


# ---------- "o assunto é ela?" (classificador rápido) ----------

func _classificar(texto: String) -> void:
	transcrevendo = true
	_texto_pendente = texto
	status_changed.emit("Verificando se é comigo...")

	var corpo := {
		"model": modelo_classificador,
		"temperature": 0,
		"max_tokens": 3,
		"messages": [
			{"role": "system", "content": PROMPT_CLASSIFICADOR},
			{"role": "user", "content": texto}
		]
	}

	var headers := PackedStringArray([
		"Authorization: Bearer " + groq_key.strip_edges(),
		"Content-Type: application/json"
	])

	var erro := http_cls.request(
		"https://api.groq.com/openai/v1/chat/completions",
		headers,
		HTTPClient.METHOD_POST,
		JSON.stringify(corpo)
	)
	if erro != OK:
		transcrevendo = false
		_texto_pendente = ""
		_ignorar(texto)


func _on_classificado(result: int, code: int, _h, body: PackedByteArray) -> void:
	transcrevendo = false
	var texto := _texto_pendente
	_texto_pendente = ""

	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		print("CLASSIFICADOR ERRO ", code, ": ", body.get_string_from_utf8())
		_ignorar(texto)
		return

	var resposta := ""
	var dados = JSON.parse_string(body.get_string_from_utf8())
	if typeof(dados) == TYPE_DICTIONARY:
		var escolhas = dados.get("choices", [])
		if typeof(escolhas) == TYPE_ARRAY and escolhas.size() > 0:
			var msg = escolhas[0].get("message", {})
			resposta = str(msg.get("content", "")).strip_edges().to_upper()

	if debug_db:
		print("CLASSIFICADOR | resposta: ", resposta, " | texto: ", texto)

	if resposta.begins_with("SIM"):
		_enviar(texto)
	else:
		_ignorar(texto)
