extends Node3D
class_name Utility_BuildingPlacement

const BLUEPRINT := preload("res://Entities/Buildings/Templates/building_blueprint/building_blueprint.tscn")
const CONSTRUCTION_COMPLETE := preload("res://Common/Effects/construction_complete/construction_complete.tscn")
const RANGE_INDICATOR := preload("res://Common/Effects/range_indicator/range_indicator.tscn")
const RangeIndicator := preload("res://Common/Effects/range_indicator/range_indicator.gd")
const PREVIEW_RANGE_COLOR := Color(0.22, 0.78, 1.0)

enum BuildingPlacementStatus {
  NONE,
  NO_PLACEABLE_BUILDING,
  OUTSIDE_BORDER,
  BUILDING_COLLISION,
  NO_TERRAIN_SUPPORT,
  INSUFFICIENT_CLEARANCE,
  INSUFFICIENT_FUNDS,
}

signal rebake_navigation_mesh
signal placement_mode_entered ## Emitted when entering building placement mode
signal placement_mode_exited ## Emitted when exiting building placement mode
signal blueprint_placed(building_type: Resource_BuildingType)
signal building_placed ## Emitted when a Blueprint has become a functional Building
signal building_placement_status_changed(status: BuildingPlacementStatus)

@export_group("Placement Settings")
@export var placement_clearance: float = 3.0 ## Minimum distance from other buildings
@export var world_min_x: float = -200.0 # Minimum X boundary
@export var world_max_x: float = 200.0 # Maximum X boundary
@export var world_min_z: float = -200.0 # Minimum Z boundary
@export var world_max_z: float = 200.0 # Maximum Z boundary
@export var valid_placement_material: StandardMaterial3D
@export var invalid_placement_material: StandardMaterial3D

@export_group("Sound Effects")
@export var audio_player: AudioStreamPlayer

@export_group("Raycast Settings")
@export var raycast_length: float = 1000.0 ## Length of the raycast for building placement
@export var raycast_start: Vector3 = Vector3(0, 10, 0) ## Start position offset for the raycast
@export var raycast_down: Vector3 = Vector3(0, -20, 0) ## Direction and length to cast downwards

@export_group("Node References")
@export var navigation_region: NavigationRegion3D
@export var camera: Camera3D

@onready var raycast: RayCast3D = $GroundDetectionRayCast3D
@onready var building_detection_raycast: RayCast3D = $BuildingDetectionRayCast3D2

var busy: bool:
  get:
    return _preview != null

var _place_building_type: Resource_BuildingType = null
var _preview: Node3D = null
var _last_placement_yaw: float = 0.0
var _opened_with_rotation_shortcut := false
var _preview_bounds: AABB
var _range_indicator: RangeIndicator = null
var _ignore_customizer_input_through_frame := -1
var _customizer_was_open := false
var _internal_placement_status: BuildingPlacementStatus = BuildingPlacementStatus.NONE
var _last_placement_status: BuildingPlacementStatus:
  set(value):
    if _internal_placement_status != value:
      _internal_placement_status = value
      building_placement_status_changed.emit(value)
  get:
    return _internal_placement_status


func _ready() -> void:
  GameManager.game_state_changed.connect(_on_game_state_changed)


func _process(_delta: float) -> void:
  if Engine.get_process_frames() <= _ignore_customizer_input_through_frame:
    return
  if _preview:
    if Input.is_action_just_pressed("place_cancel"):
      # Handle building placement cancellation
      _cancel_building_placement()
    elif _opened_with_rotation_shortcut:
      _opened_with_rotation_shortcut = false
    elif Input.is_action_just_pressed("place_rotate_left", true):
      _rotate_placement(-PI / 2.0)
    elif Input.is_action_just_pressed("place_rotate_right", true):
      _rotate_placement(PI / 2.0)


func _unhandled_input(event: InputEvent) -> void:
  # Confirm only after controls have had a chance to consume the press.
  if not busy or not event.is_action_pressed("place_building"):
    return
  get_viewport().set_input_as_handled()
  # The camera can move after the last physics tick.
  _update_preview_position()
  _place_building()


