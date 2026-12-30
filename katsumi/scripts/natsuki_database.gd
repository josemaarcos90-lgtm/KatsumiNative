extends RefCounted

const BANCO_INICIAL := "res://data/natsuki.db"
const BANCO_USUARIO := "user://natsuki.db"

var db: SQLite


# ============================================================
# INICIALIZAÇÃO
# ============================================================

func iniciar() -> bool:
	if not FileAccess.file_exists(BANCO_USUARIO):
		print("DB: primeira execução, copiando banco da Natsuki...")

		var erro := DirAccess.copy_absolute(
			ProjectSettings.globalize_path(BANCO_INICIAL),
			ProjectSettings.globalize_path(BANCO_USUARIO)
		)

		if erro != OK:
			push_error(
				"DB: falha ao copiar natsuki.db. Código: "
				+ str(erro)
			)
			return false

	db = SQLite.new()
	db.path = BANCO_USUARIO

	if not db.open_db():
		push_error(
			"DB: não foi possível abrir natsuki.db"
		)
		return false

	print("DB: conectado")
	return true


func fechar() -> void:
	if db != null:
		db.close_db()
		db = null


# ============================================================
# EMOTION CORE - PERSISTÊNCIA
# ============================================================

func carregar_emocao() -> Dictionary:
	if db == null:
		return {}

	if not db.query("""
		SELECT valence, irritation, updated_at
		FROM emotional_state
		WHERE id = 1
		LIMIT 1
	"""):
		push_error(
			"DB: erro lendo emotional_state"
		)
		return {}

	if db.query_result.is_empty():
		push_error(
			"DB: emotional_state id=1 não encontrado"
		)
		return {}

	var row: Dictionary = db.query_result[0]

	return {
		"valence": float(
			row.get("valence", 0.0)
		),
		"irritation": float(
			row.get("irritation", 0.0)
		),
		"updated_at": str(
			row.get("updated_at", "")
		)
	}


func salvar_emocao(
	valence: float,
	irritation: float
) -> bool:
	if db == null:
		return false

	valence = clampf(
		valence,
		-1.0,
		1.0
	)

	irritation = clampf(
		irritation,
		0.0,
		1.0
	)

	var sql := """
		UPDATE emotional_state
		SET
			valence = ?,
			irritation = ?,
			updated_at = CURRENT_TIMESTAMP
		WHERE id = 1
	"""

	var params := [
		valence,
		irritation
	]

	if not db.query_with_bindings(
		sql,
		params
	):
		push_error(
			"DB: erro salvando emoção"
		)
		return false

	return true


func calcular_horas_desde_update(
	updated_at: String
) -> float:
	updated_at = updated_at.strip_edges()

	if updated_at == "":
		return 0.0

	var data_iso: String = (
		updated_at.replace(" ", "T")
	)

	var unix_update: int = (
		Time.get_unix_time_from_datetime_string(
			data_iso
		)
	)

	if unix_update <= 0:
		push_error(
			"DB: updated_at inválido: "
			+ updated_at
		)
		return 0.0

	var unix_agora: int = int(
		Time.get_unix_time_from_system()
	)

	var segundos: int = (
		unix_agora - unix_update
	)

	if segundos <= 0:
		return 0.0

	var horas: float = (
		float(segundos) / 3600.0
	)

	return minf(
		horas,
		168.0
	)


# ============================================================
# HABIT CORE - LEITURA
# ============================================================

func carregar_habitos_ativos(
	limite: int = 8
) -> Array:
	if db == null:
		return []

	var sql := """
		SELECT
			id,
			habit_key,
			kind,
			description,
			source,
			strength,
			exposures,
			self_uses,
			stage,
			active,
			last_seen,
			last_used,
			updated_at
		FROM habits
		WHERE active = 1
		  AND stage IN (
			'emerging',
			'established'
		  )
		ORDER BY
			strength DESC,
			last_seen DESC
		LIMIT ?
	"""

	if not db.query_with_bindings(
		sql,
		[limite]
	):
		push_error(
			"DB: erro lendo hábitos ativos"
		)
		return []

	return db.query_result.duplicate(true)


func contexto_habitos_ativos(
	limite: int = 8
) -> String:
	var habitos: Array = (
		carregar_habitos_ativos(limite)
	)

	if habitos.is_empty():
		return (
			"Nenhum hábito adquirido consolidado ainda."
		)

	var linhas: Array[String] = []

	for habito in habitos:
		var descricao: String = str(
			habito.get(
				"description",
				""
			)
		).strip_edges()

		var forca: float = float(
			habito.get(
				"strength",
				0.0
			)
		)

		if descricao == "":
			continue

		linhas.append(
			"- %s (força %.2f)"
			% [
				descricao,
				forca
			]
		)

	if linhas.is_empty():
		return (
			"Nenhum hábito adquirido consolidado ainda."
		)

	return "\n".join(linhas)


func buscar_habito(
	habit_key: String
) -> Dictionary:
	if db == null:
		return {}

	var sql := """
		SELECT
			id,
			habit_key,
			kind,
			description,
			source,
			strength,
			exposures,
			self_uses,
			stage,
			active,
			last_seen,
			last_used,
			updated_at
		FROM habits
		WHERE habit_key = ?
		LIMIT 1
	"""

	if not db.query_with_bindings(
		sql,
		[habit_key]
	):
		return {}

	if db.query_result.is_empty():
		return {}

	return Dictionary(
		db.query_result[0]
	).duplicate(true)


