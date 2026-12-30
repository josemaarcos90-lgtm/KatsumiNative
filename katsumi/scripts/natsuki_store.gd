extends "res://scripts/natsuki_database.gd"
# SQLite remains the source of truth. SQL values always use bindings.
const Brain = preload("res://scripts/natsuki_brain.gd")
const DIMS = ["warmth", "playfulness", "assertiveness", "curiosity", "expressiveness", "verbosity", "name_usage", "initiative"]
var session: String = str(Time.get_unix_time_from_system()) + "-" + str(randi())
var failed: bool = false
var database_path: String = "user://natsuki.db"

func iniciar() -> bool:
	failed = false
	# FileAccess also works when res:// is packed inside an APK.
	if not FileAccess.file_exists(database_path):
		var bytes: PackedByteArray = FileAccess.get_file_as_bytes(BANCO_INICIAL)
		if bytes.is_empty(): return false
		var f := FileAccess.open(database_path, FileAccess.WRITE)
		if f == null: return false
		f.store_buffer(bytes)
		f.close()
	db = SQLite.new()
	db.path = database_path
	if not db.open_db(): return false
	q("PRAGMA foreign_keys=ON")
	q("PRAGMA busy_timeout=3000")
	var check := rows("PRAGMA quick_check")
	if check.is_empty() or str(check[0].values()[0]) != "ok": return false
	for table in ["memories", "emotional_state", "episodic_memories", "personality_state", "interests", "thoughts", "analysis_queue"]:
		if rows("SELECT name FROM sqlite_master WHERE type='table' AND name=?", [table]).is_empty(): return false
	# Additive migration: original tables and IDs are preserved.
	q("CREATE TABLE IF NOT EXISTS godot_analysis_applied(message_id INTEGER PRIMARY KEY, applied_at TEXT DEFAULT CURRENT_TIMESTAMP)")
	q("CREATE TABLE IF NOT EXISTS godot_meta(key TEXT PRIMARY KEY,value TEXT)")
	# Backup once, BEFORE retention/maintenance can alter old rows.
	if not FileAccess.file_exists(database_path + ".pre_gd.bak"):
		q("VACUUM INTO ?", [ProjectSettings.globalize_path(database_path + ".pre_gd.bak")])
	sync_emotion()
	return not failed

func q(sql: String, params: Array = []) -> bool:
	if db == null: failed = true; return false
	var ok: bool = db.query_with_bindings(sql, params)
	if not ok: failed = true
	return ok

func rows(sql: String, params: Array = []) -> Array:
	if not q(sql, params): return []
	return db.query_result.duplicate(true)

func one(sql: String, params: Array = []) -> Dictionary:
	var found := rows(sql, params)
	return {} if found.is_empty() else found[0]

func last_id() -> int:
	return int(one("SELECT last_insert_rowid() AS id").get("id", 0))

func begin() -> bool:
	failed = false
	return q("BEGIN IMMEDIATE")

func finish() -> bool:
	if failed:
		q("ROLLBACK")
		return false
	return q("COMMIT")

static func has_any(text: String, terms: Array) -> bool:
	for term in terms:
		if text.contains(str(term)): return true
	return false

static func norm(text: String) -> String:
	var t := text.to_lower().strip_edges()
	var a := "áàâãäéèêëíìîïóòôõöúùûüç"
	var b := "aaaaaeeeeiiiiooooouuuuc"
	for i in a.length(): t = t.replace(a[i], b[i])
	var re := RegEx.create_from_string("\\s+")
	return re.sub(t, " ", true)

static func terms(text: String) -> Array:
	var out: Array = []
	var stop := ["que","qual","quais","como","sobre","voce","natsuki","gente","falou","falei","disse","mensagem","lembra","lembrar","antes","coisa","coisas","uma","umas","para","por","com","dos","das","isso","aquilo","meu","minha","tem","era","estou"]
	for m in RegEx.create_from_string("[a-z0-9_]+").search_all(norm(text)):
		var t: String = m.get_string()
		if t.length() >= 3 and not t in stop and not t in out: out.append(t)
	return out

static func similarity(a: String, b: String) -> float:
	var aa := terms(a); var bb := terms(b); var common := 0
	for t in aa:
		if t in bb: common += 1
	return float(common) / maxi(1, mini(aa.size(), bb.size()))

static func technical(text: String) -> bool:
	return has_any(norm(text), ["fim desse codigo","erro no codigo","traceback (most recent call last)","godot engine v","debugging process stopped","python - <<","sqlite3 ","curl -","chmod ","sha256:","prompt tokens:","completion tokens:"]) or text.begins_with("$ ") or text.begins_with(">>> ")

func sync_emotion() -> void:
	var e := one("SELECT * FROM emotional_state WHERE id=1")
	Brain.definir_valence(float(e.get("valence", 0.0)))
	Brain.definir_irritation(float(e.get("irritation", 0.0)))

