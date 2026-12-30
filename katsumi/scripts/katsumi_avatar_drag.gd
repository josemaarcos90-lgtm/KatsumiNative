extends Node

# ============================================================
# AVATAR ARRASTÁVEL
#
# - Arraste o avatar para mover (dedo ou mouse).
# - Botões no canto superior direito: "-" e "+" (tamanho),
#   "Centro" (volta ao padrão) e "Travar" (impede arrastar).
# - Posição, tamanho e trava são salvos no mesmo arquivo de
#   configuração do app.
# ============================================================

const ARQUIVO_CFG := "user://natsuki_config.cfg"

var alvo: Control
var cfg: ConfigFile

var travado := false
var escala := 1.0

var _arrastando := false
var _inicio_toque := Vector2.ZERO
var _inicio_pos := Vector2.ZERO
var _pos_original := Vector2.ZERO

var _caixa: HBoxContainer
var _botao_travar: Button


func configurar(no: Node, config: ConfigFile) -> void:
	cfg = config
	alvo = _achar_alvo(no)
	_criar_botoes()

	if alvo == null:
		push_warning("AVATAR DRAG | não achei o avatar (nó kasumi3d).")
		return

	print("AVATAR DRAG | movendo: ", alvo.get_path(), " (", alvo.get_class(), ")")

	_pos_original = alvo.position

	# O avatar não deve "comer" os toques: quem decide é este script.
	alvo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in alvo.find_children("*", "Control", true, false):
		var ctl := c as Control
		if ctl != null:
			ctl.mouse_filter = Control.MOUSE_FILTER_IGNORE

	travado = bool(cfg.get_value("avatar", "travado", false))
	escala = float(cfg.get_value("avatar", "escala", 1.0))

	var x = cfg.get_value("avatar", "x", null)
	var y = cfg.get_value("avatar", "y", null)
	if x != null and y != null:
		alvo.position = Vector2(float(x), float(y))

	_aplicar.call_deferred()


func _achar_alvo(no: Node) -> Control:
	if no == null:
		return null
	if no is Control:
		return no as Control
	for filho in no.get_children():
		if filho is Control:
			return filho as Control
	return null


# ============================================================
# BOTÕES
# ============================================================

func _criar_botoes() -> void:
	var camada := CanvasLayer.new()
	camada.layer = 50
	add_child(camada)

	_caixa = HBoxContainer.new()
	_caixa.anchor_left = 1.0
	_caixa.anchor_right = 1.0
	_caixa.anchor_top = 0.0
	_caixa.anchor_bottom = 0.0
	_caixa.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_caixa.offset_left = -12.0
	_caixa.offset_right = -12.0
	_caixa.offset_top = 12.0
	_caixa.offset_bottom = 12.0
	camada.add_child(_caixa)

	_novo_botao("-", func(): _mudar_escala(-0.1))
	_novo_botao("+", func(): _mudar_escala(0.1))
	_novo_botao("Centro", _centralizar)
	_botao_travar = _novo_botao("Travar", _alternar_trava)


func _novo_botao(texto: String, acao: Callable) -> Button:
	var b := Button.new()
	b.text = texto
	b.custom_minimum_size = Vector2(64, 56)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(acao)
	_caixa.add_child(b)
	return b


func _alternar_trava() -> void:
	travado = not travado
	_arrastando = false
	_aplicar()
	_salvar()


func _mudar_escala(delta: float) -> void:
	escala = clampf(escala + delta, 0.3, 2.5)
	_aplicar()
	_salvar()


func _centralizar() -> void:
	if alvo == null:
		return
	alvo.position = _pos_original
	escala = 1.0
	_aplicar()
	_salvar()


func _aplicar() -> void:
	if _botao_travar != null:
		_botao_travar.text = "Destravar" if travado else "Travar"
	if _caixa != null:
		_caixa.modulate.a = 0.55 if travado else 1.0
	if alvo == null:
		return
	alvo.pivot_offset = alvo.size * 0.5
	alvo.scale = Vector2.ONE * escala


func _salvar() -> void:
	if cfg == null or alvo == null:
		return
	cfg.set_value("avatar", "x", alvo.position.x)
	cfg.set_value("avatar", "y", alvo.position.y)
	cfg.set_value("avatar", "escala", escala)
	cfg.set_value("avatar", "travado", travado)
	cfg.save(ARQUIVO_CFG)


# ============================================================
# ARRASTAR
# ============================================================

func _input(event: InputEvent) -> void:
	if alvo == null or travado:
		return

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if _pode_arrastar(event.position):
				_arrastando = true
				_inicio_toque = event.position
				_inicio_pos = alvo.position
				get_viewport().set_input_as_handled()
		elif _arrastando:
			_arrastando = false
			_salvar()

	elif event is InputEventMouseMotion and _arrastando:
		var tela := get_viewport().get_visible_rect().size
		var p = _inicio_pos + (event.position - _inicio_toque)
		p.x = clampf(p.x, -tela.x, tela.x)
		p.y = clampf(p.y, -tela.y, tela.y)
		alvo.position = p
		get_viewport().set_input_as_handled()


func _pode_arrastar(pos: Vector2) -> bool:
	if _sobre_controle(pos):
		return false
	var area: Rect2 = alvo.get_global_transform() * Rect2(Vector2.ZERO, alvo.size)
	return area.has_point(pos)


# Não arrasta quando o toque começa num botão, campo de texto etc.
func _sobre_controle(pos: Vector2) -> bool:
	for tipo in ["BaseButton", "LineEdit", "TextEdit", "Range"]:
		for c in get_tree().root.find_children("*", tipo, true, false):
			var ctl := c as Control
			if ctl != null and ctl.is_visible_in_tree():
				if ctl.get_global_rect().has_point(pos):
					return true
	return false
