extends SceneTree
const Mock = preload("res://tests/mock_service.gd")
var passed := 0
var failed_tests := 0
func check(ok: bool,label: String) -> void:
	if ok: passed+=1; print("PASS ",label)
	else: failed_tests+=1; push_error("FAIL "+label)
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var service=Mock.new()
	service.store.database_path="user://service_test.db"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(service.store.database_path))
	root.add_child(service)
	service.store.q("DELETE FROM conversation_messages")
	service.api_key="test-not-a-real-key"
	check(service.ready_ok,"service initializes SQLite")
	var result: Dictionary=await service.conversar("oi")
	check(result.ok and service.calls.size()==1 and service.calls[0].purpose=="chat","casual conversation single API call")
	check(int(service.store.one("SELECT count(*) AS n FROM conversation_messages").n)==2,"user and assistant persisted once")
	var calls_before: int=service.calls.size()
	result=await service.conversar("Qual foi minha última mensagem?")
	check(result.ok and result.text.contains("oi") and service.calls.size()==calls_before,"exact recall completely offline")
	service.analysis_data.memories=[{"remember":true,"owner":"user","category":"project","content":"O usuário tem um projeto de teste azul.","source":"declared","memory_key":"project_blue_test","confidence":1.0,"importance":0.7}]
	result=await service.conversar("Eu tenho um projeto de teste azul")
	check(result.ok,"full analysis then chat")
	check(service.calls[-1].messages[0].content.contains("projeto de teste azul"),"new memory included in same turn")
	var current_count := 0
	for m in service.calls[-1].messages:
		if m.content=="Eu tenho um projeto de teste azul": current_count+=1
	check(current_count==1,"current user message not duplicated in prompt")
	service.mode="offline"
	result=await service.conversar("Eu quero testar uma fila offline")
	check(not result.ok and not service.busy,"network failure releases busy state")
	check(not service.store.one("SELECT id FROM analysis_queue WHERE text='Eu quero testar uma fila offline' AND status='pending'").is_empty(),"failed analysis persisted in queue")
	service.mode="normal"
	result=await service.process_queue()
	check(result.ok and not service.busy,"queue can retry without hanging UI")
	check(service.store.one("SELECT id FROM analysis_queue WHERE text='Eu quero testar uma fila offline' AND status='pending'").is_empty(),"queue retry completed")
	service.busy=true
	result=await service.conversar("oi")
	check(not result.ok,"concurrent request rejected")
	service.busy=false
	check(service.store.rows("PRAGMA foreign_key_check").is_empty(),"integration preserves FK integrity")
	root.remove_child(service); service.free()
	print("RESULT ",passed," passed; ",failed_tests," failed")
	quit(0 if failed_tests==0 else 1)
