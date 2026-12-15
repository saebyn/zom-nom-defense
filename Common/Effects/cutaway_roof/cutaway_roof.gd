@tool
class_name Effect_CutawayRoof
extends Node3D

## A static roof mesh, root CSG shape, or Node3D grouping the roof geometry.
@export var roof_root: Node3D:
  set(value):
    roof_root = value
    if Engine.is_editor_hint() and is_inside_tree():
      _clear_editor_preview()
      _queue_editor_preview_refresh()

## World-space distance outside the roof where it starts fading.
@export_range(0.0, 50.0, 0.1, "or_greater", "suffix:m") var fade_start_distance := 3.0
## Distance outside the roof where it becomes fully hidden. Zero means at the edge.
@export_range(0.0, 50.0, 0.1, "or_greater", "suffix:m") var fade_end_distance := 0.0

@export_group("Editor Preview", "editor_preview_")
## Make the roof see-through in the 3D editor. Zero leaves the authored materials on display.
@export_range(0.0, 0.95, 0.05) var editor_preview_transparency := 0.0:
  set(value):
    editor_preview_transparency = value
    if Engine.is_editor_hint() and is_node_ready():
      _refresh_editor_preview()

var _surfaces: Array[GeometryInstance3D] = []
var _ground_triangles := PackedVector2Array()
var _ground_bounds := Rect2()
var _transparency := 0.0
var _default_material: StandardMaterial3D
var _fade_materials: Dictionary[BaseMaterial3D, BaseMaterial3D] = {}

var _editor_preview_material: StandardMaterial3D
var _previewed_surfaces: Array[GeometryInstance3D] = []
var _preview_refresh_queued := false


func _enter_tree() -> void:
  if Engine.is_editor_hint():
    _queue_editor_preview_refresh()


func _ready() -> void:
  set_process(false)
  if Engine.is_editor_hint():
    return
  # Root CSG shapes finish building their combined mesh on a deferred call.
  _prepare_roof.call_deferred()


func _exit_tree() -> void:
  if Engine.is_editor_hint():
    _clear_editor_preview()


func _queue_editor_preview_refresh() -> void:
  if not _preview_refresh_queued:
    _preview_refresh_queued = true
    _refresh_editor_preview.call_deferred()


func _refresh_editor_preview() -> void:
  _preview_refresh_queued = false
  if not is_inside_tree():
    return
  if is_zero_approx(editor_preview_transparency) or not is_instance_valid(roof_root):
    _clear_editor_preview()
    return
  if not get_tree().tree_changed.is_connected(_queue_editor_preview_refresh):
    get_tree().tree_changed.connect(_queue_editor_preview_refresh)

  if not _editor_preview_material:
    _editor_preview_material = StandardMaterial3D.new()
    _editor_preview_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    _editor_preview_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
  _editor_preview_material.albedo_color = Color(0.7, 0.8, 1.0, 1.0 - editor_preview_transparency)

  for surface in _roof_surfaces():
    # Override the rendered instance, not the node or resource read by the game.
    RenderingServer.instance_geometry_set_material_override(surface.get_instance(), _editor_preview_material.get_rid())
    if not _previewed_surfaces.has(surface):
      _previewed_surfaces.append(surface)
      surface.tree_exiting.connect(_restore_editor_surface.bind(surface))


func _clear_editor_preview() -> void:
  if get_tree().tree_changed.is_connected(_queue_editor_preview_refresh):
    get_tree().tree_changed.disconnect(_queue_editor_preview_refresh)
  while not _previewed_surfaces.is_empty():
    _restore_editor_surface(_previewed_surfaces.back())


func _restore_editor_surface(surface: GeometryInstance3D) -> void:
  _previewed_surfaces.erase(surface)
  surface.tree_exiting.disconnect(_restore_editor_surface.bind(surface))
  var material := surface.material_override
  RenderingServer.instance_geometry_set_material_override(surface.get_instance(), material.get_rid() if material else RID())


func _roof_surfaces() -> Array[GeometryInstance3D]:
  var surfaces: Array[GeometryInstance3D] = []
  if not is_instance_valid(roof_root):
    return surfaces
  var nodes := roof_root.find_children("*", "GeometryInstance3D", true, false)
  nodes.append(roof_root)
  for node in nodes:
    if node is MeshInstance3D or (node is CSGShape3D and node.is_root_shape()):
      surfaces.append(node)
  return surfaces


