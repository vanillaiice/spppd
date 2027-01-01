extends Node3D
## Every car in dist/models/cars on one floor, to look over, write notes on and mark as fine.
## Notes go to reviews/reviews.json, each with a picture of what was on screen. A car
## exported again while this is open shows up by itself.

const VIEWS := {  # key: name, yaw, pitch
	KEY_1: ["front", 0.0, 8.0], KEY_2: ["side", 90.0, 6.0], KEY_3: ["rear", 180.0, 8.0],
	KEY_4: ["top", 0.0, 89.0], KEY_5: ["front 3/4", 40.0, 20.0], KEY_6: ["rear 3/4", 140.0, 20.0],
}
const PAINTS: Array[Color] = [Color.TRANSPARENT, Color(.6, .6, .6), Color(.88, .88, .88), Color(.05, .05, .06),
	Color(.75, .06, .05), Color(.95, .62, .05)]  # the first keeps the file's own
const LAMPS: Array[String] = ["headlight", "tail_light", "brake_light", "turn_", "reverse", "fog", "marker", "lights_"]
const LIGHTS := [["off", []], ["headlights", ["headlight", "tail_light", "marker", "lights_"]], ["brakes", ["tail_light", "brake_light"]],
	["left turn", ["turn_front_left", "turn_rear_left"]], ["right turn", ["turn_front_right", "turn_rear_right"]],
	["fog lights", ["fog"]], ["reverse", ["reverse"]]]
const COLUMNS := 8
const SPACE := Vector2(3.6, 7.0)
const FLOOR_HELP := "Click a car to open it    Drag: turn    Shift+drag: move    Wheel: zoom    C: colour    Esc: close"
const CAR_HELP := "Left/Right: next car    1-6: views    N: note    U: undo note    O: fine    B: before/after    L: low detail    W: wireframe    X: parts    C: colour    Esc: all cars\nH: lights, one after another    P: pop-up headlights    T: the lamps' names"

var dist := ""
var reviews_dir := ""
var cars: Array[String] = []
var shown := {}  # car: {full, low, before: Node3D, bytes: PackedByteArray, spot: Vector3, tag: Label3D}
var reviews := {}
var current := ""  # the car that's open, or none on the floor
var low := false
var before := false
var apart := false
var paint := 0
var lights := 0  # which of LIGHTS
var popped := false
var open := 0.0  # how far the pop-ups are, 0 to 1
var named := false

var pivot := Vector3.ZERO
var yaw := 25.0
var pitch := 40.0
var distance := 45.0
var floor_view := []
var dragged := 0.0
var saving := false

var camera := Camera3D.new()
var title := Label.new()
var notes := Label.new()
var help := Label.new()
var entry := LineEdit.new()
var ui := CanvasLayer.new()


func _ready() -> void:
	var here := ProjectSettings.globalize_path("res://")
	dist = option("--cars", here.path_join("../../dist/models/cars").simplify_path())
	reviews_dir = option("--reviews", here.path_join("reviews"))
	DirAccess.make_dir_recursive_absolute(reviews_dir.path_join("seen"))
	RenderingServer.set_debug_generate_wireframes(true)
	build_room()
	build_ui()
	read_reviews()
	for file in DirAccess.get_files_at(dist):
		if file.ends_with(".glb") and not file.ends_with("-low.glb") and not file.ends_with("-collision.glb"):
			cars.append(file.get_basename())
	cars.sort()
	for i in cars.size():
		title.text = "Loading %d of %d" % [i + 1, cars.size()]
		await get_tree().process_frame
		var rows := ceili(cars.size() / float(COLUMNS))
		shown[cars[i]] = {"spot": Vector3((i % COLUMNS - (COLUMNS - 1) / 2.0) * SPACE.x, 0,
			(floorf(i / float(COLUMNS)) - (rows - 1) / 2.0) * SPACE.y)}
		load_car(cars[i])
	show_floor()
	var timer := Timer.new()
	timer.timeout.connect(look_for_changes)
	add_child(timer)
	timer.start(1.0)
	if "--check" in OS.get_cmdline_user_args():
		check()


func _process(delta: float) -> void:
	show_lamps(delta)


func option(name: String, otherwise: String) -> String:
	var args := OS.get_cmdline_user_args()
	var at := args.find(name)
	return args[at + 1] if at >= 0 and at + 1 < args.size() else otherwise


# The room ---------------------------------------------------------------------

