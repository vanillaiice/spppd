class_name Car
extends CharacterBody3D
## Arcade car. The models look along +Z and their left is +X, so everything here does too.

const MAX_SPEED := 38.0
const MAX_REVERSE := 10.0
const ACCEL := 15.0
const BRAKE := 32.0
const COAST := 4.0
const CORNERING := 21.0 # sideways m/s² the tyres can take; this is what eases the steering off
const MAX_STEER := 0.55
const GRIP := 9.0
const SLIDE_GRIP := 1.3
const POWER_BRAKE := 0.4 # how much of the brake is left with the gas held too
const POWER_GRIP := 4.0
const BURNOUT_SPIN := 22.0 # m/s the rear tyres turn faster than the car moves
const BURNOUT_TURN := 1.3 # rad/s at full steering

const PAINTS: Array[Color] = [
	Color("e8392f"), Color("ff8a1f"), Color("ffd02e"), Color("37b85a"),
	Color("1fb5c9"), Color("2f6bea"), Color("f0689e"), Color("f4f4ee"),
]

const DOOR_ANGLE := 60.0
const LID_ANGLE := 55.0
# The other cars' wings stand on the body, and stay when the boot or tailgate opens
const WING_ON_LID: Array[String] = ["4wd_monster", "boxer", "kaiju", "hot_hatch", "tartan", "zapper"]
const SHUT_ABOVE := 3.0 # m/s; the doors shut by themselves when driving off
const LAMP_GLOW := 6.0 # bright enough for the glow in main.tscn to catch
const TAIL_GLOW := 1.6 # the tail lamps without the brakes on

var drivable := true
var lights_on := false
var open := false # doors, bonnet and boot

var _model: Node3D
var _lean: Node3D
var _pivots: Array[Node3D] = [] # front wheels only
var _wheels: Array[Node3D] = []
var _radii: Array[float] = []
var _wheelbase := 2.6
var _steer := 0.0
var _grip := GRIP
var _spin := 0.0
var _smoke: Array[CPUParticles3D] = []
var _lamps := {} # MeshInstance3D -> [its own lamp materials, its glow now]
var _popups: Array[Node3D] = []
var _panels := {} # Node3D -> its rotation when fully open
var _flames: Array[Node3D] = []
var _up := 0.0 # pop-ups, 0 to 1
var _ajar := 0.0 # panels, 0 to 1
var _signal := 0.0 # how long the wheels have been turned one way; + is left
var _clock := 0.0
var _pops := 0.0 # seconds of flames left
@onready var _shape: CollisionShape3D = $Shape


func _ready() -> void:
	for i in 2:
		_smoke.append(_make_smoke())


## Swaps the model. Position, direction and speed belong to this body, so they stay.
func set_model(scene: PackedScene) -> void:
	if _model:
		_model.queue_free()
	_model = scene.instantiate()
	add_child(_model)
	_pivots.clear()
	_wheels.clear()
	_radii.clear()

	# All but the wheels leans with the body
	var parts := _model.find_child("body", true, false).get_parent().get_children()
	_lean = Node3D.new()
	_model.add_child(_lean)
	for part in parts:
		if not part.name.begins_with("wheel"):
			part.reparent(_lean)

	for wheel_name: String in ["wheel_front_left", "wheel_front_right", "wheel_rear_left", "wheel_rear_right"]:
		var wheel: Node3D = _model.find_child(wheel_name, true, false)
		_wheels.append(wheel)
		_radii.append(wheel.position.y)
		if wheel_name.contains("front"):
			var pivot := Node3D.new()
			_model.add_child(pivot)
			pivot.position = wheel.position
			wheel.reparent(pivot)
			_pivots.append(pivot)
	_wheelbase = _pivots[0].position.z - _wheels[2].position.z

	for i in 2:
		_smoke[i].position = Vector3(_wheels[i + 2].position.x, 0.15, _wheels[i + 2].position.z - 0.2)

	# The box is as wide, long and tall as the car, but reaches down to the ground.
	var box := _box_of(_lean)
	var shape := BoxShape3D.new()
	shape.size = Vector3(box.size.x, box.end.y, box.size.z)
	_shape.shape = shape
	_shape.position = Vector3(box.get_center().x, box.end.y / 2.0, box.get_center().z)
	_find_parts()
	_model.reset_physics_interpolation()