func decay() -> void:
	var e := one("SELECT *, MAX(0,MIN(168,(julianday('now')-julianday(updated_at))*24)) AS hours FROM emotional_state WHERE id=1")
	if e.is_empty(): return
	Brain.definir_valence(float(e.valence))
	Brain.definir_irritation(float(e.irritation))
	Brain.aplicar_decaimento_emocional(float(e.get("hours", 0.0)))
	salvar_emocao(Brain.valence, Brain.irritation)

func maintenance() -> void:
	# Runs on interaction, not in a polling loop. Preserve provenance.
	q("DELETE FROM conversation_messages WHERE created_at < datetime('now','-7 days')")
	q("UPDATE episodic_memories SET expires_at=datetime(date(created_at,'+1 day')) WHERE status='temporary' AND temporal_scope='hoje' AND expires_at>datetime(date(created_at,'+1 day'))")
	q("UPDATE episodic_memories SET status='expired',updated_at=CURRENT_TIMESTAMP WHERE status IN ('temporary','resolved') AND expires_at<=CURRENT_TIMESTAMP")
	q("UPDATE episodic_memories SET status='permanent',expires_at=NULL,promoted_at=CURRENT_TIMESTAMP,updated_at=CURRENT_TIMESTAMP WHERE status='temporary' AND promoted_at IS NULL AND event_type NOT IN ('user_temporary_state','user_state_qualifier') AND (importance>=0.95 OR resolves_episode_id IS NOT NULL)")
	q("UPDATE episodic_memories SET raw_text='',raw_archived=1 WHERE status='permanent' AND raw_archived=0 AND raw_expires_at<=CURRENT_TIMESTAMP AND trim(COALESCE(summary,''))!='' AND NOT EXISTS(SELECT 1 FROM episode_memory_links l WHERE l.episode_id=episodic_memories.id)")

func message(speaker: String, text: String) -> int:
	if not q("INSERT INTO conversation_messages(session_id,speaker,content) VALUES(?,?,?)", [session,speaker,text]): return 0
	return last_id()

func recent(limit_count: int = 6, before_id: int = 9223372036854775807) -> Array:
	var found := rows("SELECT * FROM conversation_messages WHERE id<? AND created_at>=datetime('now','-7 days') ORDER BY id DESC LIMIT ?", [before_id,limit_count])
	found.reverse()
	return found

func recall(text: String) -> String:
	var t := norm(text)
	if not has_any(t,["mensagem","menssagem","fala","disse","falei"]): return ""
	var who := ""
	if has_any(t,["sua ","voce ","vc "]): who = "natsuki"
	elif has_any(t,["minha ","eu ","que eu "]): who = "user"
	if who.is_empty(): return ""
	var position := ""
	if has_any(t,["penultima","penultimo"]): position = "penultima"
	elif has_any(t,["primeira","primeiro"]): position = "primeira"
	elif has_any(t,["ultima","ultimo"]): position = "ultima"
	if position.is_empty(): return ""
	var order := "ASC" if position == "primeira" else "DESC"
	var offset := 1 if position == "penultima" else 0
	var sql := "SELECT content FROM conversation_messages WHERE speaker=? AND created_at>=datetime('now','-7 days')"
	var r := one(sql + " AND session_id=? ORDER BY id " + order + " LIMIT 1 OFFSET ?",[who,session,offset])
	if r.is_empty(): r = one(sql + " ORDER BY id " + order + " LIMIT 1 OFFSET ?",[who,offset])
	var label := "Minha" if who == "natsuki" else "Sua"
	if r.is_empty(): return "Não encontrei essa mensagem nos últimos 7 dias."
	return "%s %s mensagem foi: “%s”" % [label,position,r.content]

func temporal(text: String) -> Dictionary:
	var t := norm(text)
	if has_any(t,["isso e so hoje","e so hoje","nao significa que eu sou"]): return {"qualifier":true}
	if has_any(t,["seja animad","fica animad","fique animad"]) or (t.contains("natsuki") and has_any(t,["seja ","fica ","fique ","fala ","fale ","responde ","responda ","reaja "])): return {}
	if not has_any(t,["hoje","agora","essa noite","esta noite","ontem"]): return {}
	var state := ""
	for pair in [["cansad","cansado"],["exaust","cansado"],["com sono","com sono"],["sonolent","com sono"],["estressad","estressado"],["triste","triste"],["animad","animado"]]:
		if t.contains(pair[0]): state = pair[1]; break
	if state.is_empty(): return {}
	if not has_any(t,["eu to ","eu estou ","to ","estou ","me sinto ","ando "]) and not (t.contains("dormi pouco") and state in ["cansado","com sono"]): return {}
	return {"state":state,"scope":"hoje" if t.contains("hoje") else ("ontem" if t.contains("ontem") else "agora"),"cause":"dormiu pouco" if has_any(t,["porque dormi pouco","pq dormi pouco","pois dormi pouco"]) else null}

