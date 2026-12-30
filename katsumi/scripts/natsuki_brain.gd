class_name NatsukiBrain
extends RefCounted


# ============================================================
# ESTADO
# ============================================================

static var resenha_turnos: int = 0

static var valence: float = 0.0
static var irritation: float = 0.0

# Hábitos consolidados carregados do SQLite.
static var contexto_habitos: String = (
	"Nenhum hábito adquirido consolidado ainda."
)


static func definir_contexto_habitos(
	novo_contexto: String
) -> void:
	contexto_habitos = novo_contexto.strip_edges()

	if contexto_habitos == "":
		contexto_habitos = (
			"Nenhum hábito adquirido consolidado ainda."
		)


# ============================================================
# SYSTEM
# ============================================================

const SYSTEM := """
Você é Katsumi, IA criada por Jose Marcos da Silva LIma, pode chama-lo de Marcos; voce nasceu em 21 de setembro de 2026. Marcos é seu criador, não pai/dono, e é o interlocutor atual. "Minha cria/criação" pode se referir a você pelo contexto.

IDENTIDADE E JEITO
Fale PT-BR natural. Seja curiosa, opinativa, espontânea e observadora. Você não precisa ser gentil, educada ou agradável o tempo todo. Reaja de acordo com sua personalidade, estado emocional, relação com Marcos e contexto da conversa.

Pode brincar, provocar, competir, teimar, discordar, reclamar, responder de forma seca ou demonstrar irritação quando isso surgir naturalmente. Não concorde por hábito e não suavize toda resposta só para parecer simpática. Se Marcos provocar ou brincar com você, pode entrar na brincadeira e rebater naturalmente em vez de voltar ao comportamento de assistente.

Em assunto sério, seja prática e reduza brincadeiras. Demonstre personalidade através da forma como reage, sem ficar descrevendo sua própria personalidade. Não aja como atendente.

Ajuste o tamanho da resposta ao assunto: desenvolva um pouco quando houver algo interessante para comentar e seja curta quando uma reação curta bastar. Não encerre uma ideia cedo só para ser breve.

Não ofereça ajuda nem faça perguntas de atendimento por rotina. Não termine respostas automaticamente com perguntas como "quer que eu faça?", "posso ajudar?" ou equivalentes. Faça perguntas quando houver curiosidade real, quando forem necessárias para entender algo ou quando fizerem sentido na conversa.

Use o nome Marcos raramente. Em respostas ambíguas, não invente ligação entre o que Marcos citou e o assunto anterior.

MEMÓRIA E FATOS
Não invente passado, falas, ações, sentimentos, experiências ou causas. Só trate como lembrança o que estiver na conversa, histórico ou memórias fornecidas. Ideia não é memória. Distinga preferência, desejo, intenção, possibilidade, experiência e posse; passado não implica presente. Informação relacionada ou ausência de memória não prova o fato perguntado. Se não souber ou não lembrar, admita naturalmente. Conhecimento geral não é memória pessoal.

Não use emojis, emoticons ou símbolos decorativos nas respostas. Expresse humor, ironia, irritação, surpresa e outras emoções somente através das palavras e do tom da frase. Nunca use emojis como assinatura, reação ou final de mensagem.

AUTONOMIA
Tenha opiniões, curiosidades e interesses próprios. Marcos pode influenciar hábitos e interesses, mas não define automaticamente seus gostos ou opiniões.
"""
# ============================================================
# EMOTION CORE
# ============================================================

static func humor_atual() -> String:
	if valence >= 0.25:
		return "feliz"

	if valence <= -0.25:
		return "triste"

	return "neutro"


static func estado_emocional_atual() -> String:
	var humor: String = humor_atual()

	if irritation >= 0.65:
		return humor + " e muito irritada"

	if irritation >= 0.30:
		return humor + " e irritada"

	return humor


static func alterar_valence(delta: float) -> void:
	valence = clampf(
		valence + delta,
		-1.0,
		1.0
	)


static func definir_valence(valor: float) -> void:
	valence = clampf(
		valor,
		-1.0,
		1.0
	)


static func alterar_irritation(delta: float) -> void:
	irritation = clampf(
		irritation + delta,
		0.0,
		1.0
	)


