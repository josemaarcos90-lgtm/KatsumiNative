extends "res://scripts/natsuki_service.gd"
var calls: Array = []
var mode: String = "normal"
var analysis_data: Dictionary = {"pending":false,"resolution":{"resolved":false,"episode_id":null,"confidence":0.0,"resolution_summary":null},"emotion":{"event":false,"event_type":"none","cause":"none","confidence":0.0,"changes":{"valence":null,"irritation":null}},"memories":[]}
func request_api(messages: Array, purpose: String, _format: Dictionary = {}, _tokens: int = 320) -> Dictionary:
	calls.append({"purpose":purpose,"messages":messages.duplicate(true)})
	await get_tree().process_frame
	if mode == "offline": return {"ok":false,"error":"Conexão interrompida."}
	if purpose=="chat": return {"ok":true,"text":"Resposta simulada de teste.","finish_reason":"stop"}
	return {"ok":true,"text":JSON.stringify(analysis_data),"finish_reason":"stop"}