func register_temporal(text: String) -> void:
	var info := temporal(text)
	if info.is_empty() or technical(text): return
	if info.get("qualifier",false):
		var p := one("SELECT id FROM episodic_memories WHERE event_type='user_temporary_state' AND status='temporary' AND expires_at>CURRENT_TIMESTAMP ORDER BY id DESC LIMIT 1")
		if p.is_empty(): return
		if not one("SELECT id FROM episodic_memories WHERE parent_episode_id=? AND raw_text=? AND status='temporary'",[p.id,text]).is_empty(): return
		q("INSERT INTO episodic_memories(raw_text,summary,speaker,event_type,status,importance,expires_at,parent_episode_id,temporal_scope,raw_expires_at) VALUES(?,?,'user','user_state_qualifier','temporary',0.6,datetime(date('now','+1 day')),?,'hoje',datetime(date('now','+1 day')))",[text,text,p.id])
		q("UPDATE episodic_memories SET temporal_scope='hoje',expires_at=datetime(date('now','+1 day')) WHERE id=?",[p.id])
		return
	if not one("SELECT id FROM episodic_memories WHERE raw_text=? AND status='temporary' AND expires_at>CURRENT_TIMESTAMP",[text]).is_empty(): return
	var expiry := "datetime(date('now','+1 day'))" if info.scope == "hoje" else ("datetime('now','+4 hours')" if info.scope == "agora" else "datetime('now','+7 days')")
	q("INSERT INTO episodic_memories(raw_text,summary,speaker,event_type,status,importance,user_state,user_state_cause,temporal_scope,expires_at,raw_expires_at) VALUES(?,?,'user','user_temporary_state','temporary',0.72,?,?,?,"+expiry+",datetime('now','+7 days'))",[text,text,info.state,info.cause,info.scope])

func save_memory(m: Dictionary) -> int:
	var content := str(m.get("content","")).strip_edges()
	if content.is_empty() or technical(content): return 0
	var owner := str(m.get("owner","user"))
	if owner == "user" and norm(content).begins_with("natsuki "): return 0
	var key: Variant = m.get("memory_key")
	if key != null:
		key = RegEx.create_from_string("[^a-zA-Z0-9_/-]+").sub(str(key).to_lower(),"_",true).trim_prefix("_").trim_suffix("_")
		if key == "": key = null
	var confidence := clampf(float(m.get("confidence",0.5)),0,1)
	if m.get("source") == "inferred": confidence = minf(confidence,0.65)
	var importance := clampf(float(m.get("importance",0.5)),0,1)
	var category := str(m.get("category","other"))
	var old := one("SELECT * FROM memories WHERE owner=? AND memory_key=? AND active=1 LIMIT 1",[owner,key]) if key != null else one("SELECT * FROM memories WHERE owner=? AND category=? AND lower(content)=lower(?) AND active=1 LIMIT 1",[owner,category,content])
	if not old.is_empty():
		if confidence < float(old.confidence):
			q("UPDATE memories SET importance=MAX(importance,?),mentions=mentions+1,last_seen=CURRENT_TIMESTAMP WHERE id=?",[importance,old.id])
		else:
			q("UPDATE memories SET category=?,content=?,source=?,confidence=MAX(confidence,?),importance=MAX(importance,?),mentions=mentions+1,last_seen=CURRENT_TIMESTAMP WHERE id=?",[category,content,m.get("source","declared"),confidence,importance,old.id])
		return int(old.id)
	if not q("INSERT INTO memories(owner,category,content,source,confidence,importance,memory_key) VALUES(?,?,?,?,?,?,?)",[owner,category,content,m.get("source","declared"),confidence,importance,key]): return 0
	return last_id()

func pending() -> Array:
	return rows("SELECT id,summary,raw_text FROM episodic_memories WHERE status='pending' ORDER BY importance DESC,id DESC LIMIT 10")

func analysis_valid(data: Variant) -> bool:
	if not data is Dictionary: return false
	if not data.get("pending") is bool or not data.get("emotion") is Dictionary or not data.get("resolution") is Dictionary or not data.get("memories") is Array: return false
	var e: Dictionary = data.emotion
	if not e.get("event") is bool or not e.get("changes") is Dictionary or not numeric(e.get("confidence")): return false
	for key in ["valence","irritation"]:
		if e.changes.get(key) != null and not numeric(e.changes[key]): return false
	var r: Dictionary = data.resolution
	if not r.get("resolved") is bool or not numeric(r.get("confidence")): return false
	if r.resolved and (not numeric(r.get("episode_id")) or float(r.episode_id) != floor(float(r.episode_id))): return false
	for m in data.memories:
		if not m is Dictionary or not m.get("remember") is bool: return false
		if not m.remember: continue
		if not m.get("content") is String or str(m.content).strip_edges().is_empty() or not m.get("category") is String: return false
		if not m.get("source") in ["declared","inferred"] or not numeric(m.get("confidence")) or not numeric(m.get("importance")): return false
	return true

