extends SceneTree
const Voice = preload("res://scripts/natsuki_voice.gd")
var passed := 0
var failures := 0
var cancelled_result: Dictionary = {}
func check(ok: bool,label: String) -> void:
	if ok: passed+=1; print("PASS ",label)
	else: failures+=1; push_error("FAIL "+label)
func _initialize() -> void: call_deferred("run")
func pending_call(voice) -> void:
	cancelled_result=await voice.falar("cancelar")
func run() -> void:
	var v=Voice.new(); root.add_child(v)
	var base := "http://127.0.0.1:"+OS.get_environment("NATSUKI_TEST_PORT")
	check(Voice.preparar_texto("oi","feliz")=="[excited] oi","happy tag matches Python")
	check(Voice.preparar_texto("oi","triste")=="[extremely sad, devastated, speaking very softly] oi","sad tag matches Python")
	check(Voice.preparar_texto("oi","neutro")=="oi","neutral text unchanged")
	v.endpoint=base+"/mp3"
	var r: Dictionary=await v.falar("teste")
	check(not r.ok and r.error.contains("chave Fish"),"missing Fish key reported")
	v.api_key="test-not-a-real-key"
	r=await v.falar("teste","feliz")
	check(r.ok and r.duration>1 and v.player.playing,"real MP3 decodes and playback starts")
	v.parar()
	check(not v.player.playing and v.player.stream==null,"stop releases playback")
	v.endpoint=base+"/unauthorized"
	r=await v.falar("teste")
	check(not r.ok and r.error.contains("inválida"),"Fish 401 shown clearly")
	v.endpoint=base+"/bad"
	r=await v.falar("teste")
	check(not r.ok and r.error.contains("não parecem MP3"),"JSON body rejected instead of audio")
	v.endpoint=base+"/slow"
	pending_call(v)
	await create_timer(0.05).timeout
	v.parar()
	await process_frame
	check(cancelled_result.get("cancelled",false) and not v.player.playing,"cancel wakes awaiting request without stale audio")
	v.request_timeout=0.2
	r=await v.falar("teste")
	check(not r.ok and r.error.contains("tempo esgotado"),"voice request times out")
	v.enabled=false
	r=await v.falar("teste")
	check(r.get("skipped",false),"disabled voice skips request")
	v.queue_free(); await process_frame; await process_frame
	print("RESULT ",passed," passed; ",failures," failed")
	quit(0 if failures==0 else 1)
