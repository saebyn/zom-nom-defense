@tool
class_name Effect_CutawayRoof
extends Node3D

## A visual-only Node3D scene, such as CSG shapes or imported roof meshes.
## Use opaque geometry so the shadow copy blocks direct light.
@export var roof_geometry: PackedScene:
  set(value):
    roof_geometry = value
    if Engine.is_editor_hint() and is_node_ready():
      _refresh_visible_roof.call_deferred()

## An outline of the interior on the ground, in this node's local X/Z coordinates.
@export var footprint: PackedVector2Array

var _visible_roof: Node3D


func _ready() -> void:
  _refresh_visible_roof()
  if Engine.is_editor_hint() or not _visible_roof:
    set_process(false)
    return
  _add_roof_geometry(GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
  _update_cutaway()


func _process(_delta: float) -> void:
  _update_cutaway()


func _update_cutaway() -> void:
  var viewport := get_viewport()
  var camera := viewport.get_camera_3d()
  if not camera or footprint.size() < 3:
    _visible_roof.show()
    return

  var focus: Variant = Main_CameraController.project_ground_position(
    camera, viewport.get_visible_rect().get_center()
  )
  if focus is Vector3:
    var local_focus := to_local(focus)
    _visible_roof.visible = not Geometry2D.is_point_in_polygon(Vector2(local_focus.x, local_focus.z), footprint)
  else:
    _visible_roof.show()


func _refresh_visible_roof() -> void:
  if is_instance_valid(_visible_roof):
    remove_child(_visible_roof)
    _visible_roof.queue_free()
  _visible_roof = _add_roof_geometry(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)


func _add_roof_geometry(casting: GeometryInstance3D.ShadowCastingSetting) -> Node3D:
  if not roof_geometry:
    return null
  var instance := roof_geometry.instantiate()
  if not instance is Node3D:
    instance.free()
    push_warning("CutawayRoof requires a roof geometry scene with a Node3D root.")
    return null
  _set_shadow_casting(instance, casting)
  add_child(instance)
  return instance


func _set_shadow_casting(node: Node, casting: GeometryInstance3D.ShadowCastingSetting) -> void:
  if node is GeometryInstance3D:
    node.cast_shadow = casting
  for child in node.get_children():
    _set_shadow_casting(child, casting)
