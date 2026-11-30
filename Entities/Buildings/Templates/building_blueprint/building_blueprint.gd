class_name Entity_BuildingBlueprint
extends Node3D

const GROUP := &"building_blueprints"

signal construction_finished

@export var blueprint_material: Material

var building_type: Resource_BuildingType
var scrap_paid: int
var footprint: Rect2

@onready var _build_timer: Timer = $BuildTimer


func _ready() -> void:
  add_to_group(GROUP)
  # Use the visual-only scene; the final Building's gameplay nodes don't exist yet.
  var model := building_type.preview.instantiate() as Node3D
  add_child(model)
  var meshes := model.find_children("*", "MeshInstance3D", true, false)
  if model is MeshInstance3D:
    meshes.push_front(model)
  for mesh: MeshInstance3D in meshes:
    mesh.material_override = blueprint_material
    mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

  _build_timer.timeout.connect(func(): construction_finished.emit())
  _build_timer.start(building_type.build_time)


## Stops construction and returns the Scrap paid, once, to the caller.
func discard() -> int:
  if is_queued_for_deletion():
    return 0
  _build_timer.stop()
  queue_free()
  return scrap_paid