# ============================================================
# HABIT CORE - FILTROS
# ============================================================

func desativar_habitos_de_abreviacao() -> bool:
	if db == null:
		push_error(
			"DB: banco não inicializado"
		)
		return false

	var chaves_bloqueadas: Array = [
		"ling:vc",
		"ling:ta"
	]

	var sql := """
		UPDATE habits
		SET
			active = 0,
			updated_at = CURRENT_TIMESTAMP
		WHERE habit_key IN (?, ?)
	"""

	if not db.query_with_bindings(
		sql,
		chaves_bloqueadas
	):
		push_error(
			"DB: erro ao desativar hábitos de abreviação"
		)
		return false

	print(
		"DB: hábitos de abreviação desativados"
	)

	return true


func _habito_bloqueado(
	habit_key: String
) -> bool:
	var bloqueados: Array[String] = [
		"ling:vc",
		"ling:vcs",
		"ling:pq",
		"ling:q",
		"ling:tb",
		"ling:tbm",
		"ling:blz",
		"ling:mn",
		"ling:ta",
		"ling:to"
	]

	return habit_key in bloqueados


func _forma_linguistica_bloqueada(
	valor: String
) -> bool:
	var forma := (
		valor
		.strip_edges()
		.to_lower()
	)

	var bloqueadas: Array[String] = [
		"vc",
		"vcs",
		"pq",
		"q",
		"tb",
		"tbm",
		"blz",
		"mn",
		"ta",
		"to"
	]

	return forma in bloqueadas


func _forma_linguistica_distintiva(
	token: String
) -> bool:
	var t := (
		token
		.strip_edges()
		.to_lower()
	)

	if t == "":
		return false

	if _forma_linguistica_bloqueada(t):
		return false

	var formas: Array[String] = [
		"pow",
		"pô",
		"mano",
		"oxi",
		"sla",
		"tá",
		"tô",
		"kkk",
		"kkkk",
		"kkkkk",
		"ksks",
		"kakaka"
	]

	if t in formas:
		return true

	# kkkkkkk...
	if t.length() >= 3:
		var so_k := true

		for caractere in t:
			if caractere != "k":
				so_k = false
				break

		if so_k:
			return true

	return false

# ============================================================
# HABIT CORE - LIMPEZA DE HÁBITOS LINGUÍSTICOS ANTIGOS
# ============================================================

func limpar_habitos_linguisticos_invalidos() -> Array[String]:
	if db == null:
		push_error(
			"HABIT CORE: banco não inicializado para limpeza"
		)
		return []

	var sql := """
		SELECT
			id,
			habit_key
		FROM habits
		WHERE active = 1
		  AND habit_key LIKE 'ling:%'
		ORDER BY id
	"""

	if not db.query(sql):
		push_error(
			"HABIT CORE: erro lendo hábitos para limpeza"
		)
		return []

	var habitos: Array = (
		db.query_result.duplicate(true)
	)

	var desativados: Array[String] = []

	for habito in habitos:
		var habit_id: int = int(
			habito.get(
				"id",
				0
			)
		)

		var habit_key: String = str(
			habito.get(
				"habit_key",
				""
			)
		)

		if habit_id <= 0 or habit_key == "":
			continue

		var forma: String = (
			habit_key
			.trim_prefix("ling:")
			.replace("_", " ")
			.strip_edges()
			.to_lower()
		)

		if forma == "":
			continue

		# --------------------------------------------
		# Usa a MESMA regra atual do Self-Use.
		#
		# Palavra:
		# precisa ser uma forma distintiva.
		#
		# Frase:
		# precisa conter pelo menos uma forma
		# distintiva.
		# --------------------------------------------

		var partes: PackedStringArray = forma.split(
			" ",
			false
		)

		var valido: bool = false

		if partes.size() == 1:
			valido = (
				_forma_linguistica_distintiva(
					partes[0]
				)
			)

		else:
			for parte in partes:
				if _forma_linguistica_distintiva(
					parte
				):
					valido = true
					break

		if valido:
			continue

		# --------------------------------------------
		# NÃO DELETA.
		# Só desativa o hábito antigo.
		#
		# habit_history e habit_observations
		# permanecem intactos.
		# --------------------------------------------

		var ok: bool = (
			db.query_with_bindings(
				"""
				UPDATE habits
				SET
					active = 0,
					updated_at = CURRENT_TIMESTAMP
				WHERE id = ?
				""",
				[habit_id]
			)
		)

		if not ok:
			push_error(
				"HABIT CORE: erro desativando hábito inválido: "
				+ habit_key
			)
			continue

		desativados.append(
			habit_key
		)

		print(
			"HABIT CORE | LIMPEZA | DESATIVADO: ",
			habit_key
		)

	print(
		"HABIT CORE | LIMPEZA CONCLUÍDA | TOTAL: ",
		desativados.size()
	)

	return desativados

func _normalizar_habit_key(
	valor: String
) -> String:
	var resultado := (
		valor
		.strip_edges()
		.to_lower()
	)

	while "  " in resultado:
		resultado = resultado.replace(
			"  ",
			" "
		)

	resultado = resultado.replace(
		" ",
		"_"
	)

	return "ling:" + resultado


