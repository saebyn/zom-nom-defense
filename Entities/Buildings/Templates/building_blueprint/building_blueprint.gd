class_name Entity_BuildingBlueprint
extends Node3D

const GROUP := &"building_blueprints"
const STOPWATCH_MIN_PIXELS := 24.0
const STOPWATCH_MAX_PIXELS := 36.0

signal construction_finished

@export var blueprint_material: ShaderMaterial

var building_type: Resource_BuildingType
var scrap_paid: int
var footprint: Rect2

var _bottom_height := INF
var _top_height := -INF

@onready var _build_timer: Timer = $BuildTimer
@onready var _stopwatch: Sprite3D = $Stopwatch
@onready var _hand: Node3D = $Stopwatch/Hand


func _ready() -> void:
  add_to_group(GROUP)
  # Use the visual-only scene; the final Building's gameplay nodes don't exist yet.
  var model := building_type.preview.instantiate() as Node3D
  add_child(model)
  var meshes := model.find_children("*", "MeshInstance3D", true, false)
  if model is MeshInstance3D:
    meshes.push_front(model)
  for mesh: MeshInstance3D in meshes:
    if not mesh.mesh or not mesh.is_visible_in_tree():
      continue
    mesh.material_override = blueprint_material
    mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    # Use one height range for the whole model, including transformed child meshes.
    var bounds := mesh.global_transform * mesh.get_aabb()
    _bottom_height = minf(_bottom_height, bounds.position.y)
    _top_height = maxf(_top_height, bounds.end.y)

  _build_timer.timeout.connect(func(): construction_finished.emit())
  _build_timer.start(building_type.build_time)
  if _bottom_height < _top_height:
    blueprint_material.set_shader_parameter(&"fill_height", _bottom_height)
  else:
    set_process(false)


func _process(_delta: float) -> void:
  var progress := 1.0 - _build_timer.time_left / _build_timer.wait_time
  blueprint_material.set_shader_parameter(&"fill_height", lerpf(_bottom_height, _top_height, progress))
  _update_stopwatch(progress)


func _update_stopwatch(progress: float) -> void:
  var camera := get_viewport().get_camera_3d()
  var width := _stopwatch.texture.get_width() * _stopwatch.pixel_size
  var display_scale := 1.0
  if camera and camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
    # Camera size spans the viewport axis selected by keep_aspect.
    var viewport_size := get_viewport().get_visible_rect().size
    var pixels := viewport_size.y if camera.keep_aspect == Camera3D.KEEP_HEIGHT else viewport_size.x
    var projected_width := width * pixels / camera.size
    if projected_width > 0.0:
      display_scale = clampf(projected_width, STOPWATCH_MIN_PIXELS, STOPWATCH_MAX_PIXELS) / projected_width
  if camera:
    _stopwatch.global_basis = camera.global_basis.orthonormalized().scaled(Vector3.ONE * display_scale)

  _stopwatch.global_position.y = _top_height + 0.35 + width * display_scale * 0.65
  _hand.rotation.z = -TAU * progress


## Stops construction and returns the Scrap paid, once, to the caller.
func discard() -> int:
  if is_queued_for_deletion():
    return 0
  _build_timer.stop()
  queue_free()
  return scrap_paid