func build_room() -> void:
	var sky_look := ProceduralSkyMaterial.new()
	sky_look.sky_top_color = Color(.55, .58, .62)
	sky_look.sky_horizon_color = Color(.8, .81, .82)
	sky_look.ground_bottom_color = Color(.25, .25, .26)
	sky_look.ground_horizon_color = Color(.6, .6, .6)
	var sky := Sky.new()
	sky.sky_material = sky_look
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(.33, .34, .36)
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_energy = .4
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 35, 0)
	sun.light_energy = .6
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 90
	add_child(sun)
	# Weaker, from behind, so the back of a car isn't black.
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-30, 200, 0)
	fill.light_energy = .3
	fill.light_specular = 0
	add_child(fill)
	# A line every metre, to judge sizes by.
	var shader := Shader.new()
	shader.code = """shader_type spatial;
varying vec3 at;
void vertex() { at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 line = abs(fract(at.xz - 0.5) - 0.5) / fwidth(at.xz);
	ALBEDO = mix(vec3(0.27), vec3(0.2), 1.0 - min(min(line.x, line.y), 1.0));
	ROUGHNESS = 0.95;
}"""
	var look := ShaderMaterial.new()
	look.shader = shader
	var plane := PlaneMesh.new()
	plane.size = Vector2(200, 200)
	var ground := MeshInstance3D.new()
	ground.mesh = plane
	ground.material_override = look
	add_child(ground)
	camera.fov = 30
	camera.near = .1
	camera.far = 300
	add_child(camera)


func build_ui() -> void:
	add_child(ui)
	for label: Label in [title, notes, help]:
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_color_override("font_outline_color", Color(.1, .1, .11))
		label.add_theme_constant_override("outline_size", 6)
		ui.add_child(label)
	title.position = Vector2(24, 16)
	title.add_theme_font_size_override("font_size", 26)
	notes.position = Vector2(24, 104)
	notes.size.x = 420
	notes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notes.add_theme_font_size_override("font_size", 18)
	help.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	help.offset_left = 24
	help.offset_top = -64
	entry.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	entry.offset_left = 24
	entry.offset_right = -24
	entry.offset_top = -118
	entry.offset_bottom = -74
	entry.placeholder_text = "What's wrong with it? Enter saves, Esc cancels. The picture is what's on screen now."
	entry.add_theme_font_size_override("font_size", 20)
	entry.visible = false
	entry.text_submitted.connect(save_note)
	entry.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			entry.accept_event()
			close_entry())
	ui.add_child(entry)


# The cars ---------------------------------------------------------------------

func read_model(bytes: PackedByteArray) -> Node3D:
	if bytes.is_empty():
		return null
	var state := GLTFState.new()
	var document := GLTFDocument.new()
	if document.append_from_buffer(bytes, "", state) != OK:
		return null
	return document.generate_scene(state) as Node3D


func seen_path(car: String) -> String:
	return reviews_dir.path_join("seen").path_join(car + ".glb")


func load_car(car: String) -> bool:
	var it: Dictionary = shown[car]
	var path := dist.path_join(car + ".glb")
	var bytes := FileAccess.get_file_as_bytes(path)
	var full := read_model(bytes)
	if not full:
		return false  # still being written: the next look gets it
	if it.has("bytes") and it.bytes != bytes and not FileAccess.file_exists(seen_path(car)):
		write_bytes(seen_path(car), it.bytes)
	it.bytes = bytes
	it.time = FileAccess.get_modified_time(path)
	var low_path := dist.path_join(car + "-low.glb")
	it.low_time = FileAccess.get_modified_time(low_path) if FileAccess.file_exists(low_path) else 0
	place(it, "full", full)
	place(it, "low", read_model(FileAccess.get_file_as_bytes(low_path)) if it.low_time else null)
	var box := bounds(full)
	it.box = AABB(box.position + it.spot, box.size)
	load_before(car)
	if not it.has("tag"):
		var tag := Label3D.new()
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.pixel_size = .008
		tag.font_size = 48
		tag.outline_size = 14
		tag.position = it.spot + Vector3(0, .25, 3.1)
		tag.no_depth_test = true
		add_child(tag)
		it.tag = tag
	return true


## The version as it was at the last note or OK, when the car has changed since.
func load_before(car: String) -> void:
	var it: Dictionary = shown[car]
	var old := FileAccess.get_file_as_bytes(seen_path(car)) if FileAccess.file_exists(seen_path(car)) else PackedByteArray()
	it.changed = not old.is_empty() and old != it.bytes
	place(it, "before", read_model(old) if it.changed else null)