# ============================================================
# HABIT CORE - CANDIDATOS
# ============================================================

func registrar_candidato_habito(
	habit_key: String,
	kind: String,
	description: String,
	source: String = "experience"
) -> bool:
	if db == null:
		push_error(
			"DB: banco não inicializado"
		)
		return false

	var key := (
		habit_key
		.strip_edges()
		.to_lower()
	)

	var desc := (
		description.strip_edges()
	)

	if key == "" or desc == "":
		return false

	if _habito_bloqueado(key):
		print(
			"HABIT CORE: ignorando abreviação: ",
			key
		)
		return false

	# --------------------------------------------------------
	# PROCURA CANDIDATO EXISTENTE
	# --------------------------------------------------------

	var sql_busca := """
		SELECT id
		FROM habits
		WHERE habit_key = ?
		LIMIT 1
	"""

	if not db.query_with_bindings(
		sql_busca,
		[key]
	):
		push_error(
			"DB: erro procurando hábito: "
			+ key
		)
		return false

	if not db.query_result.is_empty():
		var habit_id := int(
			db.query_result[0].get(
				"id",
				0
			)
		)

		var sql_update := """
			UPDATE habits
			SET
				exposures = exposures + 1,
				last_seen = CURRENT_TIMESTAMP,
				updated_at = CURRENT_TIMESTAMP
			WHERE id = ?
		"""

		if not db.query_with_bindings(
			sql_update,
			[habit_id]
		):
			push_error(
				"DB: erro atualizando exposição: "
				+ key
			)
			return false

		print(
			"HABIT CORE | EXPOSIÇÃO | ",
			key
		)

		return true

	# --------------------------------------------------------
	# NOVO CANDIDATO
	# --------------------------------------------------------

	var sql_insert := """
		INSERT INTO habits (
			habit_key,
			kind,
			description,
			source,
			strength,
			exposures,
			self_uses,
			stage,
			active
		)
		VALUES (
			?,
			?,
			?,
			?,
			0.0,
			1,
			0,
			'candidate',
			1
		)
	"""

	if not db.query_with_bindings(
		sql_insert,
		[
			key,
			kind.left(40),
			desc.left(300),
			source.left(40)
		]
	):
		push_error(
			"DB: erro criando candidato: "
			+ key
		)
		return false

	print(
		"HABIT CORE | NOVO CANDIDATO | ",
		key
	)

	return true


# ============================================================
# HABIT CORE - OBSERVAÇÕES
# ============================================================

func observar_habito(
	habit_id: int,
	direction: float,
	strength: float,
	source: String,
	evidence: String = ""
) -> bool:
	if db == null:
		return false

	direction = clampf(
		direction,
		-1.0,
		1.0
	)

	strength = clampf(
		strength,
		0.0,
		1.0
	)

	if absf(direction) < 0.05:
		return false

	if strength < 0.05:
		return false

	var sql_existe := """
		SELECT id
		FROM habits
		WHERE id = ?
		  AND active = 1
		LIMIT 1
	"""

	if not db.query_with_bindings(
		sql_existe,
		[habit_id]
	):
		return false

	if db.query_result.is_empty():
		return false

	var sql_insert := """
		INSERT INTO habit_observations (
			habit_id,
			direction,
			strength,
			source,
			evidence
		)
		VALUES (?, ?, ?, ?, ?)
	"""

	if not db.query_with_bindings(
		sql_insert,
		[
			habit_id,
			direction,
			strength,
			source.left(40),
			evidence.left(500)
		]
	):
		push_error(
			"HABIT CORE: erro registrando observação"
		)
		return false

	print(
		"HABIT CORE | OBSERVAÇÃO | ID: ",
		habit_id,
		" | DIREÇÃO: ",
		direction,
		" | FORÇA: ",
		strength
	)

	return true


# ============================================================
# HABIT CORE - DESCOBERTA NA FALA DO MARCOS
# ============================================================

