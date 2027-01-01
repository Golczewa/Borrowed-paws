extends Node3D
## F6 opens a bare board. Start its session with the normal cast, camera and HUD.

func _ready() -> void:
	if get_parent() == get_tree().root:
		_start_standalone.call_deferred()


func _start_standalone() -> void:
	if get_tree().current_scene != self:
		return
	var game = load("res://scenes/game.tscn").instantiate()
	var catalog := load(game.CATALOG_PATH) as PawCatalog
	for heist in catalog.heists:
		if heist.board != null and heist.board.resource_path == scene_file_path:
			game.opening_heist = heist.id
			get_tree().change_scene_to_node(game)
			return
	game.free()
	push_error("Brak planszy w katalogu napadów: %s" % scene_file_path)
