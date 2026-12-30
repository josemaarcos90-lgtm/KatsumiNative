extends SceneTree
const Service = preload("res://scripts/natsuki_service.gd")
var passed := 0
var failures := 0
func check(ok: bool, label: String) -> void:
	if ok: passed+=1; print("PASS ",label)
	else: failures+=1; push_error("FAIL "+label)
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var service=Service.new()
	service.store.database_path="user://transport_test.db"
	root.add_child(service)
	service.api_key="test-not-a-real-key"
	var port := OS.get_environment("NATSUKI_TEST_PORT")
	var base := "http://127.0.0.1:"+port
	service.endpoint=base+"/success"
	var result: Dictionary=await service.request_api([{"role":"user","content":"teste"}],"chat")
	check(result.ok and result.text=="teste HTTP", "real HTTPRequest parses response")
	check(not service.store.one("SELECT id FROM api_usage WHERE purpose='chat' AND total_tokens=15").is_empty(),"actual envelope token accounting")
	service.endpoint=base+"/unauthorized"
	result=await service.request_api([],"chat")
	check(not result.ok and result.code==401,"HTTP 401 handled")
	service.endpoint=base+"/badjson"
	result=await service.request_api([],"chat")
	check(not result.ok,"malformed envelope rejected")
	service.endpoint=base+"/rate"
	result=await service.request_api([],"chat")
	check(result.ok,"HTTP 429 retries once")
	service.endpoint=base+"/timeout"
	service.http.timeout=0.2
	result=await service.request_api([],"chat")
	check(not result.ok,"timeout returns failure")
	service.http.timeout=3.0
	service.endpoint=base+"/analysis"
	result=await service.analyze("Eu tenho um projeto de teste",[],[])
	check(result.ok and service.store.analysis_valid(result.data),"strict schema rejection uses JSON fallback")
	service.queue_free()
	await process_frame
	await process_frame
	print("RESULT ",passed," passed; ",failures," failed")
	quit(0 if failures==0 else 1)