func descobrir_candidatos_habito(
	texto: String,
	speaker: String = "user"
) -> Array[String]:
	var original := (
		texto.strip_edges()
	)

	if original == "":
		return []

	if original.length() > 500:
		return []

	var low := original.to_lower()

	var ignorar_se_contem: Array[String] = [
		"traceback",
		"select ",
		"insert ",
		"update ",
		"def ",
		"class ",
		"import ",
		"return ",
		"http://",
		"https://",
		"/data/data/",
		"error:",
		"warning:"
	]

	for trecho in ignorar_se_contem:
		if trecho in low:
			return []

	# --------------------------------------------------------
	# TOKENIZAÇÃO
	# --------------------------------------------------------

	var regex := RegEx.new()

	var regex_erro: Error = regex.compile(
		"[\\p{L}\\p{N}À-ÿ']+"
	)

	if regex_erro != OK:
		push_error(
			"HABIT CORE: regex de tokenização inválida"
		)
		return []

	var matches := regex.search_all(low)

	var tokens: Array[String] = []

	for resultado in matches:
		var token: String = (
			resultado.get_string()
		)

		if token != "":
			tokens.append(token)

	if tokens.is_empty():
		return []

	# --------------------------------------------------------
	# DESCOBERTA
	# --------------------------------------------------------

	var candidatos: Array[Dictionary] = []

	# Palavras individuais.
	for token in tokens:
		if _forma_linguistica_distintiva(
			token
		):
			candidatos.append({
				"kind": "expression",
				"value": token
			})

	# Frases de 2 e 3 palavras.
	for tamanho in [2, 3]:
		if tokens.size() < tamanho:
			continue

		for i in range(
			tokens.size() - tamanho + 1
		):
			var trecho_tokens: Array[String] = []

			for j in range(tamanho):
				trecho_tokens.append(
					tokens[i + j]
				)

			var possui_distintivo := false

			for token in trecho_tokens:
				if _forma_linguistica_distintiva(
					token
				):
					possui_distintivo = true
					break

			if not possui_distintivo:
				continue

			var valor := " ".join(
				trecho_tokens
			)

			candidatos.append({
				"kind": "phrase",
				"value": valor
			})

	# --------------------------------------------------------
	# REGISTRO
	# --------------------------------------------------------

	var vistos: Dictionary = {}
	var descobertos: Array[String] = []

	for candidato in candidatos:
		var valor: String = str(
			candidato.get(
				"value",
				""
			)
		)

		var kind: String = str(
			candidato.get(
				"kind",
				"expression"
			)
		)

		var habit_key := (
			_normalizar_habit_key(valor)
		)

		if vistos.has(habit_key):
			continue

		vistos[habit_key] = true

		if _habito_bloqueado(habit_key):
			continue

		var anterior: Dictionary = (
			buscar_habito(habit_key)
		)

		var exposicoes_anteriores := 0

		if not anterior.is_empty():
			exposicoes_anteriores = int(
				anterior.get(
					"exposures",
					0
				)
			)

		if not registrar_candidato_habito(
			habit_key,
			kind,
			"usar '%s' ocasionalmente" % valor,
			speaker + "_language"
		):
			continue

		var atual: Dictionary = (
			buscar_habito(habit_key)
		)

		if atual.is_empty():
			continue

		var habit_id := int(
			atual.get(
				"id",
				0
			)
		)

		# Primeira exposição cria o candidato.
		# Da segunda em diante gera evidência.
		if exposicoes_anteriores >= 1:
			var forca_observacao := minf(
				0.35,
				0.12
				+ float(
					exposicoes_anteriores
				)
				* 0.025
			)

			observar_habito(
				habit_id,
				1.0,
				forca_observacao,
				speaker + "_repetition",
				valor
			)

		descobertos.append(habit_key)

	var mudancas: Array = (
		refletir_habitos()
	)

	if not mudancas.is_empty():
		print(
			"HABIT CORE | MUDANÇAS: ",
			mudancas
		)

	return descobertos


# ============================================================
# HABIT CORE - SELF USE
# ============================================================

func registrar_usos_proprios_habitos(
	texto_resposta: String
) -> Array[String]:
	if db == null:
		return []

	var texto: String = (
		texto_resposta
		.strip_edges()
		.to_lower()
	)

	if texto == "":
		return []

	# Pega os hábitos linguísticos existentes.
	# Self-use serve apenas para registrar que a Natsuki
	# realmente incorporou/usou aquele hábito.
	#
	# IMPORTANTE:
	# o próprio uso da Natsuki NÃO aumenta strength.
	# Strength deve depender de evidências externas,
	# principalmente das exposições vindas de Marcos.

	var sql := """
		SELECT
			id,
			habit_key,
			kind,
			description,
			source,
			strength,
			exposures,
			self_uses,
			stage,
			active
		FROM habits
		WHERE active = 1
		  AND habit_key LIKE 'ling:%'
		ORDER BY id
	"""

	if not db.query(sql):
		push_error(
			"HABIT CORE: erro lendo hábitos para self-use"
		)
		return []

	var habitos: Array = (
		db.query_result.duplicate(true)
	)

	var usados: Array[String] = []

	for habito in habitos:
		var habit_id: int = int(
			habito.get("id", 0)
		)

		var habit_key: String = str(
			habito.get("habit_key", "")
		)

		if habit_id <= 0 or habit_key == "":
			continue

		var forma: String = (
			habit_key
			.trim_prefix("ling:")
			.replace("_", " ")
			.strip_edges()
			.to_lower()
		)

		if forma == "":
			continue

		if _forma_linguistica_bloqueada(
			forma
		):
			continue

		# ================================================
		# FILTRO DE QUALIDADE
		# ================================================

		var partes: PackedStringArray = forma.split(
			" ",
			false
		)

		var valido_para_self_use: bool = false

		if partes.size() == 1:
			valido_para_self_use = (
				_forma_linguistica_distintiva(
					partes[0]
				)
			)

		else:
			for parte in partes:
				if _forma_linguistica_distintiva(
					parte
				):
					valido_para_self_use = true
					break

		if not valido_para_self_use:
			continue

		if not _texto_contem_forma_habito(
			texto,
			forma
		):
			continue

		# ================================================
		# REGISTRA SOMENTE O USO
		#
		# NÃO chama observar_habito().
		# NÃO chama refletir_habitos().
		#
		# Assim a Natsuki não fortalece um hábito
		# simplesmente por repeti-lo.
		# ================================================

		var atualizou: bool = (
			db.query_with_bindings(
				"""
				UPDATE habits
				SET
					self_uses = self_uses + 1,
					last_used = CURRENT_TIMESTAMP,
					updated_at = CURRENT_TIMESTAMP
				WHERE id = ?
				  AND active = 1
				""",
				[
					habit_id
				]
			)
		)

		if not atualizou:
			push_error(
				"HABIT CORE: erro registrando self-use de "
				+ habit_key
			)
			continue

		usados.append(
			habit_key
		)

		print(
			"HABIT CORE | SELF-USE | ",
			habit_key,
			" | SEM REFORÇO"
		)

	return usados
