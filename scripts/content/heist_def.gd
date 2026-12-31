class_name PawHeist
extends Resource

@export var id: StringName
@export var board: PackedScene
@export var starting_body: StringName
@export var cast: Array[PawCharacter]
@export var display_name: String
@export_multiline var description: String
@export var loot_id: StringName
@export var loot_name: String
@export var loot_scene: PackedScene
@export var guard_id: StringName
@export var security: PawSecurity
@export var requests: Array[PawRequest]
@export var unlock_any: Array[StringName]
@export var unlock_all: Array[StringName]
@export var discoveries: Array[StringName]
@export var preparation_ids: Array[StringName] = [&"info", &"crate", &"side"]
@export_multiline var delivery_tip: String
@export var report_dialogue: DialogicTimeline