func _rotate_placement(angle: float) -> void:
  _last_placement_yaw = wrapf(_last_placement_yaw + angle, -PI, PI)
  _preview.rotate_y(angle)


func _physics_process(_delta: float) -> void:
  if busy and _update_preview_position():
    _update_visual_feedback(_preview.global_position)


func _update_preview_position() -> bool:
  if not camera:
    return false
  # Panning, rotation and zoom can move the ground under a stationary pointer.
  var pointer := ControllerPointer.position_for(get_viewport())
  raycast.position = camera.project_ray_origin(pointer)
  raycast.target_position = camera.project_ray_normal(pointer) * raycast_length
  raycast.force_raycast_update()
  if _range_indicator:
    _range_indicator.visible = raycast.is_colliding()
  if not raycast.is_colliding():
    return false

  _preview.global_position = raycast.get_collision_point()
  if _range_indicator:
    _range_indicator.global_position = _preview.global_position + RangeIndicator.LIFT
  return true

func _validate_placement(target_position: Vector3) -> BuildingPlacementStatus:
  if not _preview:
    MyLogger.debug("Placement", "Invalid placement - No placeable building selected")
    return BuildingPlacementStatus.NO_PLACEABLE_BUILDING

  if not _is_within_border(target_position):
    MyLogger.debug("Placement", " Invalid placement - Outside world boundaries")
    return BuildingPlacementStatus.OUTSIDE_BORDER
  
  if _has_building_collision(target_position) or _overlaps_blueprint(target_position):
    MyLogger.debug("Placement", "Invalid placement - Collision with existing building")
    return BuildingPlacementStatus.BUILDING_COLLISION
  
  if not _has_terrain_support(target_position):
    MyLogger.debug("Placement", "Invalid placement - Invalid terrain support")
    return BuildingPlacementStatus.NO_TERRAIN_SUPPORT
  
  if not _has_sufficient_clearance(target_position):
    MyLogger.debug("Placement", "Invalid placement - Insufficient clearance")
    return BuildingPlacementStatus.INSUFFICIENT_CLEARANCE

  if CurrencyManager.get_scrap() < _place_building_type.cost:
    MyLogger.debug("Placement", "Invalid placement - Insufficient funds")
    return BuildingPlacementStatus.INSUFFICIENT_FUNDS
  
  return BuildingPlacementStatus.NONE


func _is_within_border(target_position: Vector3) -> bool:
  return target_position.x >= world_min_x and target_position.x <= world_max_x and target_position.z >= world_min_z and target_position.z <= world_max_z

func _has_building_collision(target_position: Vector3) -> bool:
  if not _preview:
    return false
  
  # Set up raycast to check for existing buildings
  building_detection_raycast.enabled = true
  building_detection_raycast.global_position = target_position + raycast_start # Start from above
  building_detection_raycast.target_position = raycast_down # Cast downward
  
  # Force raycast update
  building_detection_raycast.force_raycast_update()
  
  var has_collision = building_detection_raycast.is_colliding()
  if has_collision:
    var collider = building_detection_raycast.get_collider()
    if collider:
      building_detection_raycast.enabled = false
      return true
  
  building_detection_raycast.enabled = false
  return false

func _has_terrain_support(_position: Vector3) -> bool:
  # Use the main raycast to check if we're hitting valid ground
  if not raycast.is_colliding():
    return false
  
  var collider = raycast.get_collider()
  if not collider:
    return false
  
  # Check if we're hitting the ground/terrain (collision layer 16/17)
  var collision_layer = 0
  if collider.has_method("get_collision_layer"):
    collision_layer = collider.get_collision_layer()
  
  # Should be hitting ground (layer 17 = 16 + 1)
  return (collision_layer & 16) != 0

func _has_sufficient_clearance(target_position: Vector3) -> bool:
  # Check for clearance around the building position
  var space_state = get_world_3d().direct_space_state
  var query = PhysicsShapeQueryParameters3D.new()
  
  # Create a sphere to check clearance
  var sphere = SphereShape3D.new()
  sphere.radius = placement_clearance
  query.shape = sphere
  query.transform.origin = target_position
  query.collision_mask = 2 # Check for buildings

  return space_state.intersect_shape(query).size() == 0