# ============================================================
# HABIT CORE - DETECÇÃO DE SELF USE
# ============================================================

func _texto_contem_forma_habito(
	texto: String,
	forma: String
) -> bool:
	var regex := RegEx.new()

	var forma_escapada: String = (
		_regex_escape(forma)
	)

	var padrao: String = (
		"(^|[^\\p{L}\\p{N}])"
		+ forma_escapada
		+ "([^\\p{L}\\p{N}]|$)"
	)

	var erro: Error = regex.compile(
		padrao
	)

	if erro != OK:
		push_error(
			"HABIT CORE: regex de self-use inválida: "
			+ forma
		)
		return false

	return regex.search(texto) != null


func _regex_escape(
	texto: String
) -> String:
	var resultado: String = texto

	var especiais: Array[String] = [
		"\\",
		".",
		"+",
		"*",
		"?",
		"^",
		"$",
		"(",
		")",
		"[",
		"]",
		"{",
		"}",
		"|"
	]

	for caractere in especiais:
		resultado = resultado.replace(
			caractere,
			"\\" + caractere
		)

	return resultado


# ============================================================
# HABIT CORE - ESTÁGIOS
# ============================================================

func _estagio_habito(
	forca: float
) -> String:
	forca = clampf(
		forca,
		0.0,
		1.0
	)

	if forca >= 0.60:
		return "established"

	if forca >= 0.25:
		return "emerging"

	return "candidate"


# ============================================================
# HABIT CORE - REFLEXÃO
# ============================================================

func refletir_habitos(
	min_evidencias: int = 3,
	passo_maximo: float = 0.12
) -> Array:
	if db == null:
		return []

	var mudancas: Array = []

	var sql_habitos := """
		SELECT *
		FROM habits
		WHERE active = 1
		ORDER BY id
	"""

	if not db.query(sql_habitos):
		push_error(
			"HABIT CORE: erro lendo hábitos para reflexão"
		)
		return []

	var habitos: Array = (
		db.query_result.duplicate(true)
	)

	for habito in habitos:
		var habit_id := int(
			habito.get(
				"id",
				0
			)
		)

		var sql_obs := """
			SELECT *
			FROM habit_observations
			WHERE habit_id = ?
			  AND applied = 0
			ORDER BY id
			LIMIT 20
		"""

		if not db.query_with_bindings(
			sql_obs,
			[habit_id]
		):
			continue

		var observacoes: Array = (
			db.query_result.duplicate(true)
		)

		if (
			observacoes.size()
			< min_evidencias
		):
			continue

		var peso: float = 0.0
		var soma: float = 0.0

		for obs in observacoes:
			var direcao := float(
				obs.get(
					"direction",
					0.0
				)
			)

			var forca_obs := float(
				obs.get(
					"strength",
					0.0
				)
			)

			peso += forca_obs
			soma += (
				direcao
				* forca_obs
			)

		if peso <= 0.0:
			continue

		var media: float = (
			soma / peso
		)

		# Evidência contraditória/ambígua:
		# ainda não consome as observações.
		if absf(media) < 0.25:
			continue

		var velho := float(
			habito.get(
				"strength",
				0.0
			)
		)

		var old_stage := str(
			habito.get(
				"stage",
				"candidate"
			)
		)

		var delta: float = (
			media * 0.10
		)

		delta = clampf(
			delta,
			-passo_maximo,
			passo_maximo
		)

		var novo := clampf(
			velho + delta,
			0.0,
			1.0
		)

		var new_stage := old_stage

		if delta < 0.0:
			if old_stage == "established":
				new_stage = "fading"

			elif old_stage == "fading":
				new_stage = "fading"

			elif old_stage == "emerging":
				if novo < 0.25:
					new_stage = "fading"
				else:
					new_stage = "emerging"

			else:
				new_stage = (
					_estagio_habito(novo)
				)

		else:
			# Reforço positivo pode recuperar
			# um hábito em fading.
			new_stage = (
				_estagio_habito(novo)
			)

		var desativar: bool = (
			novo <= 0.03
		)

		# ----------------------------------------------------
		# MARCA OBSERVAÇÕES COMO APLICADAS
		# ----------------------------------------------------

		for obs in observacoes:
			var obs_id := int(
				obs.get(
					"id",
					0
				)
			)

			if obs_id <= 0:
				continue

			db.query_with_bindings(
				"""
				UPDATE habit_observations
				SET applied = 1
				WHERE id = ?
				""",
				[obs_id]
			)

		# ----------------------------------------------------
		# ATUALIZA HÁBITO
		# ----------------------------------------------------

		var ativo_novo: int = 1

		if desativar:
			ativo_novo = 0

		if not db.query_with_bindings(
			"""
			UPDATE habits
			SET
				strength = ?,
				stage = ?,
				active = ?,
				updated_at = CURRENT_TIMESTAMP
			WHERE id = ?
			""",
			[
				novo,
				new_stage,
				ativo_novo,
				habit_id
			]
		):
			push_error(
				"HABIT CORE: erro atualizando reflexão do hábito "
				+ str(habit_id)
			)
			continue

		# ----------------------------------------------------
		# HISTÓRICO
		# ----------------------------------------------------

		var reason: String = (
			"reflexão; evidências=%d; média=%.3f"
			% [
				observacoes.size(),
				media
			]
		)

		if (
			absf(novo - velho) >= 0.0001
			or new_stage != old_stage
		):
			var historico_ok: bool = (
				db.query_with_bindings(
					"""
					INSERT INTO habit_history (
						habit_id,
						old_strength,
						new_strength,
						old_stage,
						new_stage,
						reason
					)
					VALUES (?, ?, ?, ?, ?, ?)
					""",
					[
						habit_id,
						velho,
						novo,
						old_stage,
						new_stage,
						reason
					]
				)
			)

			if not historico_ok:
				push_error(
					"HABIT CORE: erro salvando habit_history"
				)

		var mudanca := {
			"id": habit_id,
			"habit_key": str(
				habito.get(
					"habit_key",
					""
				)
			),
			"old_strength": velho,
			"new_strength": novo,
			"old_stage": old_stage,
			"new_stage": new_stage,
			"evidence_count": observacoes.size(),
			"average_direction": media
		}

		mudancas.append(mudanca)

		print(
			"HABIT CORE | REFLEXÃO | ",
			mudanca
		)

	return mudancas