func place(it: Dictionary, which: String, node: Node3D) -> void:
	if it.get(which):
		it[which].queue_free()
	it[which] = node
	if node:
		node.position = it.spot
		node.visible = false
		add_child(node)
		tint(node)


## Every part but the body, moved outwards from the middle of the car and back.
func pull_apart() -> void:
	for car in cars:
		for which: String in ["full", "low", "before"]:
			if not shown[car][which]:
				continue
			for m in meshes(shown[car][which]):
				if m.get_parent() is MeshInstance3D:
					continue  # a pop-up's lamp goes where its lid does
				if not m.has_meta("home"):
					m.set_meta("home", m.position)
				var home: Vector3 = m.get_meta("home")
				var out := home - Vector3(0, .5, 0)
				m.position = home + out.normalized() * .6 if apart and car == current and m.name != "body" else home


## Which of the car's lamps are on, how far its pop-ups are open, and their names. Every frame.
func show_lamps(delta: float) -> void:
	open = move_toward(open, 1.0 if popped or LIGHTS[lights][0] == "headlights" else 0.0, delta * 2.5)
	var blink := fmod(Time.get_ticks_msec() / 1000.0, .8) < .45
	for car in cars:
		if not shown.has(car):
			continue
		var here: bool = car == current
		for which: String in ["full", "low", "before"]:
			var node: Node3D = shown[car].get(which)
			if not node or not node.visible:
				continue
			for m in meshes(node):
				var part := String(m.name)
				if part.begins_with("popup"):
					var extras: Dictionary = m.get_meta("extras", {})
					m.rotation.x = -deg_to_rad(extras.get("opens", 28.0)) * open * float(here)
				elif is_lamp(part):
					var on: bool = here and LIGHTS[lights][1].any(func(l: String) -> bool: return part.begins_with(l))
					light(m, on and (blink or not part.begins_with("turn")))
					name_lamp(m, part, here and named)


func is_lamp(part: String) -> bool:
	return LAMPS.any(func(l: String) -> bool: return part.begins_with(l))


func light(m: MeshInstance3D, on: bool) -> void:
	if m.get_meta("on", false) == on:
		return
	m.set_meta("on", on)
	for i in m.mesh.get_surface_count():
		var lit: BaseMaterial3D = null
		if on:
			lit = m.mesh.surface_get_material(i).duplicate()
			lit.emission_enabled = true
			lit.emission = lit.albedo_color
			lit.emission_energy_multiplier = 2.5
		m.set_surface_override_material(i, lit)


func name_lamp(m: MeshInstance3D, part: String, show_it: bool) -> void:
	var tag := m.get_node_or_null("name") as Label3D
	if show_it and not tag:
		tag = Label3D.new()
		tag.name = "name"
		tag.text = part
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.no_depth_test = true
		tag.fixed_size = true
		tag.pixel_size = .0009
		tag.font_size = 15
		tag.outline_size = 7
		# Beside the lamp, away from the middle of the car, each kind at its own height.
		var side := 1.0 if part.ends_with("_left") else (-1.0 if part.ends_with("_right") else 0.0)
		var kind := LAMPS.find(LAMPS.filter(func(l: String) -> bool: return part.begins_with(l))[0])
		tag.position = m.get_aabb().get_center() + Vector3(side * .35, [.30, .22, .15, .02, -.12, -.12, .14, .15][kind], 0)
		m.add_child(tag)
	if tag:
		# Only the end that's looked at, or front and back names lie over each other.
		var end: float = signf(m.global_position.z - shown[current].spot.z) if current else 0.0
		tag.visible = show_it and end * cos(deg_to_rad(yaw)) > -.3


func meshes(node: Node) -> Array[MeshInstance3D]:
	var found: Array[MeshInstance3D] = []
	for child in node.find_children("*", "MeshInstance3D", true, false):
		found.append(child as MeshInstance3D)
	if node is MeshInstance3D:
		found.append(node)
	return found


func tint(node: Node3D) -> void:
	for m in meshes(node):
		for i in m.mesh.get_surface_count():
			var look := m.mesh.surface_get_material(i) as BaseMaterial3D
			if look and look.resource_name == "paint":
				if not look.has_meta("own"):
					look.set_meta("own", look.albedo_color)
				look.albedo_color = PAINTS[paint] if paint else look.get_meta("own")


func bounds(node: Node3D) -> AABB:
	var box := AABB()
	for m in meshes(node):
		var place_in := Transform3D.IDENTITY
		var up: Node = m
		while up and up != node:
			place_in = (up as Node3D).transform * place_in
			up = up.get_parent()
		var part := place_in * m.get_aabb()
		box = part if box.size == Vector3.ZERO else box.merge(part)
	return box


