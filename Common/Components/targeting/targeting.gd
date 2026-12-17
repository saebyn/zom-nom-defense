extends Node3D
class_name Component_Targeting

const MELEE_BLOCKERS := 1 | 2 | 16 | 32 # World geometry, Ground and Buildings.
const MELEE_HEIGHT := Vector3.UP * 0.9
const MELEE_HALF_ANGLE := PI / 4.0

enum TargetPreference {
  RANDOM_SURVIVOR,
  NEAREST_THREAT,
  NEAREST_SURVIVOR,
  LOWEST_HEALTH_SURVIVOR,
  NEAREST_BUILDING,
  RECENT_ATTACKER,
  LOWEST_HEALTH_THREAT,
  # Future home for fallback blocker targeting when the preferred target is unreachable.
  BLOCKING_BUILDING,
}

@export var target_preferences: Array[TargetPreference] = [TargetPreference.RANDOM_SURVIVOR]
@export var survivor_group: String = "survivors"
@export var building_group: String = "buildings"
@export var attack: Component_Attack
@export var navigation_agent: NavigationAgent3D
@export var retarget_interval: float = 0.5
@export var reachable_distance_tolerance: float = 1.0

var current_target: Node3D = null
var fallback_building_target: Node3D = null # Used when direct path to target is blocked
var retarget_timer: Timer

var building_attack_range: float:
  get:
    return get_parent().building_attack_range if get_parent() else 0.0

var target_attack_range: float:
  get:
    return get_parent().target_attack_range if get_parent() else 0.0

func _ready() -> void:
  attack.hit_filter = _can_hit_target
  retarget_timer = Timer.new()
  retarget_timer.name = "RetargetTimer"
  retarget_timer.wait_time = retarget_interval
  retarget_timer.timeout.connect(_refresh_target)
  add_child(retarget_timer)

  # Make sure to not await during _ready.
  _actor_setup.call_deferred()

func _actor_setup():
  # Wait for the first physics frame so the NavigationServer can sync.
  await get_tree().physics_frame

  # Now that the navigation map is no longer empty, set the movement target.
  _refresh_target()

  # Check if we need fallback pathfinding
  _check_and_set_fallback_target()

  retarget_timer.start()

func _physics_process(_delta: float) -> void:
  if not is_instance_valid(current_target):
    _refresh_target()
    if not is_instance_valid(current_target):
      return

  if not is_instance_valid(fallback_building_target):
    var destination := current_target.global_position
    if navigation_agent.target_position != destination or navigation_agent.is_navigation_finished():
      navigation_agent.set_target_position(destination)
    _check_and_set_fallback_target()

  if attack.is_ready:
    _attack_target()


func _refresh_target() -> void:
  if _try_refresh_target(true):
    return

  if _try_refresh_target(false):
    return

  _clear_current_target()


func _try_refresh_target(require_reachable: bool) -> bool:
  for target_preference in target_preferences:
    if _current_target_matches_preference(target_preference):
      if not require_reachable or _is_target_reachable(current_target):
        _set_current_target(current_target)
        return true

    var next_target := _find_best_target_for_preference(target_preference, require_reachable)
    if next_target:
      _set_current_target(next_target)
      return true

  return false


func _find_best_target_for_preference(target_preference: TargetPreference, require_reachable: bool) -> Node3D:
  var candidates := _get_candidates_for_preference(target_preference)

  if require_reachable:
    candidates = _filter_reachable(candidates)

  if candidates.is_empty():
    return null

  _rank_candidates_for_preference(candidates, target_preference)
  return candidates[0]


func _get_candidates_for_preference(target_preference: TargetPreference) -> Array[Node3D]:
  match target_preference:
    TargetPreference.RANDOM_SURVIVOR:
      return _get_survivors()
    TargetPreference.NEAREST_THREAT:
      return _get_threats()

  return []


func _filter_reachable(candidates: Array[Node3D]) -> Array[Node3D]:
  var reachable_candidates: Array[Node3D] = []

  for candidate in candidates:
    if _is_target_reachable(candidate):
      reachable_candidates.append(candidate)

  return reachable_candidates


func _rank_candidates_for_preference(candidates: Array[Node3D], target_preference: TargetPreference) -> void:
  match target_preference:
    TargetPreference.RANDOM_SURVIVOR:
      candidates.shuffle()
    TargetPreference.NEAREST_THREAT:
      candidates.sort_custom(_sort_by_distance_to_self)


func _get_survivors() -> Array[Node3D]:
  var targets: Array[Node3D] = []

  for node in get_tree().get_nodes_in_group(survivor_group):
    var target_node := node as Node3D
    if target_node != null and is_instance_valid(target_node):
      targets.append(target_node)

  return targets


func _get_threats() -> Array[Node3D]:
  var targets: Array[Node3D] = []

  for node in get_tree().get_nodes_in_group(building_group):
    var target_node := node as Node3D
    if target_node != null and _target_matches_preference(target_node, TargetPreference.NEAREST_THREAT):
      targets.append(target_node)

  return targets


func _current_target_matches_preference(target_preference: TargetPreference) -> bool:
  return current_target \
    and is_instance_valid(current_target) \
    and _target_matches_preference(current_target, target_preference)