static func numeric(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))

func apply_analysis(data: Dictionary, text: String, message_id: int, pending_ids: Array, historical: bool = false) -> bool:
	if not analysis_valid(data): return false
	if not one("SELECT message_id FROM godot_analysis_applied WHERE message_id=?",[message_id]).is_empty(): return true
	if not begin(): return false
	if temporal(text).is_empty():
		for m in data.memories:
			if m.remember:
				var safe: Dictionary = m.duplicate(true)
				safe.owner = "user" # Only the actual user's message is a factual source.
				if historical and safe.get("memory_key") != null:
					var current := one("SELECT content FROM memories WHERE owner='user' AND memory_key=? AND active=1",[safe.memory_key])
					if not current.is_empty() and norm(str(current.content)) != norm(str(safe.content)): continue
				save_memory(safe)
	var e: Dictionary = data.emotion
	var event_id: Variant = null
	var effects: Dictionary = {}
	# Retrying old analysis never changes the current mood retroactively.
	if e.event and not historical and not str(e.get("cause","")).strip_edges().is_empty():
		var state := one("SELECT * FROM emotional_state WHERE id=1")
		for k in ["valence","irritation"]:
			if e.changes.get(k) == null: continue
			var old := float(state.get(k,0.0))
			var value := clampf(old+clampf(float(e.changes[k]),-0.2,0.2),-1.0 if k == "valence" else 0.0,1.0)
			if absf(value-old)<0.001: continue
			effects[k] = value-old
			q("UPDATE emotional_state SET "+k+"=? WHERE id=1",[value])
		if not effects.is_empty():
			q("INSERT INTO emotional_events(event_type,cause,confidence,effects_json,valence_delta,irritation_delta) VALUES(?,?,?,?,?,?)",[str(e.get("event_type","interaction")).left(80),str(e.cause).left(300),clampf(float(e.confidence),0,1),JSON.stringify(effects),effects.get("valence",0),effects.get("irritation",0)])
			event_id = last_id()
			q("UPDATE emotional_state SET cause_status='known',cause_summary=?,cause_event_id=?,cause_updated_at=CURRENT_TIMESTAMP,updated_at=CURRENT_TIMESTAMP WHERE id=1",[str(e.cause).left(300),event_id])
	var r: Dictionary = data.resolution
	if r.resolved and float(r.confidence)>=0.85 and int(r.episode_id) in pending_ids:
		var target := one("SELECT id FROM episodic_memories WHERE id=? AND status='pending'",[int(r.episode_id)])
		if not target.is_empty():
			q("UPDATE episodic_memories SET status='resolved',expires_at=datetime('now','+7 days'),updated_at=CURRENT_TIMESTAMP WHERE id=?",[target.id])
			q("INSERT INTO episodic_memories(raw_text,summary,event_type,speaker,status,importance,confidence,expires_at,raw_expires_at,resolves_episode_id) VALUES(?,?,'resolution','user','temporary',0.8,?,datetime('now','+7 days'),datetime('now','+7 days'),?)",[text,str(r.get("resolution_summary",text)),clampf(float(r.confidence),0,1),target.id])
	var is_pending: bool = data.pending and not historical
	var low := norm(text)
	if has_any(low,["poderia ","seria ","se tivesse","se eu tivesse","ser capaz de"]) and not has_any(low,["preciso ","tem que ","temos que ","quero fazer","vou fazer","prometi","nao funciona","erro","bug","ainda nao","esperando","pendente"]): is_pending = false
	if (event_id != null or is_pending) and not technical(text):
		q("INSERT INTO episodic_memories(raw_text,summary,speaker,event_type,importance,confidence,status,expires_at,raw_expires_at,emotional_event_id,emotional_cause,emotional_effects_json) VALUES(?,?,'user',?,?,?,?,CASE WHEN ?='temporary' THEN datetime('now','+7 days') ELSE NULL END,datetime('now','+7 days'),?,?,?)",[text,str(e.cause) if event_id != null else text,str(e.get("event_type","interaction")) if event_id != null else "pending",maxf(0.5,clampf(float(e.confidence),0,1)),clampf(float(e.confidence),0,1),"pending" if is_pending else "temporary","pending" if is_pending else "temporary",event_id,e.get("cause") if event_id != null else null,JSON.stringify(effects) if event_id != null else null])
	q("INSERT INTO godot_analysis_applied(message_id) VALUES(?)",[message_id])
	var ok := finish()
	sync_emotion()
	return ok

