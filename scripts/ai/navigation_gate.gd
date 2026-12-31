class_name PawNavigationGate
extends Node3D

signal state_changed

@export var display_name: String = "brama"
@export var initial_open: bool = true
@export var links: Array[NavigationLink3D] = []
@export var blocker: CollisionShape3D
@export var closed_visual: Node3D

var is_open: bool:
	get:
		return _is_open

var _is_open: bool


func _ready() -> void:
	set_open(initial_open)


func set_open(open: bool) -> void:
	_is_open = open
	for link in links:
		link.enabled = open
	if blocker != null:
		blocker.set_deferred(&"disabled", open)
	if closed_visual != null:
		closed_visual.visible = not open
	state_changed.emit()