# ============================================================
# HABIT CORE - DIAGNÓSTICO DO HISTÓRICO
# ============================================================

func diagnosticar_historico_habitos(
	limite: int = 10
) -> Array:
	if db == null:
		push_error(
			"HABIT CORE: banco não inicializado para diagnóstico"
		)
		return []

	var sql := """
		SELECT
			hh.id,
			h.habit_key,
			hh.old_strength,
			hh.new_strength,
			hh.old_stage,
			hh.new_stage,
			hh.reason,
			hh.created_at
		FROM habit_history AS hh
		INNER JOIN habits AS h
			ON h.id = hh.habit_id
		ORDER BY hh.id DESC
		LIMIT ?
	"""

	if not db.query_with_bindings(
		sql,
		[limite]
	):
		push_error(
			"HABIT CORE: erro lendo habit_history"
		)
		return []

	var historico: Array = (
		db.query_result.duplicate(true)
	)

	print("")
	print("=== HABIT HISTORY ===")

	if historico.is_empty():
		print(
			"HABIT HISTORY: nenhum registro encontrado"
		)
		return historico

	print(
		"REGISTROS: ",
		historico.size()
	)

	for registro in historico:
		print(
			"HISTORY | ",
			registro.get(
				"habit_key",
				"?"
			),
			" | ",
			registro.get(
				"old_strength",
				0.0
			),
			" -> ",
			registro.get(
				"new_strength",
				0.0
			),
			" | ",
			registro.get(
				"old_stage",
				"?"
			),
			" -> ",
			registro.get(
				"new_stage",
				"?"
			),
			" | REASON: ",
			registro.get(
				"reason",
				""
			),
			" | DATA: ",
			registro.get(
				"created_at",
				""
			)
		)

	print("=== FIM HABIT HISTORY ===")
	print("")

	return historico

# ============================================================
# CONVERSATION MEMORY
# ============================================================

# ============================================================
# CONVERSATION MEMORY
# ============================================================

func preparar_conversation_memory() -> bool:
	if db == null:
		push_error(
			"CONVERSATION MEMORY: banco não inicializado"
		)
		return false

	# O banco original da Natsuki já possui esta tabela.
	# Mantemos o schema:
	#
	# id
	# session_id
	# speaker
	# content
	# created_at

	var ok: bool = db.query(
		"""
		SELECT name
		FROM sqlite_master
		WHERE type = 'table'
		  AND name = 'conversation_messages'
		LIMIT 1
		"""
	)

	if not ok:
		push_error(
			"CONVERSATION MEMORY: erro verificando tabela"
		)
		return false

	if db.query_result.is_empty():
		push_error(
			"CONVERSATION MEMORY: tabela original não encontrada"
		)
		return false

	print(
		"CONVERSATION MEMORY: tabela original pronta"
	)

	return true