## The parts that light up, open or spit fire, by their names.
func _find_parts() -> void:
	_lamps.clear()
	_popups.clear()
	_panels.clear()
	_flames.clear()
	var lid: Node3D
	for part: Node3D in _lean.find_children("*", "Node3D", true, false):
		var part_name := String(part.name)
		if part_name.begins_with("popup"):
			_popups.append(part)
		elif part_name.begins_with("door"): # hinged at the front
			_panels[part] = Vector3(0, deg_to_rad(DOOR_ANGLE) * (-1.0 if part_name.ends_with("_left") else 1.0), 0)
		elif part_name == "bonnet": # at the back
			_panels[part] = Vector3(deg_to_rad(-LID_ANGLE), 0, 0)
		elif part_name in ["boot", "tailgate"]:
			lid = part
			_panels[part] = _lid_open(part)
		elif part_name.begins_with("exhaust_tip"):
			_flames.append(_make_flame(part))
		elif part is MeshInstance3D and _is_lamp(part_name):
			_lamps[part] = [_lamp_materials(part), 0.0]
	# What's mounted on a panel goes with it
	for side: String in ["_left", "_right"]:
		var door := _part("door" + side) if _part("door" + side) else _part("door_front" + side)
		if door and _part("mirror" + side):
			_part("mirror" + side).reparent(door)
	if lid:
		var riders := ["spare", "brake_light"]
		if _model.scene_file_path.get_file().get_basename() in WING_ON_LID:
			riders.append("wing")
		for rider: String in riders:
			if _part(rider):
				_part(rider).reparent(lid)


func _part(part_name: String) -> Node3D:
	return _lean.find_child(part_name, true, false)


func _box_of(part: Node3D) -> AABB:
	var box := AABB()
	var meshes := part.find_children("*", "MeshInstance3D", true, false)
	if part is MeshInstance3D:
		meshes.append(part)
	for mesh: MeshInstance3D in meshes:
		var mine := global_transform.affine_inverse() * mesh.global_transform * mesh.get_aabb()
		box = box.merge(mine) if box.has_volume() else mine
	return box


## Most lids are hinged at their front edge and swing up; an off-roader's tailgate stands
## upright and is hinged at one side.
func _lid_open(lid: MeshInstance3D) -> Vector3:
	var box := lid.get_aabb()
	if absf(box.get_center().x) > box.size.x * 0.3:
		return Vector3(0, deg_to_rad(90.0) * signf(box.get_center().x), 0)
	return Vector3(deg_to_rad(LID_ANGLE), 0, 0)


func _is_lamp(part_name: String) -> bool:
	for lamp: String in ["headlight", "tail_light", "brake_light", "turn_", "reverse", "fog", "marker", "lights_"]:
		if part_name.begins_with(lamp):
			return true
	return false


## Copies of the lamp's materials, so that only this lamp of this car lights up.
func _lamp_materials(lamp: MeshInstance3D) -> Array[StandardMaterial3D]:
	var materials: Array[StandardMaterial3D] = []
	for i in lamp.mesh.get_surface_count():
		var material := lamp.mesh.surface_get_material(i)
		if material.resource_name in ["lens", "red", "amber"]:
			var copy: StandardMaterial3D = material.duplicate()
			copy.emission = copy.albedo_color
			lamp.set_surface_override_material(i, copy)
			materials.append(copy)
	return materials


func set_paint(color: Color) -> void:
	for mesh: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		for i in mesh.mesh.get_surface_count():
			var material := mesh.mesh.surface_get_material(i)
			if material.resource_name == "paint":
				var copy: StandardMaterial3D = material.duplicate()
				copy.albedo_color = color
				mesh.set_surface_override_material(i, copy)


func place(where: Transform3D, new_velocity := Vector3.ZERO) -> void:
	global_transform = where
	velocity = new_velocity
	_steer = 0.0
	_spin = 0.0
	reset_physics_interpolation()


func forward_speed() -> float:
	return velocity.dot(global_basis.z)


