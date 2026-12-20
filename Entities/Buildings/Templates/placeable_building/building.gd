## Building.gd
## Base class for placeable buildings in the game world
## Handles navigation obstacles, health management, and removal/refund logic
##
## When instantiated, this entity will:
##  - Create a NavigationObstacle3D to affect navigation mesh
##  - Handle removal logic, refunding currency based on remaining health

extends Entity_Building
class_name Entity_PlaceableBuilding

## Group to indicate the building should affect navigation
## We add buildings to this group upon placement for navigation mesh updates.
@export var navigation_obstacle_group: String = "navigation_mesh_source_group"
## Group for all buildings in the game world. Used for enemies to find buildings.
@export var buildings_group: String = "buildings"

@export var mesh_instances: Array[MeshInstance3D] = []:
  set(values):
    mesh_instances = values
    update_configuration_warnings()

var building_type: Resource_BuildingType
var navigation_obstacle: NavigationObstacle3D
@onready var audio_player: AudioStreamPlayer3D = $AudioStreamPlayer3D


func _ready():
  super._ready()


func _exit_tree() -> void:
  # The obstacle is parented to the navigation region, not to this Building.
  if is_instance_valid(navigation_obstacle):
    navigation_obstacle.queue_free()


## Remove this building and return currency based on remaining health
func remove() -> int:
  if is_queued_for_deletion():
    return 0

  MyLogger.info("Building", "Attempting to remove building. building_type: %s" % ("null" if not building_type else building_type.name))
  
  # If building_type is null, try to find it by matching the scene
  if not building_type and BuildingRegistry:
    MyLogger.info("Building", "building_type is null, attempting to find it in registry...")
    var scene_path = scene_file_path
    for resource in BuildingRegistry.available_building_types:
      if resource.scene and resource.scene.resource_path == scene_path:
        building_type = resource
        MyLogger.info("Building", "Found matching building_type: %s" % building_type.name)
        break
  
  if not building_type:
    MyLogger.warn("Building", "Cannot remove building: No building type data")
    return 0
  
  # Calculate refund based on remaining health percentage
  var health_percentage = 1.0
  if health:
    health_percentage = float(health.hitpoints) / float(health.max_hitpoints)
  
  # Refund is based on remaining health (damaged buildings give less refund)
  var refund_amount = int(building_type.cost * health_percentage)
  
  MyLogger.info("Building", "Removing building. Health: %d%%, Refund: %d/%d" % [
    health_percentage * 100, refund_amount, building_type.cost
  ])
  
  # Mark the Building before refund listeners can request another removal.
  queue_free()
  CurrencyManager.refund_scrap(refund_amount)

  # Play removal sound effect
  AudioManager.play_sound(
    audio_player,
    Resource_SoundEffect.SoundEffect.BUILDING_REMOVED,
  )

  return refund_amount



## Finalizes placement of the building in the game world.
##
## This method performs several critical operations:
## 1. **Reparents the building**: Moves this node from its placement utility parent to the main scene (grandparent node).
##    - **Requires**: The building must have both a parent and grandparent node in the scene tree.
##    - **Errors**: If the scene tree structure is invalid, placement will fail and log an error.
##    - The obstacle's shape is determined by the combined AABB of its mesh instances.
##    - The NavigationObstacle3D is added as a child of the provided `navigation_region`.
## 2. **Adds to navigation group**: Adds this building to the group specified by `navigation_obstacle_group` for navigation mesh updates.
##
## Call this method after the building has been positioned and is placed in the world.
##
## @param navigation_region The NavigationRegion3D to which the navigation obstacle will be added.
func place(navigation_region: NavigationRegion3D) -> void:
  MyLogger.info("Building", "place() called. building_type: %s" % ("null" if not building_type else building_type.name))
  if not is_inside_tree():
    MyLogger.error("Building", "PlaceableBuilding must be added to the scene tree before placing.")
    return

  # Merge in Building space so child offsets and scales are applied before placement yaw.
  var bounds := AABB()
  var to_building := global_transform.affine_inverse()
  for mesh_instance in mesh_instances:
    if mesh_instance and mesh_instance.mesh:
      var box := (to_building * mesh_instance.global_transform) * mesh_instance.get_aabb()
      bounds = bounds.merge(box) if bounds.has_surface() else box

  if bounds.has_surface():
    # A thin footprint between voxel centers can vanish from the bake.
    if navigation_region.navigation_mesh:
      bounds = bounds.grow(navigation_region.navigation_mesh.cell_size * 0.5)
    navigation_obstacle = NavigationObstacle3D.new()
    navigation_obstacle.affect_navigation_mesh = true
    navigation_obstacle.vertices = PackedVector3Array([
      Vector3(bounds.position.x, 0, bounds.position.z),
      Vector3(bounds.end.x, 0, bounds.position.z),
      Vector3(bounds.end.x, 0, bounds.end.z),
      Vector3(bounds.position.x, 0, bounds.end.z)
    ])
    # The region is outside the Building subtree scanned by the navigation bake.
    navigation_obstacle.add_to_group(navigation_obstacle_group)
    navigation_region.add_child(navigation_obstacle)
    navigation_obstacle.global_transform = global_transform

  # Ensure the building is in the correct group for navigation
  add_to_group(navigation_obstacle_group)
  # Then add the building to the buildings group so that enemies can find it
  add_to_group(buildings_group)


