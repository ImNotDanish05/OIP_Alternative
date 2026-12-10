@tool
class_name BoxAligner
extends Node3D

## Factory I/O–style centering / aligning guide rails that mount on a conveyor
## and funnel boxes into a straight, adjustable exit lane. Pure mechanical/physics part.

const COLLISION_THICKNESS: float = 0.05
const POST_RADIUS: float = 0.016
const BRIDGE_BAR_THICKNESS: float = 0.032

const _FRAME_SHADER: Shader = preload("res://src/Conveyor/conveyor_frame_shader.gdshader")
const _METAL_TEXTURE: Texture2D = preload("res://assets/3DModels/Textures/Metal.png")

## Total length of the guide along +X (flow direction).
@export_range(0.4, 6.0, 0.05, "or_greater", "suffix:m") var length: float = 1.60:
	set(value):
		var clamped: float = maxf(0.4, value)
		if is_equal_approx(length, clamped):
			return
		length = clamped
		_request_rebuild()

## Inner clear width at the entry (-X). Auto-fits the conveyor width when snapped.
@export_range(0.3, 3.0, 0.02, "or_greater", "suffix:m") var entry_width: float = 1.40:
	set(value):
		var clamped: float = maxf(0.2, value)
		if is_equal_approx(entry_width, clamped):
			return
		entry_width = clamped
		_request_rebuild()

## Inner clear width at the exit (+X) — controls how straight boxes exit.
@export_range(0.2, 2.5, 0.01, "or_greater", "suffix:m") var exit_width: float = 0.48:
	set(value):
		var clamped: float = maxf(0.15, value)
		if is_equal_approx(exit_width, clamped):
			return
		exit_width = clamped
		_request_rebuild()

## Length of the parallel straight throat at the exit (+X).
@export_range(0.0, 4.0, 0.05, "or_greater", "suffix:m") var straight_length: float = 0.50:
	set(value):
		var clamped: float = maxf(0.0, value)
		if is_equal_approx(straight_length, clamped):
			return
		straight_length = clamped
		_request_rebuild()

## Lateral Z offset of the exit throat (0 = centered on conveyor).
@export_range(-1.5, 1.5, 0.02, "suffix:m") var lane_offset: float = 0.0:
	set(value):
		if is_equal_approx(lane_offset, value):
			return
		lane_offset = value
		_request_rebuild()

## Height of the guide rails above the belt.
@export_range(0.08, 0.80, 0.01, "or_greater", "suffix:m") var guide_height: float = 0.24:
	set(value):
		var clamped: float = maxf(0.05, value)
		if is_equal_approx(guide_height, clamped):
			return
		guide_height = clamped
		_request_rebuild()

## Gap between the conveyor belt surface and the bottom of the rails.
@export_range(0.0, 0.10, 0.005, "suffix:m") var clearance_y: float = 0.015:
	set(value):
		var clamped: float = maxf(0.0, value)
		if is_equal_approx(clearance_y, clamped):
			return
		clearance_y = clamped
		_request_rebuild()

## Thickness of the guide rails.
@export_range(0.01, 0.08, 0.005, "suffix:m") var rail_thickness: float = 0.025:
	set(value):
		var clamped: float = maxf(0.005, value)
		if is_equal_approx(rail_thickness, clamped):
			return
		rail_thickness = clamped
		_request_rebuild()

## Show outer mounting posts and high overhead crossbar.
@export var show_mount_brackets: bool = true:
	set(value):
		if show_mount_brackets == value:
			return
		show_mount_brackets = value
		_request_rebuild()

## Rail metallic tint color.
@export var rail_color: Color = Color(0.88, 0.90, 0.93, 1.0):
	set(value):
		if rail_color == value:
			return
		rail_color = value
		_update_material()

## Bounding size read by ConveyorLiveSnap broadphase.
var size: Vector3:
	get:
		return Vector3(length, clearance_y + guide_height, maxf(entry_width, exit_width + absf(lane_offset) * 2.0) + rail_thickness * 2.0)

var local_bbox: AABB:
	get:
		var s: Vector3 = size
		return AABB(Vector3(-s.x * 0.5, 0.0, -s.z * 0.5), s)

var _rebuild_pending: bool = false
var _rail_material: ShaderMaterial = null
var _bracket_material: StandardMaterial3D = null

@onready var _rails_mesh: MeshInstance3D = $RailsMesh
@onready var _brackets_mesh: MeshInstance3D = $BracketsMesh
@onready var _body: StaticBody3D = $StaticBody3D


