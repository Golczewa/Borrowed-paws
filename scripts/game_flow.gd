extends Node

const FOREST_SCENE_PATH := "res://scenes/legacy/forest_prototype.tscn"
const HEIST_SCENE_PATH := "res://scenes/heists/heist_session.tscn"

@onready var _scene_slot: Node = $SceneSlot


func _ready() -> void:
	var scene_path := HEIST_SCENE_PATH if "--heist" in OS.get_cmdline_user_args() else FOREST_SCENE_PATH
	var starting_scene := load(scene_path) as PackedScene
	if starting_scene == null:
		push_error("Could not load starting scene: %s" % scene_path)
		return
	set_scene(starting_scene)


func set_scene(scene: PackedScene) -> void:
	var next_scene: Node
	if scene != null:
		next_scene = scene.instantiate()
		if next_scene == null:
			return

	if _scene_slot.get_child_count() > 0:
		var previous_scene := _scene_slot.get_child(0)
		_scene_slot.remove_child(previous_scene)
		previous_scene.queue_free()

	if next_scene != null:
		_scene_slot.add_child(next_scene)