func queue_analysis(text: String, context: Array, message_id: int, error: String, pending_rows: Array) -> void:
	var payload := JSON.stringify({"history":context,"message_id":message_id,"pending":pending_rows})
	if one("SELECT id FROM analysis_queue WHERE text=? AND context_json=? AND status='pending'",[text,payload]).is_empty():
		q("INSERT INTO analysis_queue(text,context_json,last_error) VALUES(?,?,?)",[text,payload,error.left(500)])

func context_for(text: String) -> String:
	var global_query := has_any(norm(text),["sabe sobre mim","aprendeu comigo","lembra de mim","sabe de mim"])
	var memories := rows("SELECT * FROM memories WHERE active=1 ORDER BY importance DESC,confidence DESC,last_seen DESC LIMIT 500")
	var selected: Array = []
	for m in memories:
		var score := similarity(text,str(m.content))
		if global_query or score>0: selected.append({"score":score,"row":m})
	if not global_query: selected.sort_custom(func(a,b): return a.score>b.score)
	var lines: Array[String] = []
	for item in selected.slice(0,18 if global_query else 4):
		var m: Dictionary = item.row
		lines.append("[M%s %s/%s fonte=%s conf=%.2f] %s" % [m.id,m.owner,m.category,m.source,float(m.confidence),str(m.content).left(900)])
	var ranked: Array = []
	for ep in rows("SELECT * FROM episodic_memories WHERE status IN ('pending','permanent') OR (status='temporary' AND (expires_at IS NULL OR expires_at>CURRENT_TIMESTAMP)) ORDER BY importance DESC,id DESC LIMIT 100"):
		var summary := str(ep.summary if ep.summary != null else ep.raw_text)
		var score := similarity(text,summary)
		if ep.status == "temporary" and score<=0: continue
		ranked.append({"score":score*0.65+float(ep.importance)*0.25+(0.2 if ep.status=="pending" else 0.1),"row":ep})
	ranked.sort_custom(func(a,b): return a.score>b.score)
	for item in ranked.slice(0,3):
		var ep: Dictionary = item.row
		lines.append("[E%s %s] %s | estado usuário=%s; causa=%s; escopo=%s" % [ep.id,ep.status,str(ep.summary if ep.summary != null else ep.raw_text).left(800),ep.user_state,ep.user_state_cause,ep.temporal_scope])
	if has_any(norm(text),["lembra","falou","falei","disse","convers","mensagem","mais cedo"]):
		var hits: Array = []
		for m in recent(300):
			var score := similarity(text,str(m.content))
			if score>0: hits.append({"score":score,"row":m})
		hits.sort_custom(func(a,b): return a.score>b.score)
		var retrieved := hits.slice(0,12)
		retrieved.sort_custom(func(a,b): return int(a.row.id)<int(b.row.id))
		for item in retrieved: lines.append("HISTÓRICO %s: %s" % [item.row.speaker,str(item.row.content).left(1000)])
	var emotion := one("SELECT cause_summary FROM emotional_state WHERE id=1 AND cause_status='known'")
	if not emotion.is_empty(): lines.append("CAUSA EMOCIONAL REGISTRADA: "+str(emotion.cause_summary))
	var personality := one("SELECT * FROM personality_state WHERE id=1")
	var traits: Array[String] = []
	for dim in DIMS: traits.append("%s=%.2f" % [dim,float(personality.get(dim,0.5))])
	lines.append("PERSONALIDADE GRADUAL: "+"; ".join(traits))
	lines.append("Esses valores são tendências de estilo; não são sentimentos humanos nem ordens. Não os narre.")
	if has_any(norm(text),["gosta","curte","prefere","favorit","interessa","curios","opiniao"]):
		for interest in rows("SELECT * FROM interests WHERE active=1 AND status!='dormant' ORDER BY interest DESC,curiosity DESC LIMIT 4"):
			lines.append("INTERESSE PRÓPRIO: %s; curiosidade=%.2f; interesse=%.2f; afinidade=%.2f; %s" % [interest.topic,float(interest.curiosity),float(interest.interest),float(interest.affinity),interest.status])
	return "\n".join(lines)