func triangles(node: Node3D) -> int:
	var count := 0
	for m in meshes(node):
		for i in m.mesh.get_surface_count():
			var arrays := m.mesh.surface_get_arrays(i)
			var index: Variant = arrays[Mesh.ARRAY_INDEX]
			count += (index.size() if index else arrays[Mesh.ARRAY_VERTEX].size()) / 3
	return count


func look_for_changes() -> void:
	var fresh := false
	for car in cars:
		var it: Dictionary = shown[car]
		var path := dist.path_join(car + ".glb")
		var low_path := dist.path_join(car + "-low.glb")
		if not FileAccess.file_exists(path):
			continue
		if FileAccess.get_modified_time(path) != it.time \
				or (FileAccess.file_exists(low_path) and FileAccess.get_modified_time(low_path) != it.low_time):
			fresh = load_car(car) or fresh
	if not entry.visible and not saving:
		var old := JSON.stringify(reviews)
		read_reviews()
		fresh = fresh or JSON.stringify(reviews) != old
	if fresh:
		refresh()


# Reviews ----------------------------------------------------------------------

func write_bytes(path: String, bytes: PackedByteArray) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file:
		file.store_buffer(bytes)


func read_reviews() -> void:
	var path := reviews_dir.path_join("reviews.json")
	if FileAccess.file_exists(path):
		var got: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if got is Dictionary:
			reviews = got


func write_reviews() -> void:
	var file := FileAccess.open(reviews_dir.path_join("reviews.json"), FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(reviews, "  ") + "\n")
	else:
		title.text = "Couldn't save to " + reviews_dir


func review(car: String) -> Dictionary:
	if not reviews.has(car):
		reviews[car] = {"ok": false, "notes": []}
	return reviews[car]


func open_notes(car: String) -> Array:
	return review(car).notes.filter(func(n: Dictionary) -> bool: return not n.get("done", false))


func status(car: String) -> Array:
	var count := open_notes(car).size()
	if count:
		return ["%d note%s" % [count, "" if count == 1 else "s"], Color(1, .72, .25)]
	if shown[car].changed:
		return ["changed, look again", Color(.5, .8, 1)]
	if review(car).ok:
		return ["fine", Color(.5, .9, .5)]
	return ["not looked at", Color(.8, .8, .8)]


func remember(car: String) -> void:
	write_bytes(seen_path(car), shown[car].bytes)
	load_before(car)
	before = false


func open_entry() -> void:
	entry.visible = true
	entry.text = ""
	entry.grab_focus.call_deferred()


func close_entry() -> void:
	entry.visible = false
	entry.release_focus()


func picture(file: String) -> void:
	OS.low_processor_usage_mode = false  # or no frame comes while nothing moves
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(reviews_dir.path_join(file))
	OS.low_processor_usage_mode = true


func save_note(text: String) -> void:
	close_entry()
	text = text.strip_edges()
	if text.is_empty() or current.is_empty() or saving:
		return
	saving = true
	var car := current
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var shot := "%s-%s.png" % [car, stamp]
	ui.visible = false
	await picture(shot)
	ui.visible = true
	read_reviews()
	var it := review(car)
	it.ok = false
	it.notes.append({"text": text, "picture": shot, "time": stamp, "done": false, "model": "before" if before else ("low" if low else "full"),
		"view": {"yaw": snappedf(yaw, .1), "pitch": snappedf(pitch, .1), "distance": snappedf(distance, .01),
			"look_at": [snappedf(pivot.x - shown[car].spot.x, .01), snappedf(pivot.y, .01), snappedf(pivot.z - shown[car].spot.z, .01)]}})
	write_reviews()
	remember(car)
	saving = false
	refresh()


func undo_note() -> void:
	read_reviews()
	var it := review(current)
	for i in range(it.notes.size() - 1, -1, -1):
		if not it.notes[i].get("done", false):
			DirAccess.remove_absolute(reviews_dir.path_join(it.notes[i].picture))
			it.notes.remove_at(i)
			break
	write_reviews()
	refresh()


func toggle_ok() -> void:
	read_reviews()
	var it := review(current)
	it.ok = not it.ok or shown[current].changed
	if it.ok:
		for note in it.notes:
			note.done = true
		remember(current)
	write_reviews()
	refresh()


# Looking ----------------------------------------------------------------------