func _overlaps_blueprint(target_position: Vector3) -> bool:
  var footprint := _get_preview_footprint(target_position).grow(placement_clearance)
  for child in get_children():
    if child is Entity_BuildingBlueprint and not child.is_queued_for_deletion():
      if footprint.intersects(child.footprint):
        return true
  return false


## Reserve space in the placement utility only, without any physics or navigation
## body that could block enemies while the Blueprint is under construction.
func _get_preview_footprint(target_position: Vector3) -> Rect2:
  var projected_transform := _preview.global_transform
  projected_transform.origin = target_position
  var bounds := projected_transform * _preview_bounds
  return Rect2(Vector2(bounds.position.x, bounds.position.z), Vector2(bounds.size.x, bounds.size.z))


func _get_preview_local_bounds() -> AABB:
  var mesh_bounds: Array[AABB] = []
  var meshes := _preview.find_children("*", "MeshInstance3D", true, false)
  if _preview is MeshInstance3D:
    meshes.push_front(_preview)
  var to_preview := _preview.global_transform.affine_inverse()
  for mesh: MeshInstance3D in meshes:
    if mesh.mesh:
      mesh_bounds.append((to_preview * mesh.global_transform) * mesh.get_aabb())
  if mesh_bounds.is_empty():
    return AABB()
  var bounds: AABB = mesh_bounds.pop_back()
  for box in mesh_bounds:
    bounds = bounds.merge(box)
  return bounds


func _on_building_spawn_requested(building_type: Resource_BuildingType) -> void:
  MyLogger.info("Placement", "Spawn building button pressed for: %s" % building_type.name)

  if busy:
    MyLogger.info("Placement", "Already placing a building, cancelling previous placement")
    _cancel_building_placement()

  _place_building_type = building_type
  # D-pad left/right select a slot before placement and rotate only on the next press.
  _opened_with_rotation_shortcut = Input.is_action_just_pressed("place_rotate_left", true) \
    or Input.is_action_just_pressed("place_rotate_right", true)
  _preview = building_type.preview.instantiate()
  _preview.rotate_y(_last_placement_yaw)
  MyLogger.info("Placement", "Created preview for building: %s" % building_type.name)
  add_child(_preview)
  _preview_bounds = _get_preview_local_bounds()
  var radius := building_type.base_effect_range
  if radius > 0.0:
    # Keep the indicator outside the model subtree so placement tint only affects the model.
    _range_indicator = RANGE_INDICATOR.instantiate()
    _range_indicator.name = "PlacementRangeIndicator"
    _range_indicator.scale = Vector3(radius, 1.0, radius)
    # Distinguish this coverage from the amber indicators on existing Buildings.
    var material := _range_indicator.get_surface_override_material(0).duplicate() as ShaderMaterial
    material.set_shader_parameter("albedo_color", PREVIEW_RANGE_COLOR)
    material.render_priority += 1
    _range_indicator.set_surface_override_material(0, material)
    _range_indicator.hide()
    add_child(_range_indicator)
    if building_type.is_offensive:
      _range_indicator.enable_turret_sight()
  placement_mode_entered.emit()

func _place_building() -> void:
  if not _preview:
    return
  
  # Check if placement is valid
  if _validate_placement(_preview.global_position) != BuildingPlacementStatus.NONE:
    return

  # Deduct cost
  if not CurrencyManager.spend_scrap(_place_building_type.cost):
    # This should not happen due to prior validation, but just in case
    MyLogger.error("Placement", "Cannot place building: Insufficient funds")
    return
  
  var blueprint: Entity_BuildingBlueprint = BLUEPRINT.instantiate()
  blueprint.building_type = _place_building_type
  blueprint.scrap_paid = _place_building_type.cost
  blueprint.footprint = _get_preview_footprint(_preview.global_position)
  var placement_transform := Transform3D(_preview.global_transform.basis.orthonormalized(), _preview.global_position)
  blueprint.transform = global_transform.affine_inverse() * placement_transform
  blueprint.construction_finished.connect(_complete_building.bind(blueprint), CONNECT_ONE_SHOT)
  add_child(blueprint)
  _clear_building_placement()
  blueprint_placed.emit(blueprint.building_type)


