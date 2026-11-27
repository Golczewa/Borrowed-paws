class_name PawSecurity
extends Resource

@export var report_marker_id: StringName = &"report"
@export var alarm_marker_id: StringName = &"alarm_post"
@export var release_marker_id: StringName = &"release"
@export var independent_alarm_station: bool = false
@export var alarm_sound: AudioStream
@export var allow_debug_controls: bool = true
@export var witness_role_ids: Array[StringName]
@export var authorized_carrier_roles: Array[StringName]
@export var relationships: Array[PawRelationship]
@export_flags_3d_physics var obstruction_mask: int = 1
@export_range(1.0, 40.0) var sight_range: float = 8.0
@export_range(5.0, 180.0) var sight_half_angle: float = 63.0
@export_range(1.0, 60.0) var alarm_time: float = 9.0
@export_range(0.5, 10.0) var search_time: float = 3.0
@export_range(0.25, 8.0) var check_time: float = 1.65
@export_range(1.0, 30.0) var detention_time: float = 6.0
@export_range(1.0, 20.0) var exit_clearance_distance: float = 5.0