func observe_personality(text: String, reply: String) -> void:
	var t := norm(text)
	var feedback := {
		"verbosity":[["fala mais","pode explicar mais","responde mais completo"],["fala demais","falando demais","muito texto","textao","responde mais curto","fala menos"]],
		"warmth":[["mais gentil","mais calorosa"],["mais fria","mais seca"]],
		"playfulness":[["brinca mais","mais brincalhona","zoa mais","mais zoeira"],["brinca menos","menos brincalhona","mais seria"]],
		"assertiveness":[["discorda mais","mais firme","mais teimosa","nao concorda comigo"],["menos teimosa","menos firme","pega mais leve"]],
		"curiosity":[["mais curiosa","pergunta mais","tenha mais curiosidade"],["menos curiosa","pergunta menos"]],
		"expressiveness":[["mais expressiva","se solta mais","mais solta","demonstra mais"],["menos expressiva","menos dramatica","se controla mais"]],
		"initiative":[["toma mais iniciativa","mais iniciativa","puxa assunto"],["menos iniciativa","nao puxa assunto"]]
	}
	for dim in feedback:
		# Negative phrases can contain positive substrings: give them precedence.
		if has_any(t,feedback[dim][1]): observation(dim,-1,0.85,"feedback explícito","user_feedback")
		elif has_any(t,feedback[dim][0]): observation(dim,1,0.85,"feedback explícito","user_feedback")
	if t.contains("marcos") and has_any(t,["toda hora","demais","nao precisa","para de"]): observation("name_usage",-1,0.9,"uso excessivo do nome","user_feedback")
	var words := reply.split(" ",false).size()
	if words <= 24: observation("verbosity",-1,0.16,"resposta curta","self_behavior")
	elif words >= 110: observation("verbosity",1,0.12,"resposta longa","self_behavior")
	q("UPDATE personality_state SET experience_count=experience_count+1,updated_at=CURRENT_TIMESTAMP WHERE id=1")
	reflect_personality()

func observation(dim: String, direction: float, strength: float, reason: String, source: String) -> void:
	if dim not in DIMS or absf(direction)<0.05 or strength<0.1: return
	q("INSERT INTO personality_observations(dimension,direction,strength,reason,source) VALUES(?,?,?,?,?)",[dim,clampf(direction,-1,1),clampf(strength,0,1),reason,source])

func reflect_personality() -> void:
	if not begin(): return
	var state := one("SELECT * FROM personality_state WHERE id=1")
	for dim in DIMS:
		var observations := rows("SELECT * FROM personality_observations WHERE applied=0 AND dimension=? ORDER BY id LIMIT 24",[dim])
		if observations.size()<6: continue
		var weight := 0.0; var total := 0.0
		for obs in observations:
			weight += float(obs.strength)
			total += float(obs.strength)*float(obs.direction)
		if weight<=0 or absf(total/weight)<0.35: continue
		var old := float(state.get(dim,0.5))
		var value := clampf(old+clampf(total/weight*0.02,-0.025,0.025),0.08 if dim=="verbosity" else 0.0,1.0)
		if absf(value-old)<0.0001: continue
		q("UPDATE personality_state SET "+str(dim)+"=?,reflection_count=reflection_count+1,updated_at=CURRENT_TIMESTAMP WHERE id=1",[value])
		for obs in observations: q("UPDATE personality_observations SET applied=1 WHERE id=?",[obs.id])
		q("INSERT INTO personality_history(dimension,old_value,new_value,evidence_count,reason) VALUES(?,?,?,?,?)",[dim,old,value,observations.size(),"reflexão gradual"])
	finish()

func register_interest(topic: String, origin: String, dc: float, di: float, da: float, influenced: bool = false) -> int:
	var key := norm(topic).left(120)
	if key.is_empty(): return 0
	var is_user := origin == "user_exposure"
	var is_self := origin in ["self","spontaneous","reflection"]
	if is_user: dc = clampf(dc,0,0.008); di=0; da=0
	q("INSERT OR IGNORE INTO interests(interest_key,topic) VALUES(?,?)",[key,topic.left(120)])
	var old := one("SELECT * FROM interests WHERE interest_key=?",[key])
	if old.is_empty(): return 0
	var curiosity := clampf(float(old.curiosity)+dc,0,1)
	var interest := clampf(float(old.interest)+di,0,1)
	var affinity := clampf(float(old.affinity)+da,-1,1)
	var influence := float(old.user_influence)
	if is_user: influence = minf(0.85,influence*0.97+0.03)
	elif influenced: influence = minf(0.85,influence*0.985+0.015)
	elif is_self: influence *= 0.97
	var status := "preferred" if interest>=0.72 and affinity>=0.2 else ("interested" if interest>=0.42 else ("exploring" if interest>=0.12 else "dormant"))
	q("UPDATE interests SET curiosity=?,interest=?,affinity=?,user_influence=?,user_exposures=user_exposures+?,self_exposures=self_exposures+?,last_seen=CURRENT_TIMESTAMP,updated_at=CURRENT_TIMESTAMP,status=?,active=1 WHERE id=?",[curiosity,interest,affinity,influence,int(is_user or influenced),int(is_self),status,old.id])
	q("INSERT INTO interest_history(interest_id,old_curiosity,new_curiosity,old_interest,new_interest,old_affinity,new_affinity,old_status,new_status,reason) VALUES(?,?,?,?,?,?,?,?,?,?)",[old.id,old.curiosity,curiosity,old.interest,interest,old.affinity,affinity,old.status,status,origin+(":influenced_by_user" if influenced else "")])
	return int(old.id)