func registrar_mensagem_conversa(
	speaker: String,
	content: String,
	session_id: String = "main"
) -> bool:
	if db == null:
		push_error(
			"CONVERSATION MEMORY: banco não inicializado"
		)
		return false

	var speaker_limpo: String = (
		speaker
		.strip_edges()
		.to_lower()
	)

	var content_limpo: String = (
		content.strip_edges()
	)

	var session_limpa: String = (
		session_id.strip_edges()
	)

	if session_limpa == "":
		session_limpa = "main"

	# ========================================================
	# COMPATIBILIDADE COM O SCHEMA ORIGINAL
	# ========================================================
	#
	# O banco original aceita:
	#
	# user
	# natsuki
	#
	# O código da API usa "assistant", então convertemos
	# antes de persistir.
	# ========================================================

	if speaker_limpo == "assistant":
		speaker_limpo = "natsuki"

	if (
		speaker_limpo != "user"
		and speaker_limpo != "natsuki"
	):
		push_error(
			"CONVERSATION MEMORY: speaker inválido: "
			+ speaker_limpo
		)
		return false

	if content_limpo == "":
		return false

	var ok: bool = db.query_with_bindings(
		"""
		INSERT INTO conversation_messages (
			session_id,
			speaker,
			content
		)
		VALUES (?, ?, ?)
		""",
		[
			session_limpa,
			speaker_limpo,
			content_limpo
		]
	)

	if not ok:
		push_error(
			"CONVERSATION MEMORY: falha ao salvar mensagem"
		)
		return false

	print(
		"CONVERSATION MEMORY | SALVA | ",
		session_limpa,
		" | ",
		speaker_limpo,
		" | ",
		content_limpo
	)

	return true

func carregar_mensagens_recentes(
	limite: int = 10,
	session_id: String = "main"
) -> Array:
	if db == null:
		return []

	limite = clampi(
		limite,
		1,
		100
	)

	var session_limpa: String = (
		session_id.strip_edges()
	)

	if session_limpa == "":
		session_limpa = "main"

	var ok: bool = db.query_with_bindings(
		"""
		SELECT
			id,
			session_id,
			speaker,
			content,
			created_at
		FROM conversation_messages
		WHERE session_id = ?
		ORDER BY id DESC
		LIMIT ?
		""",
		[
			session_limpa,
			limite
		]
	)

	if not ok:
		push_error(
			"CONVERSATION MEMORY: erro carregando mensagens"
		)
		return []

	var mensagens: Array = (
		db.query_result.duplicate(true)
	)

	mensagens.reverse()

	return mensagens

func diagnosticar_conversation_memory(
	limite: int = 10,
	session_id: String = "main"
) -> void:
	var mensagens: Array = (
		carregar_mensagens_recentes(
			limite,
			session_id
		)
	)

	print("")
	print("=== CONVERSATION MEMORY 7.1 ===")
	print("SESSION: ", session_id)
	print("MENSAGENS: ", mensagens.size())

	if mensagens.is_empty():
		print("(nenhuma mensagem encontrada)")
	else:
		for mensagem in mensagens:
			print(
				"MEMORY | ID: ",
				mensagem.get("id", 0),
				" | SPEAKER: ",
				mensagem.get("speaker", ""),
				" | CONTENT: ",
				mensagem.get("content", ""),
				" | DATA: ",
				mensagem.get("created_at", "")
			)

	print("=== FIM CONVERSATION MEMORY 7.1 ===")
	print("")
func carregar_mensagem_usuario_por_posicao(
	posicao: int,
	session_id: String = "main"
) -> Dictionary:
	if db == null:
		return {}

	if posicao < 1:
		return {}

	var session_limpa: String = session_id.strip_edges()

	if session_limpa == "":
		session_limpa = "main"

	# posicao = 1 -> última mensagem anterior do usuário
	# posicao = 2 -> penúltima
	# etc.
	var offset: int = posicao - 1

	var ok: bool = db.query_with_bindings(
		"""
		SELECT
			id,
			session_id,
			speaker,
			content,
			created_at
		FROM conversation_messages
		WHERE session_id = ?
		  AND speaker = 'user'
		ORDER BY id DESC
		LIMIT 1 OFFSET ?
		""",
		[
			session_limpa,
			offset
		]
	)

	if not ok:
		push_error(
			"CONVERSATION MEMORY: erro na recuperação posicional"
		)
		return {}

	if db.query_result.is_empty():
		return {}

	return db.query_result[0].duplicate(true)
# ============================================================
# CONVERSATION MEMORY - RECUPERAÇÃO POSICIONAL
# ============================================================

func carregar_fala_anterior_usuario(
	distancia: int,
	session_id: String = "main"
) -> Dictionary:
	if distancia < 1:
		return {}

	# A mensagem atual já foi salva antes desta chamada.
	# Portanto +1 ignora a própria mensagem atual.
	return carregar_mensagem_usuario_por_posicao(
		distancia + 1,
		session_id
	)

# ============================================================
# CONVERSATION MEMORY 7.4A
# BUSCA POR ASSUNTO
# ============================================================

func buscar_mensagens_usuario_por_assunto(
	termo: String,
	limite: int = 5,
	session_id: String = "main"
) -> Array[Dictionary]:
	var resultados: Array[Dictionary] = []

	if db == null:
		push_error(
			"CONVERSATION MEMORY: banco não inicializado"
		)
		return resultados

	var termo_limpo: String = termo.strip_edges()
	var session_limpa: String = session_id.strip_edges()

	if termo_limpo == "":
		return resultados

	if session_limpa == "":
		session_limpa = "main"

	limite = clampi(
		limite,
		1,
		20
	)

	var busca: String = (
		"%" + termo_limpo + "%"
	)

	var ok: bool = db.query_with_bindings(
		"""
		SELECT
			id,
			session_id,
			speaker,
			content,
			created_at
		FROM conversation_messages
		WHERE session_id = ?
		  AND speaker = 'user'
		  AND LOWER(content) LIKE LOWER(?)
		ORDER BY id DESC
		LIMIT ?
		""",
		[
			session_limpa,
			busca,
			limite
		]
	)

	if not ok:
		push_error(
			"CONVERSATION MEMORY: erro na busca por assunto"
		)
		return resultados

	for row in db.query_result:
		resultados.append(
			row.duplicate(true)
		)

	return resultados

