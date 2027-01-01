extends Node3D
## Sets the SPPPD props and plants out on a plain grass platform with a loop road.
## x is east, z is south. Track north-west, harbour north-east, lake south-west, coast south-east.

const START := Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(-38, 0, -78))
const SHOWROOM := Vector2(-28, 2)
const ROAD_HALF := 5.5

# Collision layers: SOLID also stops the camera, LOW only stops cars.
const SOLID := 1
const LOW := 2
const CONES := 4
const CAR := 8

const CONTAINER_HEIGHT := 2.73

const TINTS: Array[Color] = [
	Color("e8483f"), Color("2f7fd6"), Color("f5b82e"), Color("35a86b"), Color("f07f2e"), Color("eef0ee"),
]

var turntable: Node3D

var _rng := RandomNumberGenerator.new()
var _road: PackedVector2Array # centre line, closed
var _platform: PackedVector2Array
var _lake: PackedVector2Array
var _keep_out: Array = [] # [Transform2D into the prop's own space, Rect2 there]
var _plants := {} # "name/quarter" -> Array[Transform3D]
var _cones: Array[RigidBody3D] = []
var _cone_homes: Array[Transform3D] = []


func _ready() -> void:
	_rng.seed = 2026
	_road = _rounded([Vector3(-78, -78, 28), Vector3(78, -78, 28), Vector3(78, 78, 30),
			Vector3(25, 78, 25), Vector3(-15, 45, 25), Vector3(-78, 45, 25)])
	_platform = _rounded([Vector3(-125, -125, 34), Vector3(125, -125, 34),
			Vector3(125, 125, 34), Vector3(-125, 125, 34)])
	_lake = _oval(Vector2(-58, 90), Vector2(36, 22))
	_build_ground()
	_build_track()
	_build_harbour()
	_build_lake()
	_build_coast()
	_build_roof_props()
	turntable = Node3D.new()
	add_child(turntable)
	turntable.position = Vector3(SHOWROOM.x, 0, SHOWROOM.y)
	_keep_clear(Rect2(SHOWROOM - Vector2(11, 11), Vector2(22, 22)))
	_scatter()
	_flush_plants()


func reset_cones() -> void:
	for i in _cones.size():
		_cones[i].linear_velocity = Vector3.ZERO
		_cones[i].angular_velocity = Vector3.ZERO
		_cones[i].global_transform = _cone_homes[i]
		_cones[i].reset_physics_interpolation()


#region The four corners

func _build_track() -> void:
	_keep_clear(Rect2(-60, -92, 70, 9))
	_prop("stand-low", Vector2(-25, -97), 0, SOLID)

	# Three gantry pieces end to end over the road, resting on containers
	for z: float in [-86, -70]:
		for level in 2:
			_prop("container", Vector2(-26, z), 0, SOLID, level * CONTAINER_HEIGHT, TINTS[level])
	for i in 3:
		_prop("gantry", Vector2(-26, -84 + i * 6), 0, 0, CONTAINER_HEIGHT * 2)
	_prop("lights", Vector2(-26.3, -78), -90, 0, CONTAINER_HEIGHT * 2 - 1.24)

	# Tyre walls outside the bend
	for i in 6:
		var angle := deg_to_rad(192 + i * 13.2)
		_prop("tyres-low", Vector2(-50, -50) + Vector2.from_angle(angle) * 38.5, 90 - rad_to_deg(angle), LOW)

	# Paddock with cones to knock over
	_keep_clear(Rect2(-58, -62, 56, 20))
	_prop("tent_red", Vector2(-54, -46), 90, LOW)
	_prop("tent_blue", Vector2(-54, -56), 90, LOW)
	for i in 7:
		_cone(Vector2(-42 + i * 5.5, -52 + (1.2 if i % 2 else -1.2)))
	for i in 10: # a triangle, like skittles
		var row := int((sqrt(8.0 * i + 1.0) - 1.0) / 2.0)
		var place := i - row * (row + 1) / 2.0 - row / 2.0
		_cone(Vector2(10 + row * 1.5, -67 + place * 1.5))
	_keep_clear(Rect2(-4, -72, 34, 10))