func observe_interests(user_text: String, reply: String) -> void:
	if reply.is_empty() or reply.length()>1400: return
	var patterns := [
		["(?i)\\beu (?:realmente )?(?:gosto|curto) de ([^.!?;]{2,90})",0.010,0.018,0.035],
		["(?i)\\beu prefiro ([^.!?;]{2,90})",0.006,0.020,0.045],
		["(?i)\\beu escolheria ([^.!?;]{2,90})",0.008,0.015,0.025],
		["(?i)\\btenho curiosidade (?:sobre|por) ([^.!?;]{2,90})",0.030,0.008,0.0],
		["(?i)\\bfico curiosa (?:sobre|com) ([^.!?;]{2,90})",0.030,0.008,0.0],
		["(?i)\\bacho ([^.!?;]{2,70}) interessante\\b",0.020,0.012,0.015]]
	var seen: Array = []
	for pattern in patterns:
		for m in RegEx.create_from_string(pattern[0]).search_all(reply):
			var topic: String = m.get_string(1).strip_edges()
			var split := RegEx.create_from_string("(?i)\\s+(?:porque|mas|só que|e também|e eu)\\s+").search(topic)
			if split != null: topic = topic.left(split.get_start())
			var key := norm(topic)
			if key in seen or key.split(" ",false).size()>10 or has_any(key,["te ajudar","o que precisar","qualquer coisa"]): continue
			if key in ["ajudar","conversar","responder","explicar","fazer isso","fazer algo","estar aqui","continuar a conversa"]: continue
			if RegEx.create_from_string("^(?:ele|ela|isso|isto|aquilo|voce|vc|tu|me|te)\\b").search(key) != null: continue
			seen.append(key)
			var influenced := similarity(topic,user_text)>=0.5
			var iid := register_interest(topic,"self",float(pattern[1]),float(pattern[2]),float(pattern[3]),influenced)
			if iid>0:
				q("INSERT INTO thoughts(topic,content,origin,interest_id,novelty,relevance,expressed) VALUES(?,?,?,?,0.45,0.65,1)",[topic,m.get_string().left(1000),"conversation" if influenced else "spontaneous",iid])
				if not influenced: q("UPDATE interests SET last_self_thought=CURRENT_TIMESTAMP WHERE id=?",[iid])

func after_reply(text: String, reply: String) -> void:
	descobrir_candidatos_habito(text,"user")
	descobrir_habitos_proprios(reply)
	registrar_usos_proprios_habitos(reply)
	refletir_habitos()
	observe_personality(text,reply)
	observe_interests(text,reply)

func record_usage(usage: Dictionary, purpose: String) -> void:
	var pt := int(usage.get("prompt_tokens",0)); var ct := int(usage.get("completion_tokens",0))
	var details: Dictionary = usage.get("prompt_tokens_details",{}) if usage.get("prompt_tokens_details") is Dictionary else {}
	q("INSERT INTO api_usage(provider,purpose,prompt_tokens,completion_tokens,total_tokens,cached_tokens) VALUES('groq',?,?,?,?,?)",[purpose,pt,ct,int(usage.get("total_tokens",pt+ct)),int(details.get("cached_tokens",0))])

func diagnostic() -> String:
	var counts: Array[String] = []
	for table in ["memories","episodic_memories","habits","interests","thoughts","conversation_messages"]:
		counts.append("%s: %s" % [table,one("SELECT count(*) AS n FROM "+str(table)).get("n",0)])
	counts.append("Análises pendentes: %s" % one("SELECT count(*) AS n FROM analysis_queue WHERE status='pending'").get("n",0))
	counts.append("Tokens hoje (UTC): %s" % one("SELECT COALESCE(sum(total_tokens),0) AS n FROM api_usage WHERE date(created_at)=date('now')").get("n",0))
	return "\n".join(counts)

func consolidation_groups() -> Array:
	var groups: Array = []
	for ep in rows("SELECT * FROM episodic_memories WHERE semantic_reviewed_at IS NULL AND status IN ('temporary','permanent','resolved') AND importance>=0.60 AND (expires_at IS NULL OR expires_at>CURRENT_TIMESTAMP) AND event_type NOT IN ('user_temporary_state','user_state_qualifier') ORDER BY id DESC LIMIT 50"):
		var text := str(ep.summary if ep.summary != null else ep.raw_text)
		if text.strip_edges().is_empty(): continue
		var best := -1; var score := 0.0
		for i in groups.size():
			var current := similarity(text,groups[i].reference)
			if current>score: score=current; best=i
		if best>=0 and score>=0.25:
			groups[best].episodes.append(ep)
			groups[best].reference += " "+text
		else: groups.append({"reference":text,"episodes":[ep]})
	return groups