func _prepare_roof() -> void:
  # GeometryInstance3D.transparency only affects rendering in Forward+.
  var needs_material_fade := RenderingServer.get_current_rendering_method() != "forward_plus"
  for surface in _roof_surfaces():
    if not surface.is_visible_in_tree():
      continue
    var mesh: Mesh
    if surface is MeshInstance3D:
      mesh = surface.mesh
    elif surface is CSGShape3D:
      mesh = surface.bake_static_mesh()
    if not mesh:
      continue
    _project_faces(mesh, surface.global_transform)
    var caster := _make_mesh_instance(mesh, surface)
    caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
    var visual := surface
    if needs_material_fade:
      if surface is CSGShape3D:
        # Leave the authored CSG intact in the editor. Fade its combined mesh at runtime.
        visual = _make_mesh_instance(mesh, surface)
        visual.material_override = surface.material_override
        surface.hide()
      _prepare_fade_materials(visual as MeshInstance3D)
    visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _surfaces.append(visual)

  if not _ground_triangles.is_empty():
    _update_cutaway()
    set_process(true)


func _make_mesh_instance(mesh: Mesh, surface: GeometryInstance3D) -> MeshInstance3D:
  var instance := MeshInstance3D.new()
  instance.mesh = mesh
  instance.layers = surface.layers
  add_child(instance)
  instance.global_transform = surface.global_transform
  return instance


func _prepare_fade_materials(surface: MeshInstance3D) -> void:
  if surface.material_override:
    surface.material_override = _get_fade_material(surface.material_override)
    return
  for i in surface.mesh.get_surface_count():
    surface.set_surface_override_material(i, _get_fade_material(surface.get_active_material(i)))


func _get_fade_material(material: Material) -> Material:
  if not material:
    if not _default_material:
      _default_material = StandardMaterial3D.new()
    material = _default_material
  if not material is BaseMaterial3D:
    return material
  var source := material as BaseMaterial3D
  if not _fade_materials.has(source):
    _fade_materials[source] = source.duplicate()
  return _fade_materials[source]


func _project_faces(mesh: Mesh, world_transform: Transform3D) -> void:
  var faces := mesh.get_faces()
  for i in range(0, faces.size(), 3):
    var a := _ground_point(world_transform * faces[i])
    var b := _ground_point(world_transform * faces[i + 1])
    var c := _ground_point(world_transform * faces[i + 2])
    if not is_zero_approx((b - a).cross(c - a)):
      if _ground_triangles.is_empty():
        _ground_bounds.position = a
      _ground_bounds = _ground_bounds.expand(a).expand(b).expand(c)
      _ground_triangles.append(a)
      _ground_triangles.append(b)
      _ground_triangles.append(c)


func _process(_delta: float) -> void:
  _update_cutaway()


func _update_cutaway() -> void:
  var viewport := get_viewport()
  var camera := viewport.get_camera_3d()
  var transparency := 0.0
  if camera:
    var focus: Variant = Main_CameraController.project_ground_position(camera, viewport.get_visible_rect().get_center())
    if focus is Vector3:
      transparency = _transparency_at(_ground_point(focus))
  if transparency == _transparency:
    return
  _transparency = transparency
  for surface in _surfaces:
    surface.transparency = transparency
    surface.visible = transparency < 1.0
  for source in _fade_materials:
    var material := _fade_materials[source]
    material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if transparency > 0.0 else source.transparency
    var color := source.albedo_color
    color.a *= 1.0 - transparency
    material.albedo_color = color


func _transparency_at(point: Vector2) -> float:
  var start := maxf(fade_start_distance, 0.0)
  var end := clampf(fade_end_distance, 0.0, start)
  var nearest_bound := point.clamp(_ground_bounds.position, _ground_bounds.end)
  if point.distance_squared_to(nearest_bound) > start * start:
    return 0.0
  var distance := _distance_to_roof(point)
  if distance <= end:
    return 1.0
  if distance >= start:
    return 0.0
  return 1.0 - smoothstep(end, start, distance)


func _distance_to_roof(point: Vector2) -> float:
  # The projection is the union of all triangles, not their bounding box.
  # A point outside all triangles is nearest to one of their edges.
  var nearest_squared := INF
  for i in range(0, _ground_triangles.size(), 3):
    var a := _ground_triangles[i]
    var b := _ground_triangles[i + 1]
    var c := _ground_triangles[i + 2]
    if Geometry2D.point_is_inside_triangle(point, a, b, c):
      return 0.0
    nearest_squared = minf(nearest_squared, point.distance_squared_to(Geometry2D.get_closest_point_to_segment(point, a, b)))
    nearest_squared = minf(nearest_squared, point.distance_squared_to(Geometry2D.get_closest_point_to_segment(point, b, c)))
    nearest_squared = minf(nearest_squared, point.distance_squared_to(Geometry2D.get_closest_point_to_segment(point, c, a)))
  return sqrt(nearest_squared)


func _ground_point(point: Vector3) -> Vector2:
  return Vector2(point.x, point.z)
