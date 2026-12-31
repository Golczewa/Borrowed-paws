class_name PawRouteMotion
extends RefCounted

enum Step { MOVING, ARRIVED, BLOCKED }

const ARRIVAL_DISTANCE := 0.24
const PROGRESS_DISTANCE := 0.08
const STALL_TIMEOUT := 1.75

var body: AnimalCharacter
var agent: NavigationAgent3D
var route: PawRoutePlanner.Route
var last_direction: Vector3

var _best_remaining: float
var _stall_time: float


func _init(actor: AnimalCharacter, agent_name: String = "OrderNavigationAgent") -> void:
	body = actor
	agent = NavigationAgent3D.new()
	agent.name = agent_name
	agent.path_desired_distance = ARRIVAL_DISTANCE
	agent.target_desired_distance = ARRIVAL_DISTANCE
	agent.path_max_distance = 0.65
	body.add_child(agent)


func begin(new_route: PawRoutePlanner.Route) -> void:
	route = new_route
	last_direction = Vector3.ZERO
	_best_remaining = INF
	_stall_time = 0.0
	agent.navigation_layers = route.layers
	agent.target_position = route.destination


func stop() -> void:
	route = null
	body.set_ai_direction(Vector3.ZERO)


func step(delta: float) -> Step:
	var next := agent.get_next_path_position()
	var position := body.global_position
	var to_target := route.destination - position
	if absf(to_target.y) <= 0.65 and Vector2(to_target.x, to_target.z).length() <= ARRIVAL_DISTANCE:
		stop()
		return Step.ARRIVED

	if agent.is_navigation_finished():
		stop()
		return Step.BLOCKED

	var offset := next - position
	offset.y = 0.0
	if not offset.is_zero_approx():
		last_direction = offset.normalized()
	var remaining := offset.length()
	var path := agent.get_current_navigation_path()
	for index in range(agent.get_current_navigation_path_index() + 1, path.size()):
		remaining += path[index - 1].distance_to(path[index])
	if remaining < _best_remaining - PROGRESS_DISTANCE:
		_best_remaining = remaining
		_stall_time = 0.0
	else:
		_stall_time += delta
	if _stall_time >= STALL_TIMEOUT:
		stop()
		return Step.BLOCKED

	var slowdown_distance := maxf(0.45, body.max_speed * 0.13)
	body.set_ai_direction((offset / slowdown_distance).limit_length())
	return Step.MOVING