func show_floor() -> void:
	current = ""
	before = false
	if floor_view:
		pivot = floor_view[0]; yaw = floor_view[1]; pitch = floor_view[2]; distance = floor_view[3]
	else:
		pivot = Vector3(0, 0, 1); yaw = 0; pitch = 50; distance = 43
	refresh()


func open_car(car: String) -> void:
	var fresh := current.is_empty()
	if fresh:
		floor_view = [pivot, yaw, pitch, distance]
		yaw = 40; pitch = 20; distance = 10
	# From one car to the next, the view stays the same.
	var offset: Vector3 = Vector3(0, .55, 0) if fresh else pivot - shown[current].spot
	current = car
	before = false
	pivot = shown[car].spot + offset
	refresh()


func refresh() -> void:
	pull_apart()
	for car in cars:
		var it: Dictionary = shown[car]
		var here := current.is_empty() or car == current
		var which := "full"
		if car == current and before and it.before:
			which = "before"
		elif low and it.low:
			which = "low"
		for name: String in ["full", "low", "before"]:
			if it[name]:
				it[name].visible = here and name == which
		var state := status(car)
		it.tag.visible = current.is_empty()
		it.tag.text = "%s\n%s" % [car.replace("_", " ").to_upper(), state[0]]
		it.tag.modulate = state[1]
	if current.is_empty():
		var fine := cars.filter(func(c: String) -> bool: return status(c)[0] == "fine").size()
		title.text = "%d cars, %d fine" % [cars.size(), fine]
		notes.text = ""
		help.text = FLOOR_HELP
	else:
		var it: Dictionary = shown[current]
		var extra := "  BEFORE" if before else ("  LOW DETAIL" if low else "")
		if lights:
			extra += "  " + LIGHTS[lights][0].to_upper()
		var which := "before" if before else ("low" if low and it.low else "full")
		var size := bounds(it[which]).size
		title.text = "%s%s\n%.2f x %.2f x %.2f m, %d triangles" % [current.replace("_", " ").to_upper(), extra, size.z, size.x, size.y, triangles(it[which])]
		var lines: Array[String] = [status(current)[0].left(1).to_upper() + status(current)[0].substr(1) + (". B: before/after" if it.changed else "")]
		for note: Dictionary in open_notes(current):
			lines.append("- " + note.text)
		notes.text = "\n".join(lines)
		help.text = CAR_HELP
	aim()


func aim() -> void:
	var turn := Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(-pitch))
	camera.transform = Transform3D(turn, pivot + turn.z * distance)


func step(by: int) -> void:
	open_car(cars[posmod(cars.find(current) + by, cars.size())])


func pick(at: Vector2) -> void:
	var from := camera.project_ray_origin(at)
	var way := camera.project_ray_normal(at)
	var best := INF
	var found := ""
	for car in cars:
		var hit: Variant = shown[car].box.intersects_ray(from, way)
		if hit != null and from.distance_to(hit) < best:
			best = from.distance_to(hit)
			found = car
	if found:
		open_car(found)


func _unhandled_input(event: InputEvent) -> void:
	if cars.is_empty() or not shown.has(cars[-1]) or not shown[cars[-1]].has("tag") or saving:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				dragged = 0
			elif dragged < 6 and current.is_empty():
				pick(event.position)
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			distance = clampf(distance * (.9 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.11), 1.5, 90)
			aim()
	elif event is InputEventMouseMotion and event.button_mask:
		dragged += event.relative.length()
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT and not event.shift_pressed:
			yaw = wrapf(yaw - event.relative.x * .3, -180, 180)
			pitch = clampf(pitch + event.relative.y * .3, -20, 89)
		else:
			var size := distance * tan(deg_to_rad(camera.fov / 2)) * 2 / get_viewport().get_visible_rect().size.y
			pivot += (camera.basis.y * event.relative.y - camera.basis.x * event.relative.x) * size
		aim()
	elif event is InputEventKey and event.pressed and not event.echo:
		press(event.keycode)


