extends SceneTree
const Store = preload("res://scripts/natsuki_store.gd")
const Brain = preload("res://scripts/natsuki_brain.gd")
const Service = preload("res://scripts/natsuki_service.gd")
var passed := 0
var failed_tests := 0
var s = Store.new()

func check(ok: bool, label: String) -> void:
	if ok:
		passed+=1
		print("PASS ",label)
	else:
		failed_tests+=1
		push_error("FAIL "+label)

func empty_analysis() -> Dictionary:
	return {"pending":false,"resolution":{"resolved":false,"episode_id":null,"confidence":0.0,"resolution_summary":null},"emotion":{"event":false,"event_type":"none","cause":"none","confidence":0.0,"changes":{"valence":null,"irritation":null}},"memories":[]}

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	s.database_path="user://natsuki_test.db"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(s.database_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(s.database_path+".pre_gd.bak"))
	check(s.iniciar(),"SQLite real / copy and open")
	check(FileAccess.file_exists(s.database_path+".pre_gd.bak"),"backup before mutation")
	# All following writes target only natsuki_test.db, never the uploaded DB.
	s.q("PRAGMA foreign_keys=OFF")
	for table in ["conversation_messages","episode_memory_links","memory_relations","episodic_memories","memories","emotional_events","personality_observations","personality_history","interests","thoughts","interest_history","habits","habit_observations","habit_history","analysis_queue","api_usage","godot_analysis_applied"]: s.q("DELETE FROM "+str(table))
	s.q("PRAGMA foreign_keys=ON")
	s.q("UPDATE emotional_state SET valence=0,irritation=0,cause_status='unknown'")
	s.session="test-session"
	s.message("user","primeira fala de teste")
	s.message("natsuki","resposta inicial de teste")
	s.message("user","segunda fala de teste")
	check(s.recall("Qual foi minha última mensagem?").contains("segunda fala de teste"),"recall excludes current question")
	check(s.recall("Qual foi minha penúltima mensagem?").contains("primeira fala de teste"),"penultimate recall")
	check(s.recall("Qual foi sua primeira mensagem?").contains("resposta inicial de teste"),"assistant recall")
	check(s.recall("O que você gosta de fazer?")=="","non-positional question is not intercepted")
	s.q("UPDATE conversation_messages SET created_at=datetime('now','-8 days')")
	check(s.recall("Qual foi minha última mensagem?").contains("Não encontrei"),"recall retention")
	s.register_temporal("Hoje eu estou cansado porque dormi pouco")
	check(not s.one("SELECT id FROM episodic_memories WHERE user_state='cansado' AND user_state_cause='dormiu pouco'").is_empty(),"temporary state and cause")
	var before: int = int(s.one("SELECT count(*) AS n FROM episodic_memories").n)
	s.register_temporal("Natsuki, fica animada agora")
	check(int(s.one("SELECT count(*) AS n FROM episodic_memories").n)==before,"user state does not capture commands to Natsuki")
	s.register_temporal("Isso é só hoje")
	check(not s.one("SELECT id FROM episodic_memories WHERE event_type='user_state_qualifier' AND parent_episode_id IS NOT NULL").is_empty(),"temporal qualifier linkage")
	var m := {"remember":true,"owner":"user","category":"favorite","content":"O carro favorito de teste é Alfa.","source":"declared","confidence":0.95,"importance":0.8,"memory_key":"favorite_car_test"}
	var mid: int = s.save_memory(m)
	check(mid>0,"semantic insert")
	m.content="O carro favorito de teste é Beta."; m.confidence=0.5; m.source="inferred"
	check(s.save_memory(m)==mid and str(s.one("SELECT content FROM memories WHERE id=?",[mid]).content).contains("Alfa"),"weak inference cannot replace declaration")
	m.content="O carro favorito de teste é Gama."; m.confidence=1.0; m.source="declared"
	check(s.save_memory(m)==mid and str(s.one("SELECT content FROM memories WHERE id=?",[mid]).content).contains("Gama"),"explicit correction updates stable key")
	check(s.context_for("carro favorito").contains("Gama"),"semantic retrieval")
	var invalid := empty_analysis(); invalid.memories=[{"remember":true}]
	var count_before: int = int(s.one("SELECT count(*) AS n FROM memories").n)
	check(not s.apply_analysis(invalid,"teste",100,[]) and int(s.one("SELECT count(*) AS n FROM memories").n)==count_before,"invalid analysis writes nothing")
	var analysis := empty_analysis()
	analysis.emotion={"event":true,"event_type":"test","cause":"feedback de teste","confidence":0.9,"changes":{"valence":0.4,"irritation":0.1}}
	check(s.apply_analysis(analysis,"mensagem de teste",101,[]),"transactional emotional application")
	check(absf(Brain.valence-0.2)<0.00001 and absf(Brain.irritation-0.1)<0.00001,"emotion delta clamp")
	check(s.apply_analysis(analysis,"mensagem de teste",101,[]) and absf(Brain.valence-0.2)<0.00001,"idempotent analysis")
	check(not s.one("SELECT id FROM emotional_state WHERE cause_status='known' AND cause_event_id IS NOT NULL").is_empty(),"causal event persisted")
	s.q("UPDATE emotional_state SET valence=1.0")
	analysis.emotion.changes={"valence":0.2,"irritation":0.0}
	var event_count: int=int(s.one("SELECT count(*) AS n FROM emotional_events").n)
	check(s.apply_analysis(analysis,"clamp",102,[]) and int(s.one("SELECT count(*) AS n FROM emotional_events").n)==event_count,"no phantom emotion at saturation")
	analysis=empty_analysis(); analysis.pending=true
	check(s.apply_analysis(analysis,"Eu poderia abrir apps",103,[]) and s.pending().is_empty(),"hypothetical capability is not pending")
	check(s.apply_analysis(analysis,"Preciso corrigir o bug de teste",104,[]) and s.pending().size()==1,"concrete pending task")
	var pid: int=int(s.pending()[0].id)
	analysis=empty_analysis(); analysis.resolution={"resolved":true,"episode_id":pid,"confidence":1.0,"resolution_summary":"Bug de teste corrigido"}
	check(s.apply_analysis(analysis,"resolvi",105,[]) and s.pending().size()==1,"resolution limited to supplied IDs")
	check(s.apply_analysis(analysis,"resolvi",106,[pid]) and s.pending().is_empty(),"pending resolution and episode")
	analysis=empty_analysis(); analysis.memories=[m]
	count_before=int(s.one("SELECT mentions FROM memories WHERE id=?",[mid]).mentions)
	check(s.apply_analysis(analysis,"Hoje eu estou cansado",107,[]) and int(s.one("SELECT mentions FROM memories WHERE id=?",[mid]).mentions)==count_before,"temporary state blocked from semantic storage")
	s.q("UPDATE emotional_state SET valence=1,irritation=1,updated_at=datetime('now','-24 hours')")
	s.decay()
	check(absf(Brain.valence-exp(-0.6))<0.001 and absf(Brain.irritation-exp(-2.4))<0.001,"time-based emotion decay")
	s.q("UPDATE personality_state SET verbosity=0.24")
	for i in 5: s.observation("verbosity",-1,0.9,"teste","user_feedback")
	s.reflect_personality()
	check(absf(float(s.one("SELECT verbosity FROM personality_state").verbosity)-0.24)<0.00001,"personality needs repeated evidence")
	s.observation("verbosity",-1,0.9,"teste","user_feedback"); s.reflect_personality()
	check(absf(float(s.one("SELECT verbosity FROM personality_state").verbosity)-0.22)<0.00001,"personality gradual step")
	var iid: int=s.register_interest("xadrez","user_exposure",1,1,1)
	var interest: Dictionary=s.one("SELECT * FROM interests WHERE id=?",[iid])
	check(absf(float(interest.interest)-0.1)<0.00001 and float(interest.affinity)==0.0,"user exposure does not create Natsuki preference")
	s.observe_interests("vamos falar de xadrez","Eu gosto de xadrez.")
	check(float(s.one("SELECT interest FROM interests WHERE id=?",[iid]).interest)>0.1,"self-expression evolves own interest")
	check(int(s.one("SELECT count(*) AS n FROM thoughts").n)==1,"thought separate from fact memory")
	check(Brain.escolher_comportamento("me zoa")=="provocar_aterrado","social play router")
	check(Brain.escolher_comportamento("agora é sério")=="conversar_serio" and Brain.resenha_turnos==0,"serious request ends play")
	check(Service.needs_analysis("Oi, eu tenho um projeto novo"),"greeting does not hide durable fact")
	check(not Service.needs_analysis("oi"),"casual greeting skips analyzer")
	s.after_reply("fala menos","Entendi.")
	check(not s.failed,"habit, personality, interest pipeline no SQL errors")
	# Consolidation: reject invented provenance, accept valid evidence atomically.
	s.q("INSERT INTO episodic_memories(raw_text,summary,speaker,event_type,status,importance) VALUES('fato de teste','fato de teste','user','test','permanent',0.99)")
	var eid: int=s.last_id()
	var p := {"action":"create","target_memory_id":null,"category":"project","memory_key":"project_test","content":"Projeto de teste.","confidence":0.95,"importance":0.8,"related_episode_ids":[eid+99999],"reason":"teste"}
	check(not s.apply_consolidation(p,[eid],[]),"reject invented provenance IDs")
	p.related_episode_ids=[eid]
	check(s.apply_consolidation(p,[eid],[]),"consolidation with real evidence")
	check(not s.one("SELECT memory_id FROM episode_memory_links WHERE episode_id=?",[eid]).is_empty(),"consolidation provenance persisted")
	check(not s.apply_consolidation(p,[eid],[]),"reviewed group cannot apply twice")
	# Confirm no FK corruption after the full pipeline.
	check(s.rows("PRAGMA foreign_key_check").is_empty(),"foreign key integrity")
	check(s.one("PRAGMA quick_check").values()[0]=="ok","SQLite integrity after writes")
	var original_valence := Brain.valence
	s.fechar()
	check(s.iniciar() and absf(Brain.valence-original_valence)<0.00001,"state survives reopening")
	s.fechar()
	print("RESULT ",passed," passed; ",failed_tests," failed")
	quit(0 if failed_tests==0 else 1)