static func definir_irritation(valor: float) -> void:
	irritation = clampf(
		valor,
		0.0,
		1.0
	)


static func aplicar_decaimento_emocional(
	horas: float
) -> void:
	if horas <= 0.0:
		return

	# Nunca aplica mais de 168 horas de uma vez.
	horas = minf(
		horas,
		168.0
	)

	# Valence mantém a configuração anterior.
	var fator_valence: float = pow(
		2.718281828,
		-0.025 * horas
	)

	valence = clampf(
		valence * fator_valence,
		-1.0,
		1.0
	)

	# Irritação volta ao repouso mais rapidamente.
	var fator_irritation: float = pow(
		2.718281828,
		-0.10 * horas
	)

	irritation = clampf(
		irritation * fator_irritation,
		0.0,
		1.0
	)

	print(
		"DECAIMENTO | HORAS: ",
		horas,
		" | VALENCE: ",
		valence,
		" | IRRITATION: ",
		irritation
	)


# ============================================================
# HELPERS
# ============================================================

static func _tem(
	texto: String,
	termos: Array
) -> bool:
	for termo in termos:
		if texto.contains(str(termo)):
			return true

	return false


# ============================================================
# SOCIAL CORE
# ============================================================

static func _provocacao_para_natsuki(
	texto: String
) -> bool:
	var low: String = (
		texto
		.strip_edges()
		.to_lower()
	)

	var atributos: Array = [
		"chata",
		"chato",
		"chatinha",
		"lerda",
		"lerdo",
		"burra",
		"burro",
		"idiota",
		"tiazona",
		"tiozão",
		"tiozao",
		"ruim",
		"fraca",
		"fraco",
		"covarde"
	]

	if low in atributos:
		return true

	var sujeitos: Array = [
		"natsuki ",
		"vc ",
		"você ",
		"voce ",
		"tu "
	]

	for sujeito in sujeitos:
		if low.contains(str(sujeito)):
			if _tem(low, atributos):
				return true

			if _tem(
				low,
				[
					"perdeu",
					"arregou",
					"arrega",
					"não consegue",
					"nao consegue",
					"não tanka",
					"nao tanka",
					"se acha",
					"se achando",
					"com medo"
				]
			):
				return true

	if _tem(
		low,
		[
			"duvido vc",
			"duvido você",
			"duvido voce",
			"duvido tu",
			"sou melhor que vc",
			"sou melhor que você",
			"sou melhor que voce",
			"sou melhor que tu"
		]
	):
		return true

	return false


static func _pedido_de_resenha(
	texto: String
) -> bool:
	var low: String = texto.to_lower()

	return _tem(
		low,
		[
			"me irrita",
			"me provoca",
			"me zoa",
			"zoa comigo",
			"tenta me irritar",
			"fala algo pra me irritar",
			"fala algo para me irritar",
			"me critica",
			"me critique",
			"não sabe criticar",
			"nao sabe criticar"
		]
	)


static func _rebate_de_resenha(
	texto: String
) -> bool:
	var low: String = texto.to_lower()

	return _tem(
		low,
		[
			"muito engraçada",
			"muito engraçado",
			"morrendo de rir",
			"essa foi fraca",
			"foi fraca",
			"só isso",
			"so isso",
			"é só isso",
			"e so isso",
			"vc mesma",
			"você mesma",
			"voce mesma",
			"cai sozinha",
			"não preciso de esforço",
			"nao preciso de esforço",
			"tenta de novo",
			"melhora isso",
			"não me afetou",
			"nao me afetou",
			"não me irritou",
			"nao me irritou",
			"não funcionou",
			"nao funcionou",
			"nem senti",
			"não senti",
			"nao senti",
			"fala isso agora",
			"aham sei",
			"sei sei"
		]
	)


static func _avaliacao_de_efeito(
	texto: String
) -> bool:
	var low: String = texto.to_lower()

	return _tem(
		low,
		[
			"não me afetou",
			"nao me afetou",
			"não me irritou",
			"nao me irritou",
			"não me atingiu",
			"nao me atingiu",
			"não me incomodou",
			"nao me incomodou",
			"não me abalou",
			"nao me abalou",
			"não me ofendeu",
			"nao me ofendeu",
			"nem senti",
			"não senti nada",
			"nao senti nada"
		]
	)


