class_name PawRequestVariant
extends Resource

enum Alarm { ANY, QUIET, ALARM }
enum Effect { NONE, INSPECT, CLUE, CHECK }

@export var id: StringName
@export var requester_role_ids: Array[StringName]
@export_range(-100, 100) var minimum_trust: int = -100
@export var requires_alarm: Alarm
@export var requires_clear_record: bool
@export var requires_suspect: bool
@export var requires_access_marker_id: StringName
@export var requires_no_delivery_order: bool
@export_multiline var text: String
@export var effect: Effect
@export var marker_id: StringName
@export var fact_id: StringName
@export_range(0.0, 60.0) var duration: float = 6.0


func is_fallback() -> bool:
	return requester_role_ids.is_empty() and minimum_trust <= -100 and requires_alarm == Alarm.ANY \
		and not requires_clear_record and not requires_suspect and requires_access_marker_id == &"" and not requires_no_delivery_order