func _ready() -> void:
	_ensure_materials()
	_rebuild()


func _request_rebuild() -> void:
	if not is_inside_tree():
		return
	if _rebuild_pending:
		return
	_rebuild_pending = true
	_do_deferred_rebuild.call_deferred()


func _do_deferred_rebuild() -> void:
	_rebuild_pending = false
	if is_inside_tree():
		_rebuild()


func _ensure_materials() -> void:
	if _rail_material == null:
		_rail_material = ShaderMaterial.new()
		_rail_material.shader = _FRAME_SHADER
		_rail_material.set_shader_parameter("metal_texture", _METAL_TEXTURE)
		_rail_material.set_shader_parameter("metallic_value", 0.35)
		_rail_material.set_shader_parameter("roughness_value", 0.45)
		_rail_material.set_shader_parameter("specular_value", 0.55)
	_update_material()

	if _bracket_material == null:
		_bracket_material = StandardMaterial3D.new()
		_bracket_material.albedo_color = Color(0.22, 0.25, 0.29, 1.0)
		_bracket_material.metallic = 0.65
		_bracket_material.roughness = 0.45


func _update_material() -> void:
	if _rail_material != null:
		_rail_material.set_shader_parameter("color", rail_color)


func get_straight_effective() -> float:
	return clampf(straight_length, 0.0, maxf(0.0, length - 0.1))


func _rebuild() -> void:
	if not is_node_ready():
		return
	_ensure_materials()

	var straight_eff: float = get_straight_effective()
	var half_l: float = length * 0.5
	var x_start: float = -half_l
	var x_elbow: float = half_l - straight_eff
	var x_end: float = half_l
	var y_bot: float = clearance_y
	var y_top: float = clearance_y + guide_height

	if is_instance_valid(_rails_mesh):
		_rails_mesh.mesh = _build_rails_mesh(x_start, x_elbow, x_end, y_bot, y_top, straight_eff)
		_rails_mesh.set_surface_override_material(0, _rail_material)

	if is_instance_valid(_brackets_mesh):
		if show_mount_brackets:
			_brackets_mesh.visible = true
			_brackets_mesh.mesh = _build_brackets_mesh(x_start, x_elbow, x_end, y_bot, y_top, straight_eff)
			_brackets_mesh.set_surface_override_material(0, _bracket_material)
		else:
			_brackets_mesh.visible = false
			_brackets_mesh.mesh = null

	if not has_meta("is_preview"):
		_rebuild_colliders(x_start, x_elbow, x_end, y_bot, y_top, straight_eff)

	if Engine.is_editor_hint():
		update_gizmos()


