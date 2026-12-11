@tool
extends EditorScript
## File > Run (Ctrl+Shift+X) para (re)gerar os cérebros de exemplo em res://Enemies/Brains/.
## Atenção: sobrescreve os .tres desse nome. Para cérebros próprios, duplique o arquivo antes de editar.

func _run() -> void:
	EnemyBrainBuilder.build_all("res://Enemies/Brains")
	print("Cérebros gerados em res://Enemies/Brains")