func _complete_building(blueprint: Entity_BuildingBlueprint) -> void:
  if blueprint.is_queued_for_deletion():
    return
  var building_type := blueprint.building_type
  var placement_transform := blueprint.global_transform
  var footprint := blueprint.footprint
  blueprint.queue_free()

  var building := building_type.scene.instantiate()
  assert(building is Entity_PlaceableBuilding, "Instantiated building is not an Entity_PlaceableBuilding")
  var world := get_parent_node_3d()
  assert(world != null, "BuildingPlacement needs a Node3D parent to add the Building to")
  building.building_type = building_type
  building.transform = (world.global_transform.affine_inverse() * placement_transform).scaled_local(building.scale)
  world.add_child(building)
  building.place(navigation_region)
  building.tree_exited.connect(_on_placed_building_exited, CONNECT_DEFERRED | CONNECT_ONE_SHOT)

  if busy and building is Entity_RangedBuilding:
    building.show_range_indicator()
  rebake_navigation_mesh.emit()
  StatsManager.track_building_placed(building_type.id)
  _play_construction_complete(world, footprint, placement_transform.origin.y)
  AudioManager.play_sound(audio_player, Resource_SoundEffect.SoundEffect.BUILDING_COMPLETE)
  building_placed.emit()


func _play_construction_complete(world: Node3D, footprint: Rect2, ground_height: float) -> void:
  var puff := CONSTRUCTION_COMPLETE.instantiate() as Effect_ConstructionComplete
  puff.footprint_size = footprint.size
  var center := footprint.get_center()
  # The footprint is a world-aligned XZ rectangle, even when the Building is rotated.
  var puff_transform := Transform3D(Basis.IDENTITY, Vector3(center.x, ground_height, center.y))
  puff.transform = world.global_transform.affine_inverse() * puff_transform
  world.add_child(puff)


func _on_game_state_changed(state: GameManager.GameState) -> void:
  if _customizer_was_open and state == GameManager.GameState.PLAYING:
    # Input can still report a consumed Escape as just pressed after the modal closes.
    _ignore_customizer_input_through_frame = Engine.get_process_frames() + 1
  _customizer_was_open = state == GameManager.GameState.IN_HOTBAR_CUSTOMIZER
  if state == GameManager.GameState.GAME_OVER:
    for child in get_children():
      if child is Entity_BuildingBlueprint:
        child.discard()


func _on_placed_building_exited() -> void:
  # Wait for queued deletion of both the Building and its navigation obstacle before baking.
  if is_inside_tree():
    rebake_navigation_mesh.emit()


func _cancel_building_placement() -> void:
  _clear_building_placement()
  AudioManager.play_sound(audio_player, Resource_SoundEffect.SoundEffect.UI_CANCEL)

func _clear_building_placement() -> void:
  if _preview:
    _preview.queue_free()
    _preview = null
  if _range_indicator:
    remove_child(_range_indicator)
    _range_indicator.queue_free()
    _range_indicator = null
  _place_building_type = null
  placement_mode_exited.emit()
  _last_placement_status = BuildingPlacementStatus.NONE

func _update_visual_feedback(target_position: Vector3) -> void:
  if not _preview:
    return

  # Only update if we have valid materials
  if not valid_placement_material or not invalid_placement_material:
    return

  _last_placement_status = _validate_placement(target_position)
  var is_valid = _last_placement_status == BuildingPlacementStatus.NONE
  var material = valid_placement_material if is_valid else invalid_placement_material
  
  _set_preview_material(material)

## Sets a material override for all meshes in the placement preview node.
## 
## @param material The Material to apply as an override to all preview mesh surfaces.
func _set_preview_material(material: Material) -> void:
  if _preview == null:
    MyLogger.warn("Placement", "Cannot set preview material - no preview node available")
    return

  for node in _preview.find_children("*", "MeshInstance3D"):
    if node is MeshInstance3D and node.mesh != null:
      var surface_count = node.mesh.get_surface_count()
      for i in range(surface_count):
        node.set_surface_override_material(i, material)