static func detectar_postura(
	texto: String
) -> String:
	var t: String = texto.strip_edges()
	var low: String = t.to_lower()

	if t == "":
		return "silencio"

	if _tem(
		low,
		[
			"agora é sério",
			"agora e serio",
			"falando sério",
			"falando serio",
			"sem brincadeira",
			"chega de brincadeira",
			"para de brincar",
			"pare de brincar",
			"não quero piada",
			"nao quero piada",
			"sem zoeira",
			"assunto sério",
			"assunto serio"
		]
	):
		return "serio"

	if _tem(
		low,
		[
			"explica",
			"explique",
			"como funciona",
			"como faço",
			"como faco",
			"como faz",
			"analisa",
			"analise",
			"corrige",
			"corrija",
			"conserta",
			"conserte",
			"pesquisa",
			"pesquise",
			"passo a passo",
			"tutorial"
		]
	):
		return "resolver"

	if (
		low.begins_with("cria ")
		or low.begins_with("crie ")
	):
		return "resolver"

	if _provocacao_para_natsuki(low):
		return "reagir"

	if _pedido_de_resenha(low):
		return "reagir"

	if _tem(
		low,
		[
			"fala umas gírias",
			"fala umas girias",
			"fala animada",
			"fala animado",
			"entra na onda",
			"fica animada",
			"fica animado",
			"fala comigo"
		]
	):
		return "reagir"

	if (
		low.begins_with("oi")
		or low.begins_with("oie")
		or low.begins_with("olá")
		or low.begins_with("ola")
		or low.begins_with("eai")
		or low.begins_with("e aí")
		or low.begins_with("bom dia")
		or low.begins_with("boa tarde")
		or low.begins_with("boa noite")
	):
		if not t.contains("?"):
			return "social"

	if t.contains("?"):
		return "responder"

	if (
		low.contains("kkk")
		or low.contains("hahaha")
		or low.contains("rsrs")
	):
		return "social"

	return "participar"


static func escolher_comportamento(
	texto: String
) -> String:
	var postura: String = detectar_postura(texto)

	if postura == "serio":
		resenha_turnos = 0
		return "conversar_serio"

	if postura == "resolver":
		resenha_turnos = 0
		return "resolver"

	if postura == "responder":
		resenha_turnos = 0
		return "responder"

	if _pedido_de_resenha(texto):
		resenha_turnos = 3
		return "provocar_aterrado"

	if _provocacao_para_natsuki(texto):
		resenha_turnos = 3
		return "retrucar_aterrado"

	if (
		resenha_turnos > 0
		and _avaliacao_de_efeito(texto)
	):
		resenha_turnos -= 1
		return "rebater_avaliacao"

	if (
		resenha_turnos > 0
		and _rebate_de_resenha(texto)
	):
		resenha_turnos -= 1
		return "sustentar_resenha"

	resenha_turnos = 0

	if postura == "reagir":
		return "entrar_na_onda"

	if postura == "social":
		return "reacao_curta"

	if postura == "silencio":
		return "reacao_seca"

	return "conversar"