func carregar_falas_usuario_para_busca(
	limite: int = 300,
	session_id: String = "main"
) -> Array[Dictionary]:
	var resultados: Array[Dictionary] = []

	if db == null:
		push_error(
			"CONVERSATION MEMORY: banco não inicializado"
		)
		return resultados

	var session_limpa: String = session_id.strip_edges()

	if session_limpa == "":
		session_limpa = "main"

	limite = clampi(
		limite,
		1,
		1000
	)

	var ok: bool = db.query_with_bindings(
		"""
		SELECT
			id,
			session_id,
			speaker,
			content,
			created_at
		FROM conversation_messages
		WHERE session_id = ?
		  AND speaker = 'user'
		ORDER BY id DESC
		LIMIT ?
		""",
		[
			session_limpa,
			limite
		]
	)

	if not ok:
		push_error(
			"MEMORY 7.5A: erro carregando falas para busca"
		)
		return resultados

	for row in db.query_result:
		resultados.append(
			row.duplicate(true)
		)

	return resultados

func descobrir_habitos_proprios(
	texto_resposta: String
) -> Array[String]:
	if db == null:
		return []

	var texto: String = (
		texto_resposta
		.strip_edges()
		.to_lower()
	)

	if texto == "":
		return []

	# Evita analisar respostas que parecem logs/código.
	if (
		texto.contains("=== natsuki godot ===")
		or texto.contains("=== resposta bruta analise ===")
		or texto.contains("func ")
		or texto.contains("extends ")
		or texto.contains("```")
	):
		return []

	var regex := RegEx.new()

	var erro: Error = regex.compile(
		"[a-zA-ZÀ-ÿ]+"
	)

	if erro != OK:
		push_error(
			"HABIT SELF: erro compilando regex"
		)
		return []

	var formas_encontradas: Array[String] = []

	for resultado in regex.search_all(texto):
		var forma: String = (
			resultado.get_string()
			.to_lower()
			.strip_edges()
		)

		if forma == "":
			continue

		if _forma_linguistica_bloqueada(
			forma
		):
			continue

		if not _forma_linguistica_distintiva(
			forma
		):
			continue

		if forma in formas_encontradas:
			continue

		formas_encontradas.append(
			forma
		)

	var registrados: Array[String] = []

	for forma in formas_encontradas:
		var habit_key: String = (
			"ling:" + forma
		)

		var existente: Dictionary = (
			buscar_habito(
				habit_key
			)
		)

		# ================================================
		# JÁ EXISTE
		# ================================================
		#
		# Se já existe como hábito, NÃO usamos a própria
		# resposta para fortalecê-lo.
		#
		# registrar_usos_proprios_habitos() já registra
		# self_uses separadamente.
		# ================================================

		if not existente.is_empty():
			continue

		# ================================================
		# NOVO CANDIDATO PRÓPRIO
		# ================================================

		var criado: Dictionary = (
			_registrar_candidato_habito_proprio(
				forma
			)
		)

		if criado.is_empty():
			continue

		registrados.append(
			habit_key
		)

		print(
			"HABIT SELF | NOVO CANDIDATO | ",
			habit_key
		)

	return registrados


func _registrar_candidato_habito_proprio(
	forma: String
) -> Dictionary:
	if db == null:
		return {}

	var forma_limpa: String = (
		forma
		.strip_edges()
		.to_lower()
	)

	if forma_limpa == "":
		return {}

	var habit_key: String = (
		"ling:" + forma_limpa
	)

	var existente: Dictionary = (
		buscar_habito(
			habit_key
		)
	)

	if not existente.is_empty():
		return existente

	var descricao: String = (
		"usar '"
		+ forma_limpa
		+ "' ocasionalmente"
	)

	var ok: bool = db.query_with_bindings(
		"""
		INSERT INTO habits (
			habit_key,
			kind,
			description,
			source,
			strength,
			exposures,
			self_uses,
			stage,
			active,
			last_seen,
			last_used,
			updated_at
		)
		VALUES (
			?,
			'linguistic',
			?,
			'self',
			0.05,
			0,
			1,
			'candidate',
			1,
			CURRENT_TIMESTAMP,
			CURRENT_TIMESTAMP,
			CURRENT_TIMESTAMP
		)
		""",
		[
			habit_key,
			descricao
		]
	)

	if not ok:
		push_error(
			"HABIT SELF: erro criando "
			+ habit_key
		)
		return {}

	var criado: Dictionary = (
		buscar_habito(
			habit_key
		)
	)

	if criado.is_empty():
		push_error(
			"HABIT SELF: candidato criado, "
			+ "mas não foi encontrado depois: "
			+ habit_key
		)
		return {}

	print(
		"HABIT SELF | CANDIDATO CRIADO | ",
		habit_key,
		" | SOURCE: self",
		" | STRENGTH: 0.05",
		" | STAGE: candidate"
	)

	return criado
