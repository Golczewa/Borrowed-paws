class_name PawAccessRegion
extends NavigationRegion3D

signal access_changed

@export var display_name: String = "strefa służbowa"
@export var allowed_role_ids: Array[StringName] = []:
	set(value):
		allowed_role_ids = value
		access_changed.emit()


func allows(role_id: StringName) -> bool:
	return role_id in allowed_role_ids