func _physics_process(delta: float) -> void:
	if not drivable:
		_animate(0.0, 0.0, 0.0, delta)
		_show_parts(0.0, 0.0, false, delta)
		_set_smoke(false)
		return

	var gas := Input.get_action_strength("gas")
	var brake := Input.get_action_strength("brake")
	var handbrake := Input.is_action_pressed("handbrake")
	var before := forward_speed()
	var speed := before
	# Gas and brake together: a burnout when standing, gentler braking when moving
	var both := gas > 0.1 and brake > 0.1 and speed > -0.5
	var burnout := both and speed < 1.5 and not handbrake

	# Gas and brake
	if both:
		speed = move_toward(speed, 0.0, BRAKE * POWER_BRAKE * brake * delta)
	elif gas > 0.0:
		if speed < 0.0:
			speed = move_toward(speed, 0.0, BRAKE * gas * delta)
		else:
			speed += ACCEL * gas * (1.0 - speed / MAX_SPEED) * delta
	if brake > 0.0 and not both:
		if speed > 0.5:
			speed = move_toward(speed, 0.0, BRAKE * brake * delta)
		else:
			speed = move_toward(speed, -MAX_REVERSE, ACCEL * 0.6 * brake * delta)
	if gas == 0.0 and brake == 0.0:
		speed = move_toward(speed, 0.0, COAST * delta)
	if handbrake:
		speed = move_toward(speed, 0.0, 9.0 * delta)

	# Steering: the faster, the smaller the angle
	var limit := minf(MAX_STEER, atan(CORNERING * _wheelbase / maxf(speed * speed, 1.0)))
	var wanted := Input.get_axis("right", "left") * limit
	_steer = lerpf(_steer, wanted, 1.0 - exp(-9.0 * delta))
	var turn := speed * tan(_steer) / _wheelbase
	if handbrake:
		turn *= 1.7
	if burnout:
		turn = _steer / MAX_STEER * BURNOUT_TURN
	_spin = move_toward(_spin, BURNOUT_SPIN if burnout else 0.0, (60.0 if burnout else 25.0) * delta)

	# Turn the car, then let the tyres pull the old sideways motion straight again.
	# With the handbrake they barely do, so the tail slides.
	_grip = SLIDE_GRIP if handbrake else move_toward(_grip, GRIP, 9.0 * delta)
	if both:
		_grip = minf(_grip, POWER_GRIP)
	var fall := velocity.y
	var sideways := velocity.dot(global_basis.x)
	velocity = global_basis.z * speed + global_basis.x * sideways
	rotate_y(turn * delta)
	sideways = velocity.dot(global_basis.x) * exp(-_grip * delta)
	velocity = global_basis.z * velocity.dot(global_basis.z) + global_basis.x * sideways
	if burnout: # the front wheels hold, so the car swings around them
		velocity = global_basis.z * speed - global_basis.x * turn * _pivots[0].position.z
	velocity.y = fall - 25.0 * delta
	move_and_slide()

	_animate(speed, turn * speed, (speed - before) / delta, delta)
	if absf(speed) > SHUT_ABOVE:
		open = false
	if Input.is_action_just_released("gas") and speed > MAX_SPEED * 0.4:
		_pops = 0.45
	var braking := brake > 0.0 and speed > 0.5 or handbrake
	_show_parts(speed, Input.get_axis("right", "left"), braking, delta)
	_set_smoke(is_on_floor() and (_spin > 4.0 or absf(velocity.dot(global_basis.x)) > 4.0))


func _animate(speed: float, cornering: float, accel: float, delta: float) -> void:
	for i in _wheels.size():
		var surface := speed + (_spin if i >= 2 else 0.0) # rear wheels spin in a burnout
		_wheels[i].rotate_object_local(Vector3.RIGHT, surface / _radii[i] * delta)
	for pivot in _pivots:
		pivot.rotation.y = _steer
	# +X rotation puts the nose down, +Z rotation lifts the left side
	var lean := Vector3(clampf(-accel * 0.0016, -0.03, 0.045), 0.0, clampf(cornering * 0.0028, -0.07, 0.07))
	_lean.rotation = _lean.rotation.lerp(lean, 1.0 - exp(-7.0 * delta))


