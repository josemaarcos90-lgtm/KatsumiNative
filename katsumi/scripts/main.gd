extends Control
const Voice = preload("res://scripts/natsuki_voice.gd")
const Brain = preload("res://scripts/natsuki_brain.gd")
const Ears = preload("res://scripts/katsumi_ears.gd")
const Drag = preload("res://scripts/katsumi_avatar_drag.gd")
var voice
var ears
var drag
var fish_key_field: LineEdit
var fish_model_field: LineEdit
var fish_reference_field: LineEdit
var voice_enabled: CheckBox
var voice_status: Label
const Service = preload("res://scripts/natsuki_service.gd")
var service
var input: LineEdit
var transcript: RichTextLabel
var status: Label
var send: Button
var key_field: LineEdit
var model_field: LineEdit
var queue_button: Button
var consolidate_button: Button
var settings_panel: VBoxContainer
var config := ConfigFile.new()

func _ready() -> void:
	OS.low_processor_usage_mode = true
	OS.low_processor_usage_mode_sleep_usec = 50000
	_build_ui()
	service=Service.new()
	add_child(service)
	voice=Voice.new()
	add_child(voice)
	ears=Ears.new()
	add_child(ears)
	ears.conectar_voz(voice)
	ears.fala_reconhecida.connect(_quando_ouvir)
	ears.status_changed.connect(func(text): voice_status.text=text)
	voice.status_changed.connect(func(text): voice_status.text=text)
	service.status_changed.connect(func(text): status.text=text)
	config.load("user://natsuki_config.cfg")
	key_field.text=str(config.get_value("groq","api_key",""))
	model_field.text=str(config.get_value("groq","model","openai/gpt-oss-120b"))
	service.api_key=key_field.text
	service.model=model_field.text
	ears.groq_key=key_field.text
	fish_key_field.text=str(config.get_value("fish","api_key",""))
	fish_model_field.text=str(config.get_value("fish","model",Voice.DEFAULT_MODEL))
	fish_reference_field.text=str(config.get_value("fish","reference_id",Voice.DEFAULT_REFERENCE))
	voice_enabled.button_pressed=bool(config.get_value("fish","enabled",true))
	_apply_voice_settings()
	drag=Drag.new()
	add_child(drag)
	drag.configurar(get_node_or_null("kasumi3d"),config)
	voice_status.text="Configure a chave Fish para ouvir a voz." if voice.api_key.is_empty() else "Voz pronta."
	settings_panel.visible=key_field.text.is_empty() or fish_key_field.text.is_empty()
	if not service.ready_ok:
		status.text="Falha ao abrir o banco. Confira o painel de erros do Godot."
		send.disabled=true
		queue_button.disabled=true
		consolidate_button.disabled=true
		return
	# Display only a small recent window; the SQLite history remains intact.
	for m in service.store.recent(12): _append("Você" if m.speaker=="user" else "Katsumi",str(m.content))
	status.text="Configure a chave Groq para conversar." if key_field.text.is_empty() else "Pronta."

func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge in ["left","right","top","bottom"]: margin.add_theme_constant_override("margin_"+edge,16)
	add_child(margin)
	var column := VBoxContainer.new(); column.add_theme_constant_override("separation",10); margin.add_child(column)
	var top := HBoxContainer.new(); column.add_child(top)
	var title := Label.new(); title.text="Katsumi"; title.size_flags_horizontal=Control.SIZE_EXPAND_FILL; title.add_theme_font_size_override("font_size",26); top.add_child(title)
	var settings := Button.new(); settings.text="Configurar"; top.add_child(settings)
	settings_panel=VBoxContainer.new(); column.add_child(settings_panel)
	settings.pressed.connect(func(): settings_panel.visible=not settings_panel.visible)
	key_field=LineEdit.new(); key_field.secret=true; key_field.placeholder_text="Chave Groq"; settings_panel.add_child(key_field)
	model_field=LineEdit.new(); model_field.placeholder_text="Modelo Groq"; settings_panel.add_child(model_field)
	voice_enabled=CheckBox.new(); voice_enabled.text="Falar respostas automaticamente"; voice_enabled.button_pressed=true; settings_panel.add_child(voice_enabled)
	voice_enabled.toggled.connect(func(value):
		if voice != null:
			voice.enabled=value
			if not value: voice.parar())
	var ouvir := CheckBox.new(); ouvir.text="Ouvir microfone"; ouvir.button_pressed=true; settings_panel.add_child(ouvir)
	ouvir.toggled.connect(func(v):
		if ears != null: ears.ligado=v)
	fish_key_field=LineEdit.new(); fish_key_field.secret=true; fish_key_field.placeholder_text="Chave Fish Audio (diferente da Groq)"; settings_panel.add_child(fish_key_field)
	fish_model_field=LineEdit.new(); fish_model_field.placeholder_text="Modelo Fish"; settings_panel.add_child(fish_model_field)
	fish_reference_field=LineEdit.new(); fish_reference_field.placeholder_text="ID da voz Fish"; settings_panel.add_child(fish_reference_field)
	var voice_buttons := HBoxContainer.new(); settings_panel.add_child(voice_buttons)
	var test_voice := Button.new(); test_voice.text="Testar voz"; voice_buttons.add_child(test_voice); test_voice.pressed.connect(_test_voice)
	var stop_voice := Button.new(); stop_voice.text="Parar voz"; voice_buttons.add_child(stop_voice); stop_voice.pressed.connect(func(): voice.parar())
	var save := Button.new(); save.text="Salvar configuração"; settings_panel.add_child(save); save.pressed.connect(_save_config)
	var local_notice := Label.new(); local_notice.text="Chave salva apenas nos dados locais deste app."; local_notice.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART; settings_panel.add_child(local_notice)
	var operations := HBoxContainer.new(); settings_panel.add_child(operations)
	queue_button=Button.new(); queue_button.text="Retomar análises"; operations.add_child(queue_button)
	consolidate_button=Button.new(); consolidate_button.text="Consolidar"; operations.add_child(consolidate_button)
	queue_button.pressed.connect(_queue)
	consolidate_button.pressed.connect(_consolidate)
	var diagnostic := Button.new(); diagnostic.text="Diagnóstico local"; settings_panel.add_child(diagnostic)
	diagnostic.pressed.connect(func():
		if service != null and service.ready_ok: _append("Diagnóstico",service.store.diagnostic()))
	transcript=RichTextLabel.new(); transcript.bbcode_enabled=false; transcript.selection_enabled=true; transcript.scroll_following=true; transcript.size_flags_vertical=Control.SIZE_EXPAND_FILL; transcript.add_theme_font_size_override("normal_font_size",19); column.add_child(transcript)
	status=Label.new(); status.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART; column.add_child(status)
	voice_status=Label.new(); voice_status.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART; column.add_child(voice_status)
	var bottom := HBoxContainer.new(); column.add_child(bottom)
	input=LineEdit.new(); input.placeholder_text="Mensagem..."; input.size_flags_horizontal=Control.SIZE_EXPAND_FILL; bottom.add_child(input)
	send=Button.new(); send.text="Enviar"; bottom.add_child(send)
	send.pressed.connect(_send)
	input.text_submitted.connect(func(_text): _send())