func _build_harbour() -> void:
	_keep_clear(Rect2(86, -88, 34, 82))
	for i in 7:
		_prop("bollard", Vector2(120.5, -82 + i * 11.5), 0, LOW)

	_prop("shed", Vector2(97, -103), 0, SOLID)
	_prop("tank", Vector2(112, -85), 0, SOLID)
	_prop("tank", Vector2(101, -85), 0, SOLID)
	# The crane stands on four legs, so you can drive under it
	_prop("crane", Vector2(104, -58), 90)
	for x: float in [108.8, 115.5]:
		for z: float in [-62.9, -53.1]:
			_collide(Vector3(x, 4, z), Vector3(1.5, 8, 1.6), SOLID)

	var stacks := [
		Vector3(95, -28, 3), Vector3(98.2, -28, 2), Vector3(101.4, -28, 3), Vector3(112, -28, 2), Vector3(115.2, -28, 1),
		Vector3(95, -14.5, 2), Vector3(98.2, -14.5, 1), Vector3(112, -14.5, 3), Vector3(115.2, -14.5, 2), Vector3(90, -57, 1),
	]
	var color := 0
	for stack: Vector3 in stacks:
		for level in int(stack.z):
			_prop("container", Vector2(stack.x, stack.y), 90 if color % 3 else -90, SOLID, level * CONTAINER_HEIGHT, TINTS[color % 6])
			color += 1
	for i in 3:
		for level in 2 - i % 2:
			_prop("container", Vector2(55, -57 + i * 3.4), 0, SOLID, level * CONTAINER_HEIGHT, TINTS[(color + i * 2 + level) % 6])


func _build_lake() -> void:
	_prop("jetty", Vector2(-52, 73))
	_prop("lodge", Vector2(-106, 76), 90, SOLID)
	_prop("hut", Vector2(-8, 101), -90, SOLID)
	for spot: Vector3 in [Vector3(-97, 66, 20), Vector3(-90, 63, -35), Vector3(-15, 90, 80), Vector3(-34, 62, 10)]:
		_prop("table", Vector2(spot.x, spot.y), spot.z, LOW)
	_prop("tent_blue", Vector2(-9, 80), -120, LOW)
	_prop("tent_red", Vector2(-20, 68), -150, LOW)
	for spot: Vector3 in [Vector3(-72, 78, 0), Vector3(-79, 84, 70), Vector3(-67, 81, 140), Vector3(-39, 103, 30), Vector3(-45, 106, 200), Vector3(-33, 85, 100)]:
		_prop("lilies", Vector2(spot.x, spot.y), spot.z)
	_prop("buoy", Vector2(-58, 92), 0, 0, -0.15, TINTS[0])
	_prop("buoy", Vector2(-46, 95), 0, 0, -0.15, TINTS[2])
	for spot: Vector2 in [Vector2(-112, 58), Vector2(-117, 66), Vector2(-113, 92), Vector2(-108, 99), Vector2(-101, 108),
			Vector2(-92, 114), Vector2(-80, 118), Vector2(-62, 118), Vector2(-46, 119), Vector2(-30, 116), Vector2(-18, 116), Vector2(-3, 114)]:
		_plant("conifer", spot, _rng.randf_range(0.85, 1.3))


func _build_coast() -> void:
	_prop("villa", Vector2(97, 97), -135, SOLID)
	_prop("fountain", Vector2(82.5, 82.5), 0, LOW)
	for side: float in [-1, 1]:
		for i in 3: # cypresses either side of the villa
			_plant("cypress", Vector2(97, 97) + Vector2(1, -1) * side * (12.5 + i * 0.4) + Vector2(1, 1) * (i * 3.2 - 6.0))
		for i in 3:
			_plant("oleander", Vector2(82.5, 82.5) + Vector2(1, -1) * side * (6.5 + i * 2.4) + Vector2(1, 1) * 1.5)

	# Loungers and parasols in a row, with palms behind
	var colors: Array[String] = ["red", "blue", "orange", "pink"]
	for i in 8:
		var z := 6 + i * 8.5
		_prop("lounger", Vector2(114.5, z), 90, LOW, 0, TINTS[i % 5])
		_prop("lounger", Vector2(114.5, z + 3.4), 90, LOW, 0, TINTS[(i + 2) % 5])
		_prop("parasol_" + colors[i % 4], Vector2(113.6, z + 1.7), 0, 0)
		_collide(Vector3(113.6, 1.2, z + 1.7), Vector3(0.4, 2.4, 0.4), LOW)
	for i in 9:
		_plant("palm", Vector2(103 + _rng.randf_range(-2, 2), 4 + i * 8.6), _rng.randf_range(0.95, 1.35))
	for spot: Vector3 in [Vector3(119, 0, 0), Vector3(120, 78, 130), Vector3(117, 85, 20), Vector3(113, 111, 300), Vector3(70, 118, 40), Vector3(48, 119, 90)]:
		_prop("searock", Vector2(spot.x, spot.y), spot.z, LOW)