func _target_matches_preference(target: Node3D, target_preference: TargetPreference) -> bool:
  if not target or not is_instance_valid(target):
    return false

  match target_preference:
    TargetPreference.RANDOM_SURVIVOR:
      return target.is_in_group(survivor_group)
    TargetPreference.NEAREST_THREAT:
      var actor := get_parent() as Node3D
      return target.is_in_group(building_group) \
        and actor != null \
        and target.has_method("can_hit_target") \
        and target.can_hit_target(actor)

  return false


func _is_target_reachable(target: Node3D) -> bool:
  if not target or not is_instance_valid(target):
    return false

  var map := navigation_agent.get_navigation_map()
  if NavigationServer3D.map_get_iteration_id(map) == 0:
    return false

  var path := NavigationServer3D.map_get_path(map, global_position, target.global_position, true)
  if path.is_empty():
    return false

  var final_path_position: Vector3 = path[path.size() - 1]
  return final_path_position.distance_to(target.global_position) <= navigation_agent.target_desired_distance + reachable_distance_tolerance


func _set_current_target(target: Node3D) -> void:
  var changed := current_target != target
  current_target = target
  fallback_building_target = null
  navigation_agent.set_target_position(current_target.global_position)

  if changed:
    MyLogger.info("Component_Targeting", "Chose new target: %s" % current_target.name)


func _clear_current_target() -> void:
  if current_target:
    MyLogger.trace("Component_Targeting", "No targets available.")

  current_target = null
  fallback_building_target = null
  attack.cancel()
  # No targets available, stop the agent.
  navigation_agent.set_target_position(global_position)


func _get_attack_range_for_target(target: Node3D) -> float:
  if target and is_instance_valid(target) and target.is_in_group(building_group):
    return building_attack_range

  return target_attack_range


func _can_hit_target(target: Node3D, is_splash := false) -> bool:
  if not target.is_inside_tree() or target.is_queued_for_deletion():
    return false
  var offset := target.global_position - global_position
  # Splash uses the Attack Effect radius around the impact, but cannot reach behind the Enemy.
  if not is_splash and offset.length() > _get_attack_range_for_target(target):
    return false
  offset.y = 0.0
  var half_angle := PI / 2.0 if is_splash else MELEE_HALF_ANGLE
  if global_basis.z.angle_to(offset) > half_angle:
    return false

  var query := PhysicsRayQueryParameters3D.create(
    global_position + MELEE_HEIGHT, target.global_position + MELEE_HEIGHT, MELEE_BLOCKERS)
  var hit := get_world_3d().direct_space_state.intersect_ray(query)
  # A Survivor's HoverBody belongs to the Survivor; a Building is its own collider.
  return hit.is_empty() or hit.collider == target or target.is_ancestor_of(hit.collider)


func _sort_by_distance_to_self(a: Node3D, b: Node3D) -> bool:
  var dist_a := global_position.distance_to(a.global_position)
  var dist_b := global_position.distance_to(b.global_position)
  if dist_a < dist_b:
    return true
  else:
    return false

func _find_nearest_building_in_range() -> Node3D:
  var buildings := get_tree().get_nodes_in_group(building_group)
  var nearest_building: Node3D = null
  var nearest_distance := INF
  
  for building in buildings:
    if not building or not is_instance_valid(building):
      continue
      
    var distance := global_position.distance_to(building.global_position)
    if distance <= building_attack_range and distance < nearest_distance and _can_hit_target(building):
      nearest_distance = distance
      nearest_building = building
  
  return nearest_building


func _find_building_closest_to_target() -> Node3D:
  """Find the building that is closest to the current target.
  This is used as a fallback when the zombie cannot path directly to the target."""
  if not current_target:
    return null
  
  var buildings := get_tree().get_nodes_in_group(building_group)
  if buildings.is_empty():
    return null
  
  var closest_building: Node3D = null
  var closest_distance: float = INF
  
  for building in buildings:
    if not building or not is_instance_valid(building):
      continue
    
    var distance_to_target: float = building.global_position.distance_to(current_target.global_position)
    if distance_to_target < closest_distance:
      closest_distance = distance_to_target
      closest_building = building
  
  return closest_building


func _check_and_set_fallback_target() -> void:
  """Check if the enemy can reach the target. If not, find a building to attack."""
  if not current_target or not is_instance_valid(current_target):
    return
  
  # Wait for navigation to calculate path
  await get_tree().physics_frame
  
  # Check if the path is valid/reachable
  if navigation_agent.is_target_reachable():
    # Path is fine, clear any fallback
    fallback_building_target = null
    MyLogger.trace("Component_Targeting", "Path to target is reachable")
  else:
    # Path is blocked, find building to attack
    MyLogger.info("Component_Targeting", "Cannot reach target, searching for blocking building")
    var blocking_building = _find_building_closest_to_target()
    
    if blocking_building:
      fallback_building_target = blocking_building
      navigation_agent.set_target_position(blocking_building.global_position)
      MyLogger.info("Component_Targeting", "Found blocking building, switching to fallback target")
    else:
      MyLogger.warn("Component_Targeting", "No path to target and no buildings found to attack!")


func _attack_target() -> void:
  if is_instance_valid(fallback_building_target) and _can_hit_target(fallback_building_target):
    attack.perform_attack(fallback_building_target)
  elif _can_hit_target(current_target):
    attack.perform_attack(current_target)
  else:
    var nearby_building := _find_nearest_building_in_range()
    if nearby_building:
      attack.perform_attack(nearby_building)
