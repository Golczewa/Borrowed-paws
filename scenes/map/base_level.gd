class_name Level
extends Node3D

@export var rooms: Array[PackedScene]

var animals: Array[AnimalCharacter]
var curr_room: Room
var curr_room_num := 1


# F6 on a level or a room needs the same player and camera as --forest.
static func play_standalone(tree: SceneTree, room_path := "") -> void:
	var prototype := (load("res://scenes/legacy/forest_prototype.tscn") as PackedScene).instantiate()
	if not room_path.is_empty():
		var level: Level = prototype.get_node("Level")
		level.curr_room_num = level.rooms.find_custom(
			func(room: PackedScene) -> bool: return room.resource_path == room_path
		)
		if level.curr_room_num == -1:
			push_error("Pokój nie należy do lasu: %s" % room_path)
			prototype.free()
			return
	tree.change_scene_to_node(prototype)


func _ready() -> void:
	if get_parent() == get_tree().root:
		play_standalone.call_deferred(get_tree())
		return
	var player := get_tree().get_first_node_in_group("player")
	if player == null or not player.has_method("get_animals"):
		push_error("Poziom wymaga węzła Player ze sceny forest_prototype.tscn.")
		return
	animals = player.get_animals()
	_open_room(curr_room_num)


func next_room() -> void:
	if curr_room_num + 1 < rooms.size():
		_open_room(curr_room_num + 1)


func _open_room(index: int) -> void:
	if index < 0 or index >= rooms.size() or rooms[index] == null:
		push_error("Nieprawidłowy indeks pokoju: %d" % index)
		return
	var room := rooms[index].instantiate() as Room
	if room.spawns.size() != animals.size() or room.spawns.has(null):
		push_error("Punkty startowe nie odpowiadają zwierzętom: %s" % room.scene_file_path)
		room.free()
		return
	if curr_room != null:
		curr_room.queue_free()
	curr_room = room
	curr_room_num = index
	add_child(curr_room)
	for i in animals.size():
		animals[i].global_position = curr_room.spawns[i].global_position
		animals[i].reset_physics_interpolation()