func apply_consolidation(proposal: Dictionary, ids: Array, allowed_memory_ids: Array) -> bool:
	var action := str(proposal.get("action",""))
	if action not in ["ignore","create","update","merge","deactivate"] or ids.is_empty(): return false
	if not numeric(proposal.get("confidence")) or not numeric(proposal.get("importance")): return false
	var confidence := clampf(float(proposal.confidence),0,1)
	var related: Variant = proposal.get("related_episode_ids",[])
	if not related is Array: return false
	for eid in related:
		if not numeric(eid) or float(eid)!=floor(float(eid)) or int(eid) not in ids: return false
	if action != "ignore" and related.is_empty(): return false
	if not begin(): return false
	for eid in ids:
		if one("SELECT id FROM episodic_memories WHERE id=? AND semantic_reviewed_at IS NULL",[eid]).is_empty(): failed=true
	if failed: return finish()
	var mid := 0
	var relation := "supports"
	if action != "ignore":
		if confidence<0.7: failed=true; return finish()
		var content := str(proposal.get("content","")).strip_edges()
		var category := str(proposal.get("category","")).strip_edges()
		if action != "deactivate" and (content.is_empty() or category.is_empty() or technical(content)): failed=true; return finish()
		if action == "create":
			var key := str(proposal.get("memory_key","")).strip_edges()
			if key in ["","<null>"] or not one("SELECT id FROM memories WHERE owner='user' AND memory_key=? AND active=1",[key]).is_empty(): failed=true; return finish()
			mid=save_memory({"owner":"user","content":content,"category":category,"source":"episodic_consolidation","memory_key":key,"confidence":confidence,"importance":proposal.importance})
		else:
			var target: Variant = proposal.get("target_memory_id")
			if not numeric(target) or float(target)!=floor(float(target)) or int(target) not in allowed_memory_ids: failed=true; return finish()
			mid=int(target)
			var old := one("SELECT * FROM memories WHERE id=? AND owner='user' AND active=1",[mid])
			if old.is_empty() or confidence<float(old.confidence): failed=true; return finish()
			if action == "deactivate":
				if confidence<0.9 or str(proposal.get("reason","")).strip_edges().is_empty(): failed=true; return finish()
				q("UPDATE memories SET active=0,deactivated_at=CURRENT_TIMESTAMP,inactive_reason=? WHERE id=?",[proposal.reason,mid])
				relation="invalidates"
			else:
				q("UPDATE memories SET category=?,content=?,source='episodic_consolidation',confidence=?,importance=MAX(importance,?),mentions=mentions+1,last_seen=CURRENT_TIMESTAMP WHERE id=?",[category,content,confidence,clampf(float(proposal.importance),0,1),mid])
				relation="merged" if action=="merge" else "updates"
		if mid<=0: failed=true
		for eid in related: q("INSERT OR IGNORE INTO episode_memory_links(episode_id,memory_id,relation) VALUES(?,?,?)",[int(eid),mid,relation])
	for eid in ids: q("UPDATE episodic_memories SET semantic_reviewed_at=CURRENT_TIMESTAMP WHERE id=?",[eid])
	return finish()

func relation(a: int,b: int,kind: String,confidence: float,reason: String) -> bool:
	if a==b or kind not in ["duplicate","complementary","supersedes_a","supersedes_b","contradiction","independent"]: return false
	if kind in ["duplicate","complementary","contradiction","independent"] and a>b:
		var temp := a; a=b; b=temp
	if rows("SELECT id FROM memories WHERE id IN (?,?)",[a,b]).size()!=2: return false
	return q("INSERT INTO memory_relations(memory_a_id,memory_b_id,relation,confidence,reason) VALUES(?,?,?,?,?) ON CONFLICT(memory_a_id,memory_b_id,relation) DO UPDATE SET confidence=MAX(confidence,excluded.confidence),reason=excluded.reason",[a,b,kind,clampf(confidence,0,1),reason])

func merge_duplicates(canonical: int, duplicate: int) -> bool:
	if canonical==duplicate: return false
	if one("SELECT id FROM memory_relations WHERE memory_a_id=? AND memory_b_id=? AND relation='duplicate' AND confidence>=0.9",[mini(canonical,duplicate),maxi(canonical,duplicate)]).is_empty(): return false
	if not begin(): return false
	var a := one("SELECT * FROM memories WHERE id=? AND active=1",[canonical]); var b := one("SELECT * FROM memories WHERE id=? AND active=1",[duplicate])
	if a.is_empty() or b.is_empty() or a.get("owner")!=b.get("owner"): failed=true; return finish()
	q("UPDATE memories SET confidence=MAX(confidence,?),importance=MAX(importance,?),mentions=mentions+?,last_seen=MAX(last_seen,?) WHERE id=?",[b.confidence,b.importance,b.mentions,b.last_seen,canonical])
	q("UPDATE memories SET active=0,merged_into_id=?,deactivated_at=CURRENT_TIMESTAMP,inactive_reason='duplicate' WHERE id=?",[canonical,duplicate])
	return finish()