## The roof props, on top of pairs of containers.
func _build_roof_props() -> void:
	var tops := [["roof_ac", "roof_vents"], ["roof_fans", "roof_glass"], ["roof_solar", "roof_tank"], ["roof_hut", "roof_solar"]]
	for i in tops.size():
		var spot := Vector2(52, -30 + i * 17)
		for level in 1 + i % 2:
			for side: float in [-1.32, 1.32]:
				_prop("container", spot + Vector2(0, side), 0, SOLID, level * CONTAINER_HEIGHT, TINTS[(i * 2 + level + int(side > 0)) % 6])
		for j in 2:
			_prop(tops[i][j], spot + Vector2(-3 + j * 6, 0), 0, 0, (1 + i % 2) * CONTAINER_HEIGHT)


## Trees, bushes and rocks wherever there is room.
func _scatter() -> void:
	var kinds := {
		"track": {"tree1": 4, "tree2": 3, "tree3": 4, "shrub": 5, "gorse": 4, "rock": 2},
		"harbour": {"tree2": 3, "tree3": 2, "shrub": 5, "rock": 2},
		"lake": {"conifer": 7, "pine": 2, "heather": 6, "shrub": 2, "rock": 3},
		"coast": {"palm": 3, "pine": 3, "cypress": 2, "oleander": 5, "gorse": 2, "rock": 2},
	}
	var room := {"tree1": 3.6, "tree2": 3.6, "tree3": 3.6, "pine": 3.8, "conifer": 3.0, "palm": 2.6, "cypress": 1.2}
	for i in 900:
		var spot := Vector2(_rng.randf_range(-118, 118), _rng.randf_range(-118, 118))
		var bag: Dictionary = kinds["track" if spot.y < 0 else "lake"] if spot.x < 0 else kinds["harbour" if spot.y < 0 else "coast"]
		var pick := _rng.rand_weighted(PackedFloat32Array(bag.values()))
		var kind: String = bag.keys()[pick]
		var radius: float = room.get(kind, 1.4)
		if _is_free(spot, radius):
			_plant(kind, spot, _rng.randf_range(0.8, 1.2))


func _is_free(spot: Vector2, radius: float) -> bool:
	if _distance_to(_road, spot) < ROAD_HALF + 1.5 + radius * 1.3:
		return false
	if _distance_to(_platform, spot) < 2.0 + radius or not Geometry2D.is_point_in_polygon(spot, _platform):
		return false
	if _distance_to(_lake, spot) < 2.0 + radius or Geometry2D.is_point_in_polygon(spot, _lake):
		return false
	for area: Array in _keep_out:
		if (area[1] as Rect2).grow(radius).has_point(area[0] * spot):
			return false
	return true

#endregion
#region Ground and road

func _build_ground() -> void:
	var ground := _mesh_node(self)
	_fill(ground, _platform, -0.01, Color("78bd52"))
	_fill(ground, _lake, 0.0, Color("3aa5d8"))
	_strip(ground, _road, -ROAD_HALF, ROAD_HALF, 0.0, 0.0, Color("59606e"))
	_strip(ground, _platform, 0.0, 1.0, -0.01, -4.0, Color("a9835a")) # the platform's edge
	ground.mesh = ground.get_meta("tool").commit()

	_collide(Vector3(0, -1, 0), Vector3(400, 2, 400), LOW)
	# Unseen walls keep the cars on the platform and out of the lake
	_wall(Geometry2D.offset_polygon(_platform, -0.5)[0])
	_wall(_lake)


