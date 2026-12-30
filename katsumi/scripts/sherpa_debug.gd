
extends Label

func _ready() -> void:
	var debug_path := "res://addons/KatsumiSherpa/bin/debug/KatsumiSherpa-debug.aar"
	var release_path := "res://addons/KatsumiSherpa/bin/release/KatsumiSherpa-release.aar"

	var resultado := "KATSUMI SHERPA | DIAGNOSTICO\n\n"

	resultado += verificar_arquivo("DEBUG", debug_path)
	resultado += "\n\n"
	resultado += verificar_arquivo("RELEASE", release_path)

	resultado += "\n\nSINGLETON KATSUMI SHERPA:\n"

	if Engine.has_singleton("KatsumiSherpa"):
		resultado += "ENCONTRADO!\n"
		var plugin = Engine.get_singleton("KatsumiSherpa")

		if plugin.has_method("ping"):
			resultado += "PING: " + str(plugin.ping())
		else:
			resultado += "O plugin existe, mas nao tem metodo ping."
	else:
		resultado += "NAO ENCONTRADO\n"

	resultado += "\n\nSINGLETONS DISPONIVEIS:\n"

	for singleton_name in Engine.get_singleton_list():
		resultado += str(singleton_name) + "\n"

	resultado += "\nPASTA DO PROJETO:\n"
	resultado += ProjectSettings.globalize_path("res://")

	text = resultado
	print(resultado)


func verificar_arquivo(nome: String, caminho: String) -> String:
	var resultado := nome + ":\n"
	resultado += caminho + "\n"

	if FileAccess.file_exists(caminho):
		resultado += "ENCONTRADO"
		print("OK: ", caminho)
	else:
		resultado += "NAO ENCONTRADO"
		print("ERRO: arquivo nao encontrado: ", caminho)

	return resultado