func _build_rails_mesh(x_start: float, x_elbow: float, x_end: float, y_bot: float, y_top: float, straight_eff: float) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()

	for side: float in [-1.0, 1.0]:
		var z_in_start: float = side * (entry_width * 0.5)
		var z_in_exit: float = lane_offset + side * (exit_width * 0.5)

		var pts_in: Array[Vector2] = [
			Vector2(x_start, z_in_start),
			Vector2(x_elbow, z_in_exit),
		]
		if straight_eff > 0.005:
			pts_in.append(Vector2(x_end, z_in_exit))

		var seg_dirs: Array[Vector2] = []
		var seg_norms: Array[Vector2] = []
		for i: int in range(pts_in.size() - 1):
			var d: Vector2 = (pts_in[i + 1] - pts_in[i]).normalized()
			seg_dirs.append(d)
			seg_norms.append(Vector2(-side * d.y, side * d.x))

		var pts_out: Array[Vector2] = []
		for i: int in range(pts_in.size()):
			var n_out: Vector2
			if i == 0:
				n_out = seg_norms[0]
			elif i == pts_in.size() - 1:
				n_out = seg_norms[-1]
			else:
				var sum_n: Vector2 = seg_norms[i - 1] + seg_norms[i]
				if sum_n.length_squared() < 1e-6:
					n_out = seg_norms[i]
				else:
					var bis: Vector2 = sum_n.normalized()
					var scale_len: float = minf(1.5, 1.0 / maxf(0.5, bis.dot(seg_norms[i])))
					n_out = bis * scale_len
			pts_out.append(pts_in[i] + n_out * rail_thickness)

		# Emit each segment box (inner, outer, top, bottom)
		var u_acc: float = 0.0
		for i: int in range(pts_in.size() - 1):
			var a_in: Vector2 = pts_in[i]
			var b_in: Vector2 = pts_in[i + 1]
			var a_out: Vector2 = pts_out[i]
			var b_out: Vector2 = pts_out[i + 1]
			var seg_len: float = a_in.distance_to(b_in)
			var n_out: Vector2 = seg_norms[i]
			var n_in: Vector2 = -n_out

			var a_ib := Vector3(a_in.x, y_bot, a_in.y)
			var a_it := Vector3(a_in.x, y_top, a_in.y)
			var b_it := Vector3(b_in.x, y_top, b_in.y)
			var b_ib := Vector3(b_in.x, y_bot, b_in.y)

			var a_ob := Vector3(a_out.x, y_bot, a_out.y)
			var a_ot := Vector3(a_out.x, y_top, a_out.y)
			var b_ot := Vector3(b_out.x, y_top, b_out.y)
			var b_ob := Vector3(b_out.x, y_bot, b_out.y)

			# Winding depends on side so front faces always point outward from the solid rail
			if side > 0.0:
				_add_quad(verts, norms, uvs, indices, a_ib, b_ib, b_it, a_it, Vector3(n_in.x, 0, n_in.y), u_acc, u_acc + seg_len, guide_height)
				_add_quad(verts, norms, uvs, indices, b_ob, a_ob, a_ot, b_ot, Vector3(n_out.x, 0, n_out.y), u_acc, u_acc + seg_len, guide_height)
				_add_quad(verts, norms, uvs, indices, a_it, b_it, b_ot, a_ot, Vector3.UP, u_acc, u_acc + seg_len, rail_thickness)
				_add_quad(verts, norms, uvs, indices, a_ob, b_ob, b_ib, a_ib, Vector3.DOWN, u_acc, u_acc + seg_len, rail_thickness)
			else:
				_add_quad(verts, norms, uvs, indices, b_ib, a_ib, a_it, b_it, Vector3(n_in.x, 0, n_in.y), u_acc, u_acc + seg_len, guide_height)
				_add_quad(verts, norms, uvs, indices, a_ob, b_ob, b_ot, a_ot, Vector3(n_out.x, 0, n_out.y), u_acc, u_acc + seg_len, guide_height)
				_add_quad(verts, norms, uvs, indices, a_ot, b_ot, b_it, a_it, Vector3.UP, u_acc, u_acc + seg_len, rail_thickness)
				_add_quad(verts, norms, uvs, indices, a_ib, b_ib, b_ob, a_ob, Vector3.DOWN, u_acc, u_acc + seg_len, rail_thickness)
			u_acc += seg_len

		# End caps
		var s_dir: Vector2 = -seg_dirs[0]
		var e_dir: Vector2 = seg_dirs[-1]
		var p0_ib := Vector3(pts_in[0].x, y_bot, pts_in[0].y)
		var p0_it := Vector3(pts_in[0].x, y_top, pts_in[0].y)
		var p0_ot := Vector3(pts_out[0].x, y_top, pts_out[0].y)
		var p0_ob := Vector3(pts_out[0].x, y_bot, pts_out[0].y)

		var p1_ib := Vector3(pts_in[-1].x, y_bot, pts_in[-1].y)
		var p1_it := Vector3(pts_in[-1].x, y_top, pts_in[-1].y)
		var p1_ot := Vector3(pts_out[-1].x, y_top, pts_out[-1].y)
		var p1_ob := Vector3(pts_out[-1].x, y_bot, pts_out[-1].y)

		if side > 0.0:
			_add_quad(verts, norms, uvs, indices, p0_ob, p0_ib, p0_it, p0_ot, Vector3(s_dir.x, 0, s_dir.y), 0.0, rail_thickness, guide_height)
			_add_quad(verts, norms, uvs, indices, p1_ib, p1_ob, p1_ot, p1_it, Vector3(e_dir.x, 0, e_dir.y), 0.0, rail_thickness, guide_height)
		else:
			_add_quad(verts, norms, uvs, indices, p0_ib, p0_ob, p0_ot, p0_it, Vector3(s_dir.x, 0, s_dir.y), 0.0, rail_thickness, guide_height)
			_add_quad(verts, norms, uvs, indices, p1_ob, p1_ib, p1_it, p1_ot, Vector3(e_dir.x, 0, e_dir.y), 0.0, rail_thickness, guide_height)

	var mesh := ArrayMesh.new()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _build_brackets_mesh(x_start: float, x_elbow: float, x_end: float, y_bot: float, y_top: float, straight_eff: float) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()

	var outer_half: float = maxf(entry_width * 0.5, exit_width * 0.5 + absf(lane_offset)) + rail_thickness + 0.06
	var bridge_y: float = maxf(0.68, y_top + 0.35)
	var mid_y: float = (y_bot + y_top) * 0.5
	var anchor_x: float = (x_elbow + x_end) * 0.5 if straight_eff > 0.1 else (x_start + x_elbow) * 0.5

	# Overhead gantry bar + vertical outer posts (high enough that boxes pass underneath cleanly)
	_append_box(verts, norms, uvs, indices, Vector3(anchor_x, bridge_y, 0.0), Vector3(BRIDGE_BAR_THICKNESS, BRIDGE_BAR_THICKNESS, outer_half * 2.0 + BRIDGE_BAR_THICKNESS))
	for side: float in [-1.0, 1.0]:
		var post_z: float = side * outer_half
		var post_h: float = bridge_y - 0.02
		_append_box(verts, norms, uvs, indices, Vector3(anchor_x, post_h * 0.5, post_z), Vector3(BRIDGE_BAR_THICKNESS, post_h, BRIDGE_BAR_THICKNESS))

		# Horizontal support arm from outer post to rail outer wall
		var z_rail: float = lane_offset + side * (exit_width * 0.5 + rail_thickness * 0.5) if straight_eff > 0.1 else lerpf(side * (entry_width * 0.5), lane_offset + side * (exit_width * 0.5), 0.5) + side * rail_thickness * 0.5
		var arm_z_min: float = minf(post_z, z_rail)
		var arm_z_max: float = maxf(post_z, z_rail)
		var arm_len: float = maxf(0.02, arm_z_max - arm_z_min)
		_append_box(verts, norms, uvs, indices, Vector3(anchor_x, mid_y, (arm_z_min + arm_z_max) * 0.5), Vector3(POST_RADIUS * 1.4, POST_RADIUS * 1.4, arm_len))

		# Second arm near the entry for funnel rigidity
		var entry_arm_x: float = lerpf(x_start, x_elbow, 0.25)
		var entry_post_h: float = mid_y + 0.04
		var entry_z_rail: float = lerpf(side * (entry_width * 0.5), lane_offset + side * (exit_width * 0.5), 0.25) + side * rail_thickness * 0.5
		var e_z_min: float = minf(post_z, entry_z_rail)
		var e_z_max: float = maxf(post_z, entry_z_rail)
		_append_box(verts, norms, uvs, indices, Vector3(entry_arm_x, entry_post_h * 0.5, post_z), Vector3(POST_RADIUS * 1.4, entry_post_h, POST_RADIUS * 1.4))
		_append_box(verts, norms, uvs, indices, Vector3(entry_arm_x, mid_y, (e_z_min + e_z_max) * 0.5), Vector3(POST_RADIUS * 1.2, POST_RADIUS * 1.2, maxf(0.02, e_z_max - e_z_min)))

	var mesh := ArrayMesh.new()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _rebuild_colliders(x_start: float, x_elbow: float, x_end: float, y_bot: float, y_top: float, straight_eff: float) -> void:
	if not is_instance_valid(_body):
		return
	_body.collision_layer = 1
	_body.collision_mask = 8
	if "ghost_collision_filtering_enabled" in _body:
		_body.set("ghost_collision_filtering_enabled", true)
	if _body.physics_material_override == null:
		var phys := PhysicsMaterial.new()
		phys.friction = 0.0
		phys.bounce = 0.0
		_body.physics_material_override = phys

	var y_mid: float = (y_bot + y_top) * 0.5
	for side_idx: int in range(2):
		var side: float = -1.0 if side_idx == 0 else 1.0
		var tag: String = "L" if side_idx == 0 else "R"
		var z_in_start: float = side * (entry_width * 0.5)
		var z_in_exit: float = lane_offset + side * (exit_width * 0.5)

		# 1. Funnel collider
		var dx: float = x_elbow - x_start
		var dz: float = z_in_exit - z_in_start
		var seg_len: float = sqrt(dx * dx + dz * dz)
		var dir_xz: Vector2 = Vector2(dx, dz) / maxf(1e-5, seg_len)
		var out_xz: Vector2 = Vector2(-side * dir_xz.y, side * dir_xz.x)
		var center_xz: Vector2 = Vector2(x_start + x_elbow, z_in_start + z_in_exit) * 0.5 + out_xz * (COLLISION_THICKNESS * 0.5)
		var yaw: float = atan2(-dir_xz.y, dir_xz.x)
		_set_box_collider("Funnel" + tag, Vector3(center_xz.x, y_mid, center_xz.y), yaw, Vector3(seg_len, guide_height, COLLISION_THICKNESS))

		# 2. Straight throat collider
		var straight_node := _body.get_node_or_null("Straight" + tag) as CollisionShape3D
		if straight_eff > 0.01:
			var sx: float = (x_elbow + x_end) * 0.5
			var sz: float = z_in_exit + side * (COLLISION_THICKNESS * 0.5)
			_set_box_collider("Straight" + tag, Vector3(sx, y_mid, sz), 0.0, Vector3(straight_eff, guide_height, COLLISION_THICKNESS))
		elif straight_node != null:
			straight_node.disabled = true