## A band along a closed line, between two distances outwards from it.
func _strip(node: MeshInstance3D, line: PackedVector2Array, from: float, to: float, y_from: float, y_to: float, color: Color) -> void:
	for i in line.size():
		var j := (i + 1) % line.size()
		var a := _outward(line, i)
		var b := _outward(line, j)
		_quad(node, _at(line[i] + a * from, y_from), _at(line[i] + a * to, y_to), _at(line[j] + b * to, y_to), _at(line[j] + b * from, y_from), color)


## Keeps scattered plants out of an area.
func _keep_clear(area: Rect2) -> void:
	_keep_out.append([Transform2D.IDENTITY, area])


func _wall(line: PackedVector2Array) -> void:
	var faces := PackedVector3Array()
	for i in line.size():
		var a := line[i]
		var b := line[(i + 1) % line.size()]
		faces.append_array([_at(a, -1), _at(b, -1), _at(b, 5), _at(a, -1), _at(b, 5), _at(a, 5)])
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	_static_body(shape, Transform3D.IDENTITY, LOW)

#endregion
#region Placing things

## Puts a prop down. `layer` 0 means no collision; otherwise it gets a box as big as itself.
func _prop(prop_name: String, spot: Vector2, degrees := 0.0, layer := 0, y := 0.0, tint := Color.TRANSPARENT) -> void:
	var node: Node3D = load("res://models/props/%s.glb" % prop_name).instantiate()
	node.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(degrees)), Vector3(spot.x, y, spot.y))
	add_child(node)
	var mesh: MeshInstance3D = node if node is MeshInstance3D else node.find_children("*", "MeshInstance3D", true, false)[0]
	if tint.a > 0.0:
		for i in mesh.mesh.get_surface_count():
			var material := mesh.mesh.surface_get_material(i)
			if material.resource_name == "tint":
				var copy: StandardMaterial3D = material.duplicate()
				copy.albedo_color = tint
				mesh.set_surface_override_material(i, copy)
	var box := mesh.get_aabb()
	var flat := Transform2D(-deg_to_rad(degrees), spot)
	_keep_out.append([flat.affine_inverse(), Rect2(box.position.x, box.position.z, box.size.x, box.size.z)])
	if layer:
		var shape := BoxShape3D.new()
		shape.size = box.size
		_static_body(shape, node.transform * Transform3D(Basis.IDENTITY, box.get_center()), layer)


func _cone(spot: Vector2) -> void:
	var body := RigidBody3D.new()
	body.mass = 4.0
	body.collision_layer = CONES
	body.collision_mask = SOLID | LOW | CONES | CAR # the car itself ignores cones, so they never stop it
	body.position = Vector3(spot.x, 0.0, spot.y)
	body.add_child(load("res://models/props/cone.glb").instantiate())
	for part: Array in [[Vector3(1.2, 0.16, 1.2), 0.08], [Vector3(0.5, 0.95, 0.5), 0.62]]:
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.shape.size = part[0]
		shape.position.y = part[1]
		body.add_child(shape)
	add_child(body)
	_cones.append(body)
	_cone_homes.append(body.global_transform)
	_keep_out.append([Transform2D(0, spot).affine_inverse(), Rect2(-2, -2, 4, 4)])


## Remembers a plant; they are all drawn together at the end.
func _plant(kind: String, spot: Vector2, size := 1.0) -> void:
	var turn := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * size)
	# One group per quarter of the map, so the ones behind the camera can be skipped
	var key := "%s/%d%d" % [kind, int(spot.x > 0), int(spot.y > 0)]
	if not _plants.has(key):
		_plants[key] = []
	_plants[key].append(Transform3D(turn, Vector3(spot.x, 0, spot.y)))
	_keep_out.append([Transform2D(0, spot).affine_inverse(), Rect2(-1.5, -1.5, 3, 3)])
	if kind in ["tree1", "tree2", "tree3", "pine", "conifer", "palm", "cypress"]:
		_collide(Vector3(spot.x, 1.5, spot.y), Vector3(0.7, 3, 0.7), LOW)