func _save_config() -> void:
	if service.busy: status.text="Aguarde a operação atual antes de alterar a configuração."; return
	service.api_key=key_field.text.strip_edges()
	service.model=model_field.text.strip_edges()
	if service.model.is_empty(): service.model="openai/gpt-oss-120b"
	ears.groq_key=service.api_key
	voice.parar()
	_apply_voice_settings()
	config.set_value("fish","api_key",voice.api_key)
	config.set_value("fish","model",voice.model)
	config.set_value("fish","reference_id",voice.reference_id)
	config.set_value("fish","enabled",voice.enabled)
	config.set_value("groq","api_key",service.api_key)
	config.set_value("groq","model",service.model)
	var error := config.save("user://natsuki_config.cfg")
	status.text="Configuração salva." if error==OK else "Não foi possível salvar a configuração."
	if error==OK: settings_panel.hide()

func _append(who: String, text: String) -> void:
	transcript.add_text(who+": "+text+"\n\n")

func _lock(value: bool) -> void:
	send.disabled=value; queue_button.disabled=value; consolidate_button.disabled=value
	input.editable=not value

func _send() -> void:
	if service.busy or not service.ready_ok: return
	var text := input.text.strip_edges()
	if text.is_empty(): return
	if service.api_key.is_empty() and service.store.recall(text).is_empty():
		settings_panel.show(); status.text="Cole sua chave Groq e toque em Salvar configuração."
		ears.liberar()
		return
	voice.parar()
	input.text=""; _append("Você",text); _lock(true)
	var result: Dictionary = await service.conversar(text)
	_lock(false)
	if result.ok:
		_append("Katsumi",result.text)
		status.text=str(result.get("warning",""))
		if voice.enabled:
			var r: Dictionary = await voice.falar(result.text,Brain.humor_atual())
			if not r.get("ok",false):
				ears.liberar()
		else:
			ears.liberar()
	else:
		status.text=str(result.error)
		input.text=text
		ears.liberar()

# Chamada quando os ouvidos reconhecem uma fala sua.
func _quando_ouvir(texto: String) -> void:
	if service.busy or not service.ready_ok:
		ears.liberar()
		return
	input.text=texto
	_send()

func _queue() -> void:
	if service.busy: return
	_lock(true)
	var result: Dictionary = await service.process_queue()
	_lock(false)
	status.text=str(result.get("text",result.get("error","")))

func _consolidate() -> void:
	if service.busy: return
	_lock(true)
	var result: Dictionary = await service.consolidate()
	_lock(false)
	status.text=str(result.get("text",result.get("error","")))

func _apply_voice_settings() -> void:
	voice.api_key=fish_key_field.text.strip_edges()
	voice.model=fish_model_field.text.strip_edges()
	voice.reference_id=fish_reference_field.text.strip_edges()
	voice.enabled=voice_enabled.button_pressed

func _test_voice() -> void:
	if service.busy:
		voice_status.text="Aguarde a resposta atual antes de testar a voz."
		return
	_apply_voice_settings()
	if not voice.enabled:
		voice_status.text="Ative a opção de voz para testar."
		return
	await voice.falar("Oi, Marcos. Teste de voz da Katsumi.","neutro")
