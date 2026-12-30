extends Node

func _ready():
	print("==============================")
	print("KATSUMI SHERPA | TESTE ANDROID")
	print("==============================")

	if not Engine.has_singleton("KatsumiSherpa"):
		print("❌ KATSUMI SHERPA | SINGLETON NAO ENCONTRADO")
		return

	var sherpa = Engine.get_singleton("KatsumiSherpa")

	print("✅ ", sherpa.ping())
	print("VERSAO: ", sherpa.getBridgeVersion())
	print("NATIVE: ", sherpa.loadNativeLibraries())
