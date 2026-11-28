extends Entity_PlaceableBuilding
class_name Entity_RangedBuilding

const RANGED_BUILDINGS_GROUP: String = "ranged_buildings"

## Live range, with a fallback for Buildings instanced without a type.
@export var effect_range: float = 15.0:
  get:
    return effect_range
  set(value):
    effect_range = value
    if effect_range_indicator:
      effect_range_indicator.scale = Vector3(value, 1.0, value)

## Whether this building is currently being hovered over by the mouse
var _is_hovered: bool = false

@onready var effect_range_indicator: MeshInstance3D = $RangePreview

func _ready():
  # Call parent _ready first
  super._ready()
  
  # Add to buildings group for range preview coordination
  add_to_group(RANGED_BUILDINGS_GROUP)

  # Reapply the initial range now that the unit-radius mesh is available.
  effect_range = building_type.base_effect_range if building_type else effect_range

  MyLogger.info("RangedBuilding", "Ranged building initialized with effect range: %f" % effect_range)


## Shows the effect range indicator for this ranged building.
## Used during placement mode to show all existing turret ranges, or on hover.
func show_range_indicator() -> void:
  MyLogger.debug("RangedBuilding", "Showing range indicator with range: %f" % effect_range)
  if effect_range_indicator:
    effect_range_indicator.visible = true


## Hides the effect range indicator for this ranged building.
## Used when exiting placement mode or when mouse stops hovering.
## @param force When true, hides the indicator even if currently being hovered (used for placement mode exit)
func hide_range_indicator(force: bool = false) -> void:
  # Don't hide if currently being hovered, unless forced
  if _is_hovered and not force:
    return
  if effect_range_indicator:
    effect_range_indicator.visible = false


## Called when mouse enters this building's collision shape.
func on_mouse_enter() -> void:
  _is_hovered = true
  show_range_indicator()


## Called when mouse exits this building's collision shape.
func on_mouse_exit() -> void:
  _is_hovered = false
  hide_range_indicator()

func _handle_buffs(buff_type: Entity_BuffBuilding.BuffType, amounts: Array[float]) -> void:
  match buff_type:
    Entity_BuffBuilding.BuffType.RANGE:
      effect_range = _stack_buffs(buff_type, effect_range, amounts)

## Override to add range stat
func get_tooltip_info() -> Dictionary:
  var info = super.get_tooltip_info()
  
  # Range
  var base_range = _original_values.get(Entity_BuffBuilding.BuffType.RANGE, effect_range)
  info.base_stats["range"] = base_range
  info.current_stats["range"] = effect_range
  
  return info