func _set_box_collider(col_name: String, pos: Vector3, rot_y: float, box_size: Vector3) -> void:
	var col := _body.get_node_or_null(col_name) as CollisionShape3D
	if col == null:
		col = CollisionShape3D.new()
		col.name = col_name
		_body.add_child(col)
	var box := col.shape as BoxShape3D
	if box == null:
		box = BoxShape3D.new()
		col.shape = box
	col.disabled = false
	box.size = box_size
	col.position = pos
	col.rotation = Vector3(0.0, rot_y, 0.0)


static func _add_quad(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	uvs: PackedVector2Array,
	indices: PackedInt32Array,
	v0: Vector3,
	v1: Vector3,
	v2: Vector3,
	v3: Vector3,
	normal: Vector3,
	u0: float,
	u1: float,
	v_span: float,
) -> void:
	var base: int = verts.size()
	verts.append_array([v0, v1, v2, v3])
	norms.append_array([normal, normal, normal, normal])
	uvs.append_array([
		Vector2(u0, 0.0),
		Vector2(u1, 0.0),
		Vector2(u1, v_span),
		Vector2(u0, v_span),
	])
	indices.append_array([base, base + 1, base + 2, base, base + 2, base + 3])


static func _append_box(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	uvs: PackedVector2Array,
	indices: PackedInt32Array,
	center: Vector3,
	box_size: Vector3,
) -> void:
	var hx: float = box_size.x * 0.5
	var hy: float = box_size.y * 0.5
	var hz: float = box_size.z * 0.5
	var p000 := center + Vector3(-hx, -hy, -hz)
	var p100 := center + Vector3(hx, -hy, -hz)
	var p110 := center + Vector3(hx, hy, -hz)
	var p010 := center + Vector3(-hx, hy, -hz)
	var p001 := center + Vector3(-hx, -hy, hz)
	var p101 := center + Vector3(hx, -hy, hz)
	var p111 := center + Vector3(hx, hy, hz)
	var p011 := center + Vector3(-hx, hy, hz)
	_add_quad(verts, norms, uvs, indices, p001, p101, p111, p011, Vector3(0, 0, 1), 0, box_size.x, box_size.y)
	_add_quad(verts, norms, uvs, indices, p100, p000, p010, p110, Vector3(0, 0, -1), 0, box_size.x, box_size.y)
	_add_quad(verts, norms, uvs, indices, p101, p100, p110, p111, Vector3(1, 0, 0), 0, box_size.z, box_size.y)
	_add_quad(verts, norms, uvs, indices, p000, p001, p011, p010, Vector3(-1, 0, 0), 0, box_size.z, box_size.y)
	_add_quad(verts, norms, uvs, indices, p011, p111, p110, p010, Vector3(0, 1, 0), 0, box_size.x, box_size.z)
	_add_quad(verts, norms, uvs, indices, p000, p100, p101, p001, Vector3(0, -1, 0), 0, box_size.x, box_size.z)


func get_snap_features() -> Array:
	return [
		{
			"shape": ConveyorSnapFeatures.Shape.POINT,
			"kind": &"box_aligner_mount",
			"local_pos": Vector3.ZERO,
			"local_outward": Vector3(0, 1, 0),
			"visible_threshold": 2.0,
			"auto_fit_entry_width": true,
			"end_name": &"aligner",
		},
	]


func _get_custom_preview_node() -> Node3D:
	var preview_scene := load("res://parts/BoxAligner.tscn") as PackedScene
	var preview_node := preview_scene.instantiate(PackedScene.GEN_EDIT_STATE_DISABLED) as Node3D
	preview_node.set_meta("is_preview", true)
	_disable_collisions_recursive(preview_node)
	return preview_node


static func _disable_collisions_recursive(node: Node) -> void:
	if node is CollisionShape3D:
		(node as CollisionShape3D).disabled = true
	if node is CollisionObject3D:
		var body := node as CollisionObject3D
		body.collision_layer = 0
		body.collision_mask = 0
	for child: Node in node.get_children():
		_disable_collisions_recursive(child)
