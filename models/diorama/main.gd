extends Node3D
## Input, car switching, showroom and the text on screen.

const CARS := "res://models/cars/"
const TURNTABLE_SPEED := 0.35

# Physical keys, so WASD sits in the same place on every keyboard layout.
const KEYS := {
	"gas": [KEY_W, KEY_UP], "brake": [KEY_S, KEY_DOWN],
	"left": [KEY_A, KEY_LEFT], "right": [KEY_D, KEY_RIGHT],
	"handbrake": [KEY_SPACE], "reset": [KEY_R],
	"previous_car": [KEY_Q], "next_car": [KEY_E], "paint": [KEY_C],
	"lights": [KEY_L], "doors": [KEY_O],
	"showroom": [KEY_TAB], "help": [KEY_H], "quit": [KEY_ESCAPE],
}
const BUTTONS := {
	"handbrake": JOY_BUTTON_A, "reset": JOY_BUTTON_B,
	"previous_car": JOY_BUTTON_LEFT_SHOULDER, "next_car": JOY_BUTTON_RIGHT_SHOULDER,
	"paint": JOY_BUTTON_X, "showroom": JOY_BUTTON_Y, "help": JOY_BUTTON_BACK,
	"lights": JOY_BUTTON_DPAD_UP, "doors": JOY_BUTTON_DPAD_DOWN,
}
const AXES := {
	"gas": [JOY_AXIS_TRIGGER_RIGHT, 1.0], "brake": [JOY_AXIS_TRIGGER_LEFT, 1.0],
	"left": [JOY_AXIS_LEFT_X, -1.0], "right": [JOY_AXIS_LEFT_X, 1.0],
	"look_left": [JOY_AXIS_RIGHT_X, -1.0], "look_right": [JOY_AXIS_RIGHT_X, 1.0],
	"look_up": [JOY_AXIS_RIGHT_Y, -1.0], "look_down": [JOY_AXIS_RIGHT_Y, 1.0],
}

var car_names: Array[String] = []
var car_index := 0

var _scenes: Array[PackedScene] = []
var _paint_index := {} # car name -> index in Car.PAINTS; cars not in here keep their own colour
var _showroom := false
var _parked: Transform3D # where the car was before the showroom
var _parked_velocity: Vector3
var _name_tween: Tween

@onready var _car: Car = $Car
@onready var _camera: ChaseCamera = $Camera
@onready var _world: Node3D = $World
@onready var _name_label: Label = $Screen/CarName
@onready var _help: Control = $Screen/Help


func _ready() -> void:
	_set_up_input()
	# ResourceLoader also lists the imported files of an exported build, DirAccess does not
	for file in ResourceLoader.list_directory(CARS):
		if file.ends_with(".glb") and not file.ends_with("-low.glb") and not file.ends_with("-collision.glb"):
			car_names.append(file.get_basename())
	car_names.sort()
	for car_name in car_names:
		_scenes.append(load(CARS + car_name + ".glb"))

	_camera.car = _car
	_show_car(car_names.find("rocket"))
	_reset()


func _set_up_input() -> void:
	for action: String in KEYS.keys() + AXES.keys():
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.2)
	for action: String in KEYS:
		for key: Key in KEYS[action]:
			var event := InputEventKey.new()
			event.physical_keycode = key
			InputMap.action_add_event(action, event)
	for action: String in BUTTONS:
		var event := InputEventJoypadButton.new()
		event.button_index = BUTTONS[action]
		InputMap.action_add_event(action, event)
	for action: String in AXES:
		var event := InputEventJoypadMotion.new()
		event.axis = AXES[action][0]
		event.axis_value = AXES[action][1]
		InputMap.action_add_event(action, event)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo():
		return
	if event.is_action_pressed("next_car"):
		_show_car(car_index + 1)
	elif event.is_action_pressed("previous_car"):
		_show_car(car_index - 1)
	elif event.is_action_pressed("paint"):
		var car_name := car_names[car_index]
		_paint_index[car_name] = (_paint_index.get(car_name, -1) + 1) % Car.PAINTS.size()
		_car.set_paint(Car.PAINTS[_paint_index[car_name]])
	elif event.is_action_pressed("lights"):
		_car.lights_on = not _car.lights_on
	elif event.is_action_pressed("doors"):
		_car.open = not _car.open
	elif event.is_action_pressed("showroom"):
		_toggle_showroom()
	elif event.is_action_pressed("reset") and not _showroom:
		_reset()
	elif event.is_action_pressed("help"):
		_help.visible = not _help.visible
	elif event.is_action_pressed("quit"):
		get_tree().quit()


func _physics_process(delta: float) -> void:
	if _showroom:
		_car.rotate_y(TURNTABLE_SPEED * delta)
		_world.turntable.rotation.y = _car.rotation.y


func _show_car(index: int) -> void:
	car_index = posmod(index, car_names.size())
	var car_name := car_names[car_index]
	_car.set_model(_scenes[car_index])
	if _paint_index.has(car_name):
		_car.set_paint(Car.PAINTS[_paint_index[car_name]])

	_name_label.text = car_name.replace("_", " ").to_upper()
	_name_label.modulate.a = 1.0
	if _name_tween:
		_name_tween.kill()
	_name_tween = create_tween()
	_name_tween.tween_property(_name_label, "modulate:a", 0.0, 0.6).set_delay(1.8)


func _toggle_showroom() -> void:
	_showroom = not _showroom
	_car.drivable = not _showroom
	_camera.showroom = _showroom
	if _showroom:
		_parked = _car.global_transform
		_parked_velocity = _car.velocity
		_car.place(_world.turntable.global_transform)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		_car.place(_parked, _parked_velocity)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_camera.snap()


func _reset() -> void:
	_car.place(_world.START)
	_world.reset_cones()
	_camera.snap()