## Dictionary to track active buffs on this building.
## Key: source_id (int) of the buff building applying the buff
## Value: Dictionary with keys "timeout_timer"
var buffs: Dictionary = {}

var _original_values: Dictionary[Entity_BuffBuilding.BuffType, float] = {}

func _stack_buffs(buff_type: Entity_BuffBuilding.BuffType, current_value: float, amounts: Array[float]) -> float:
  if not _original_values.has(buff_type):
    _original_values[buff_type] = current_value

  var result = _original_values[buff_type]
  for buff in amounts:
    result *= (1.0 + buff)
  return result

## Internal handler to apply the buff effects to this building.
## For this base class, we do not implement any specific buff logic.
## Subclasses should override this method to handle specific buff types.
func _handle_buffs(_buff_type: Entity_BuffBuilding.BuffType, _buff_amounts: Array[float]) -> void:
  pass


## Receive a buff from a buff building.
##
## This method is called by a buff building to apply a buff to this building.
## We should keep track of buffs applied so they can be removed after timeout, and
## so that they are not stacked multiple times from the same source.
##
## @param buff_type The type of buff being applied.
## @param buff_amount The amount of the buff.
## @param source_id The instance ID of the buff building applying the buff.
## @param timeout The duration the buff should last (in seconds).
func receive_buff(buff_type: Entity_BuffBuilding.BuffType, buff_amount: float, source_id: int, timeout: float) -> void:
  # If we already have a buff from this source, reset the timer
  # This assumes that the buff effects from `source_id` are always the same
  if buffs.has(source_id):
    var existing_buff = buffs[source_id]
    if existing_buff.timeout_timer:
      existing_buff.timeout_timer.stop()
      existing_buff.timeout_timer.wait_time = timeout
      existing_buff.timeout_timer.start()
    return

  # Set up a timer to remove the buff after timeout
  var timeout_timer = Timer.new()

  # Store the buff info
  buffs[source_id] = {
    "timeout_timer": timeout_timer,
    "buff_type": buff_type,
    "buff_amount": buff_amount
  }

  # Apply the buff effects
  _handle_buffs(buff_type, _get_buffs_of_type(buff_type))
  
  timeout_timer.wait_time = timeout
  timeout_timer.one_shot = true
  timeout_timer.autostart = true
  timeout_timer.timeout.connect(func():
    buffs.erase(source_id)
    _handle_buffs(buff_type, _get_buffs_of_type(buff_type))
    timeout_timer.queue_free()
  )
  add_child(timeout_timer)
  
func _get_buffs_of_type(buff_type: Entity_BuffBuilding.BuffType) -> Array[float]:
  var result: Array[float] = []
  for buff in buffs.values():
    if buff.buff_type == buff_type:
      result.append(buff.buff_amount)
  return result

## Get display information for the tooltip
## Subclasses should override this to add their specific stats
func get_tooltip_info() -> Dictionary:
  var info = {
    "name": building_type.name if building_type else "Unknown",
    "base_stats": {},
    "current_stats": {},
    "active_buffs": []
  }
  
  return info

## Get list of active buff sources with details
func get_active_buff_sources() -> Array[Dictionary]:
  var sources: Array[Dictionary] = []
  for source_id in buffs.keys():
    var buff = buffs[source_id]
    var source_node = instance_from_id(source_id)
    if source_node and is_instance_valid(source_node):
      var source_name = "Support"
      if source_node is Entity_PlaceableBuilding and source_node.building_type:
        source_name = source_node.building_type.name
      sources.append({
        "name": source_name,
        "type": buff.buff_type,
        "amount": buff.buff_amount
      })
  return sources
