class_name ChaseCamera
extends Camera3D
## Follows the car while driving, orbits it in the showroom.

const SOLID := 1 # collision layer of the things the camera must not enter

var car: Car
var showroom := false

var _yaw := 0.0
var _orbit := Vector2(0.6, 0.22) # yaw, pitch
var _zoom := 6.5
var _reach := 1.0 # how much of the arm is free, 0 to 1
var _ball := SphereShape3D.new()


func _ready() -> void:
	_ball.radius = 0.4


## Jumps straight behind the car, for after a teleport.
func snap() -> void:
	_yaw = car.global_rotation.y
	_reach = 1.0
	_physics_process(0.0)
	reset_physics_interpolation()


func _unhandled_input(event: InputEvent) -> void:
	if not showroom:
		return
	if event is InputEventMouseMotion:
		_turn_orbit(event.relative * -0.005)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom = maxf(_zoom - 0.4, 4.5)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom = minf(_zoom + 0.4, 10.0)


func _turn_orbit(by: Vector2) -> void:
	_orbit.x += by.x
	_orbit.y = clampf(_orbit.y - by.y, 0.04, 1.2)


func _physics_process(delta: float) -> void:
	if showroom:
		_turn_orbit(Input.get_vector("look_right", "look_left", "look_down", "look_up") * 2.5 * delta)
		var centre := car.global_position + Vector3.UP * 0.6
		var arm := Vector3(0.0, 0.0, _zoom).rotated(Vector3.RIGHT, -_orbit.y).rotated(Vector3.UP, _orbit.x)
		global_position = centre + arm
		fov = 45.0
		look_at(centre)
		return

	var pace := clampf(absf(car.forward_speed()) / Car.MAX_SPEED, 0.0, 1.0)
	_yaw = lerp_angle(_yaw, car.global_rotation.y, 1.0 - exp(-5.0 * delta))
	var behind := Basis(Vector3.UP, _yaw)
	var head := car.global_position + Vector3.UP * 1.6
	var offset := behind * Vector3(0.0, 1.3, -6.2 - pace)
	# Come in at once when something is in the way, go back out gently
	var free := _free_part(head, offset)
	_reach = free if free < _reach else lerpf(_reach, free, 1.0 - exp(-3.0 * delta))
	global_position = head + offset * _reach
	look_at(car.global_position + behind * Vector3(0.0, 1.1, 3.0))
	fov = lerpf(fov, 62.0 + 14.0 * pace, 1.0 - exp(-4.0 * delta))


func _free_part(from: Vector3, motion: Vector3) -> float:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _ball
	query.transform.origin = from
	query.motion = motion
	query.collision_mask = SOLID
	return get_world_3d().direct_space_state.cast_motion(query)[0]