## Lamps, pop-ups, panels and exhaust flames.
func _show_parts(speed: float, steer: float, braking: bool, delta: float) -> void:
	_clock += delta
	_up = move_toward(_up, 1.0 if lights_on else 0.0, delta * 2.5)
	for popup in _popups:
		var extras: Dictionary = popup.get_meta("extras", {})
		popup.rotation.x = -deg_to_rad(extras.get("opens", 28.0)) * _up
	_ajar = move_toward(_ajar, 1.0 if open else 0.0, delta * 1.8)
	for panel: Node3D in _panels:
		panel.rotation = _panels[panel] * smoothstep(0.0, 1.0, _ajar)

	# Signal once the wheel has been held over for a moment, at a speed one would turn off at
	_signal = move_toward(_signal, signf(steer) * 0.5 if absf(steer) > 0.6 and absf(speed) < 18.0 else 0.0, delta)
	var blink := fmod(_clock, 0.7) < 0.4
	for lamp: MeshInstance3D in _lamps:
		var lamp_name := String(lamp.name)
		var glow := 0.0
		if lamp_name.begins_with("turn"):
			var side := 1.0 if lamp_name.ends_with("_left") else -1.0
			glow = LAMP_GLOW if blink and _signal * side > 0.25 else 0.0
		elif lamp_name.begins_with("reverse"):
			glow = LAMP_GLOW if speed < -0.3 else 0.0
		elif lamp_name.begins_with("brake"):
			glow = LAMP_GLOW if braking else 0.0
		elif lamp_name.begins_with("tail"):
			glow = LAMP_GLOW if braking else TAIL_GLOW if lights_on else 0.0
		elif lights_on:
			glow = LAMP_GLOW
		if glow != _lamps[lamp][1]:
			_lamps[lamp][1] = glow
			for material: StandardMaterial3D in _lamps[lamp][0]:
				material.emission_enabled = glow > 0.0
				material.emission_energy_multiplier = glow

	_pops = maxf(_pops - delta, 0.0)
	for flame in _flames:
		flame.visible = _pops > 0.0 and fmod(_pops, 0.15) > 0.07
		if flame.visible:
			flame.scale = Vector3(1, 1, randf_range(0.6, 1.2))


## A low-poly tongue of fire out of a tailpipe: the tip's +Z is the way it goes.
func _make_flame(tip: Node3D) -> Node3D:
	var extras: Dictionary = tip.get_meta("extras", {})
	var radius: float = extras.get("radius", 0.04)
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = radius * 1.6
	cone.height = 0.5
	cone.radial_segments = 8
	cone.rings = 0
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(5.0, 2.2, 0.4) # over 1, so it glows
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cone.material = material
	var flame := Node3D.new()
	var holder := MeshInstance3D.new()
	holder.mesh = cone
	holder.rotation.x = PI / 2.0 # a cylinder stands along Y
	holder.position.z = cone.height / 2.0
	holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flame.add_child(holder)
	flame.visible = false
	tip.add_child(flame)
	return flame


func _set_smoke(on: bool) -> void:
	for smoke in _smoke:
		smoke.emitting = on


## Low-poly puffs that stay behind in the world, grow and fade.
func _make_smoke() -> CPUParticles3D:
	var puff := SphereMesh.new()
	puff.radius = 0.5
	puff.height = 1.0
	puff.radial_segments = 8
	puff.rings = 4
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX # cheaper where puffs overlap
	material.disable_receive_shadows = true
	puff.material = material

	var smoke := CPUParticles3D.new()
	smoke.mesh = puff
	smoke.emitting = false
	smoke.amount = 18
	smoke.lifetime = 1.1
	smoke.local_coords = false
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	smoke.direction = Vector3(0, 0.6, -1)
	smoke.spread = 25.0
	smoke.gravity = Vector3(0, 1.2, 0)
	smoke.initial_velocity_min = 1.0
	smoke.initial_velocity_max = 2.5
	smoke.scale_amount_min = 0.8
	smoke.scale_amount_max = 1.2
	smoke.scale_amount_curve = Curve.new()
	smoke.scale_amount_curve.add_point(Vector2(0, 0.25))
	smoke.scale_amount_curve.add_point(Vector2(1, 1))
	smoke.color_ramp = Gradient.new()
	smoke.color_ramp.set_color(0, Color(1, 1, 1, 0.6))
	smoke.color_ramp.set_color(1, Color(1, 1, 1, 0))
	add_child(smoke)
	return smoke