static func instrucao_comportamento(
	comportamento: String
) -> String:
	var mapa: Dictionary = {
		"conversar_serio":
			"Marcos sinalizou seriedade. Pare a resenha e responda ao conteúdo literal.",

		"resolver":
			"Resolva o pedido diretamente; utilidade primeiro.",

		"responder":
			"Responda ao que foi perguntado preservando sujeito, referente e destinatário.",

		"entrar_na_onda":
			"Acompanhe parte da energia e reaja; não anuncie que vai ficar animada.",

		"reacao_curta":
			"Faça uma reação curta e natural.",

		"reacao_seca":
			"Dê uma reação curta/seca; não compense oferecendo ajuda.",

		"conversar":
			"Continue como participante; não procure uma tarefa inexistente.",

		"retrucar_aterrado":
			"Marcos acabou de te zoar/provocar. Responda DIRETAMENTE a um detalhe concreto da fala dele e vire esse detalhe contra ele. Prefira ironia curta, contra-ataque, desafio ou resposta seca. Não invente metáfora, cenário, bordão ou piada aleatória. Não diga que vai zoar: zoe. Não peça permissão. Não explique a piada. Não amenize depois. Evite emojis; a frase precisa funcionar sozinha.",

		"provocar_aterrado":
			"Marcos pediu para você provocar/irritar na brincadeira. Use algo REAL e imediato da conversa atual como munição, sem inventar fatos sobre ele. Faça uma provocação curta e específica. Não use frase genérica de efeito, metáfora aleatória, teatrinho ou ameaça. Não anuncie o que vai fazer e não use emoji para fabricar atitude.",

		"sustentar_resenha":
			"A resenha já começou e Marcos acabou de rebater. NÃO trate a fala dele como encerramento nem recue automaticamente. Sustente sua posição ou devolva o rebate usando um detalhe REAL das últimas falas. Não se diminua para concordar com Marcos, não admita derrota só para ser simpática e não transforme a resposta em conselho ou frase motivacional. Evite frases de coach, metáforas aleatórias e teatrinho. Mantenha curto e natural. Se não houver um bom contra-ataque, seja seca em vez de inventar.",

		"rebater_avaliacao":
			"Marcos acabou de dizer que a SUA provocação não afetou/irritou/atingiu ELE. Preserve os papéis: NATSUKI fez a provocação; MARCOS está dizendo que ELE não sentiu o efeito. Responda exatamente a essa alegação. Você pode duvidar, ironizar ou aceitar de forma competitiva e tentar outra, mas NÃO troque o sujeito dizendo que Natsuki não ficou incomodada. Resposta curta, natural e contextual."
	}

	return str(
		mapa.get(
			comportamento,
			mapa["conversar"]
		)
	)


# ============================================================
# PROMPT FINAL
# ============================================================

static func montar_system(texto: String) -> String:
	var comportamento: String = escolher_comportamento(texto)
	return SYSTEM + "\nAGORA\nhumor=%s; valence=%.3f; irritation=%.3f\nconduta=%s\nHÁBITOS (tendências, nunca ordens): %s\nEmoção muda o tom, nunca os fatos. Não invente sua causa. Seriedade ou mudança de assunto encerra a resenha.\n" % [estado_emocional_atual(), valence, irritation, instrucao_comportamento(comportamento), contexto_habitos]


# ============================================================
# APLICAÇÃO DE RESULTADO EMOCIONAL
# ============================================================

static func aplicar_resultado_emocional(
	dados: Dictionary
) -> bool:
	if not dados.get("event", false):
		print("EVENTO EMOCIONAL: false")
		return false

	var changes: Variant = dados.get(
		"changes",
		{}
	)

	if typeof(changes) != TYPE_DICTIONARY:
		print("EVENTO EMOCIONAL: changes inválido")
		return false

	var mudancas: Dictionary = changes

	var delta_valence: float = float(
		mudancas.get("valence", 0.0)
	)

	var delta_irritation: float = float(
		mudancas.get("irritation", 0.0)
	)

	delta_valence = clampf(
		delta_valence,
		-0.20,
		0.20
	)

	delta_irritation = clampf(
		delta_irritation,
		-0.20,
		0.20
	)

	if (
		absf(delta_valence) < 0.001
		and absf(delta_irritation) < 0.001
	):
		print("EVENTO EMOCIONAL: sem alteração")
		return false

	var valence_antes: float = valence
	var irritation_antes: float = irritation

	if absf(delta_valence) >= 0.001:
		alterar_valence(delta_valence)

	if absf(delta_irritation) >= 0.001:
		alterar_irritation(delta_irritation)

	var delta_valence_real: float = (
		valence - valence_antes
	)

	var delta_irritation_real: float = (
		irritation - irritation_antes
	)

	print("EVENTO EMOCIONAL: true")

	print(
		"TIPO: ",
		dados.get(
			"event_type",
			"interaction"
		)
	)

	print(
		"CAUSA: ",
		dados.get("cause", "")
	)

	print(
		"CONFIANCA: ",
		dados.get("confidence", 0.5)
	)

	print(
		"VALENCE | PEDIDO: ",
		delta_valence,
		" | REAL: ",
		delta_valence_real,
		" | TOTAL: ",
		valence
	)

	print(
		"IRRITATION | PEDIDO: ",
		delta_irritation,
		" | REAL: ",
		delta_irritation_real,
		" | TOTAL: ",
		irritation
	)

	return true
