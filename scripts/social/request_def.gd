class_name PawRequest
extends Resource

@export var id: StringName
@export var display_name: String
@export var target_role_ids: Array[StringName]
@export_range(0.2, 8.0) var talk_time: float = 1.25
@export var variants: Array[PawRequestVariant]
@export var dialogue: DialogicTimeline
@export var delegated_choice: StringName