func _flush_plants() -> void:
	for key: String in _plants:
		var path := "res://models/plants/%s-low.glb" % key.get_slice("/", 0)
		if not ResourceLoader.exists(path): # the lightest plants have no copy
			path = path.replace("-low", "")
		var source: Node = load(path).instantiate()
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.mesh = (source.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
		multi.instance_count = _plants[key].size()
		for i in multi.instance_count:
			multi.set_instance_transform(i, _plants[key][i])
		source.free()
		var node := MultiMeshInstance3D.new()
		node.multimesh = multi
		add_child(node)


func _collide(centre: Vector3, size: Vector3, layer: int) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	_static_body(shape, Transform3D(Basis.IDENTITY, centre), layer)


func _static_body(shape: Shape3D, where: Transform3D, layer: int) -> void:
	var body := StaticBody3D.new()
	var node := CollisionShape3D.new()
	node.shape = shape
	body.add_child(node)
	body.collision_layer = layer
	body.collision_mask = 0
	body.transform = where
	add_child(body)

#endregion
#region Shapes

## A mesh to fill with _quad and _fill; commit its "tool" when done.
func _mesh_node(parent: Node) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	node.set_meta("tool", tool)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.material_override = StandardMaterial3D.new()
	node.material_override.roughness = 1.0
	node.material_override.vertex_color_use_as_albedo = true
	node.material_override.vertex_color_is_srgb = true
	parent.add_child(node)
	return node


func _quad(node: MeshInstance3D, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	_triangle(node, a, b, c, color)
	_triangle(node, a, c, d, color)


## Always faces up, whichever way round the corners come.
func _triangle(node: MeshInstance3D, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	var normal := (c - a).cross(b - a).normalized()
	var points := PackedVector3Array([a, b, c]) if normal.y > 0.0 else PackedVector3Array([a, c, b])
	var tool: SurfaceTool = node.get_meta("tool")
	for point in points:
		tool.set_color(color)
		tool.set_normal(normal if normal.y > 0.0 else -normal)
		tool.add_vertex(point)


func _fill(node: MeshInstance3D, shape: PackedVector2Array, y: float, color: Color) -> void:
	var order := Geometry2D.triangulate_polygon(shape)
	for i in range(0, order.size(), 3):
		_triangle(node, _at(shape[order[i]], y), _at(shape[order[i + 1]], y), _at(shape[order[i + 2]], y), color)


func _at(point: Vector2, y: float) -> Vector3:
	return Vector3(point.x, y, point.y)


func _oval(centre: Vector2, radii: Vector2) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in 64:
		points.append(centre + Vector2.from_angle(i * TAU / 64.0) * radii)
	return points


## A closed line through corners given as (x, z, radius), with a point about every 2 m.
func _rounded(corners: Array) -> PackedVector2Array:
	var points := PackedVector2Array()
	var n := corners.size()
	for i in n:
		var corner := Vector2(corners[i].x, corners[i].y)
		var before := (Vector2(corners[(i - 1 + n) % n].x, corners[(i - 1 + n) % n].y) - corner).normalized()
		var after := (Vector2(corners[(i + 1) % n].x, corners[(i + 1) % n].y) - corner).normalized()
		var half := absf(before.angle_to(after)) / 2.0
		var radius: float = corners[i].z
		var start := corner + before * radius / tan(half)
		var centre := corner + (before + after).normalized() * radius / sin(half)
		if i > 0:
			_add_straight(points, start)
		var sweep := (start - centre).angle_to(corner + after * radius / tan(half) - centre)
		var steps := ceili(absf(sweep) * radius / 2.0)
		for step in steps + 1:
			points.append(centre + (start - centre).rotated(sweep * step / steps))
	var first := points[0]
	_add_straight(points, first)
	return points


func _add_straight(points: PackedVector2Array, to: Vector2) -> void:
	var from := points[-1]
	var steps := roundi(from.distance_to(to) / 2.0)
	for step in range(1, steps):
		points.append(from.lerp(to, float(step) / steps))


## The outward direction at a point of a closed line that runs clockwise on the map.
func _outward(line: PackedVector2Array, i: int) -> Vector2:
	var along := line[(i + 1) % line.size()] - line[posmod(i - 1, line.size())]
	return Vector2(along.y, -along.x).normalized()


func _distance_to(line: PackedVector2Array, spot: Vector2) -> float:
	var best := INF
	for i in line.size():
		var closest := Geometry2D.get_closest_point_to_segment(spot, line[i], line[(i + 1) % line.size()])
		best = minf(best, spot.distance_squared_to(closest))
	return sqrt(best)

#endregion