func press(key: Key) -> void:
	match key:
		KEY_C:
			paint = (paint + 1) % PAINTS.size()
			for car in cars:
				for which: String in ["full", "low", "before"]:
					if shown[car][which]:
						tint(shown[car][which])
		KEY_W:
			var view := get_viewport()
			view.debug_draw = Viewport.DEBUG_DRAW_DISABLED if view.debug_draw else Viewport.DEBUG_DRAW_WIREFRAME
		KEY_L:
			low = not low
			refresh()
		KEY_ESCAPE:
			if current.is_empty():
				get_tree().quit()
			else:
				show_floor()
	if current.is_empty():
		return
	if VIEWS.has(key):
		yaw = VIEWS[key][1]
		pitch = VIEWS[key][2]
		pivot = shown[current].spot + Vector3(0, .55, 0)
		distance = maxf(distance, 13.0) if key == KEY_4 else 10.0
		aim()
	match key:
		KEY_RIGHT: step(1)
		KEY_LEFT: step(-1)
		KEY_N: open_entry()
		KEY_U: undo_note()
		KEY_O: toggle_ok()
		KEY_X:
			apart = not apart
			refresh()
		KEY_P: popped = not popped
		KEY_T: named = not named
		KEY_H:
			lights = (lights + 1) % LIGHTS.size()
			refresh()
		KEY_B:
			before = not before and shown[current].changed
			refresh()


# bin/showroom --check --cars <copy> --reviews <empty folder>: goes through it all by itself.
func check() -> void:
	var problems: Array[String] = []
	var expect := func(ok: bool, what: String) -> void:
		if not ok:
			problems.append(what)
	var shot := func(name: String) -> void:
		await picture("check-" + name + ".png")
	await shot.call("floor")
	var car := cars[cars.size() / 2]
	pick(camera.unproject_position(shown[car].spot + Vector3(0, .6, 0)))
	expect.call(current == car, "clicking %s opened '%s'" % [car, current])
	for key: Key in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]:
		press(key)
		await shot.call(VIEWS[key][0].replace("/", "-"))
	press(KEY_W); await shot.call("wireframe"); press(KEY_W)
	press(KEY_L); press(KEY_C); await shot.call("low-grey"); press(KEY_L)
	press(KEY_X); await shot.call("parts"); press(KEY_X)
	for each in cars:
		var names: Array = meshes(shown[each].full).map(func(m: MeshInstance3D) -> String: return m.name)
		if each not in ["open_wheeler", "formula_kid"]:
			for lamp: String in ["headlight_left", "headlight_right", "turn_front_left", "turn_front_right", "turn_rear_left", "turn_rear_right"]:
				expect.call(lamp in names, "%s has no %s" % [each, lamp])
	for each in cars:
		var lids: Array = meshes(shown[each].full).filter(func(m: MeshInstance3D) -> bool: return String(m.name).begins_with("popup"))
		if lids.is_empty():
			continue
		open_car(each)
		press(KEY_5); press(KEY_H); press(KEY_T)
		open = 1.0
		await get_tree().process_frame
		await get_tree().process_frame
		expect.call(lids.size() == 2 and lids[0].rotation.x < -.3, "%s's lamps didn't pop up" % each)
		await shot.call("popup-names-" + each)
		press(KEY_T)
		distance = 4.5
		pivot += Vector3(0, .1, 1.3)
		aim()
		await get_tree().process_frame
		await shot.call("popup-" + each)
		while lights:
			press(KEY_H)
	open_car(car)
	expect.call(meshes(shown[car].full).size() > 5, "the car isn't in parts")
	press(KEY_N)
	await get_tree().process_frame
	expect.call(entry.has_focus(), "the note box has no focus")
	await save_note("Test note")
	expect.call(open_notes(car).size() == 1 and FileAccess.file_exists(reviews_dir.path_join(review(car).notes[0].picture)), "the note wasn't saved")
	await shot.call("noted")
	# Another car's file stands in for a rebuilt one.
	write_bytes(dist.path_join(car + ".glb"), shown[cars[0]].bytes)
	shown[car].time = 0
	look_for_changes()
	expect.call(shown[car].changed and current == car, "the new version wasn't picked up")
	await shot.call("after")
	press(KEY_B)
	expect.call(before and shown[car].before.visible, "B doesn't show the old one")
	await shot.call("before")
	press(KEY_O)
	expect.call(status(car)[0] == "fine" and not shown[car].changed, "O didn't mark it fine")
	press(KEY_RIGHT)
	expect.call(current != car, "Right stayed on the same car")
	press(KEY_X)
	for each in cars:
		open_car(each)
		press(KEY_6 if cars.find(each) % 2 else KEY_5)
		await shot.call("parts-" + each)
	press(KEY_X)
	press(KEY_ESCAPE)
	expect.call(current.is_empty(), "Esc didn't go back")
	await shot.call("floor-after")
	print("CHECK ", "OK" if problems.is_empty() else "FAILED: " + "; ".join(problems))
	get_tree().quit(0 if problems.is_empty() else 1)
