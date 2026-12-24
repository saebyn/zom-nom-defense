extends Node3D
class_name Component_Targeting

const MELEE_BLOCKERS := 1 | 2 | 16 | 32 # World geometry, Ground and Buildings.
const MELEE_HEIGHT := Vector3.UP * 0.9
const MELEE_HALF_ANGLE := PI / 4.0
const SHELTERED_SURVIVORS := &"sheltered_survivors"

enum TargetPreference {
  RANDOM_SURVIVOR,
  NEAREST_THREAT,
  NEAREST_SURVIVOR,
  LOWEST_HEALTH_SURVIVOR,
  NEAREST_BUILDING,
  RECENT_ATTACKER,
  LOWEST_HEALTH_THREAT,
  BLOCKING_BUILDING,
}

@export var target_preferences: Array[TargetPreference] = [TargetPreference.RANDOM_SURVIVOR]
@export var survivor_group: String = "survivors"
@export var building_group: String = "buildings"
@export var attack: Component_Attack
@export var navigation_agent: NavigationAgent3D
@export var retarget_interval: float = 0.5
@export var reachable_distance_tolerance: float = 1.0

## The next swing can face a different entity from the one we are walking toward.
var attack_target: Node3D
var _navigation_target: Node3D
var _time_to_retarget := 0.0

var hunger_radius: float:
  get:
    return get_parent().hunger_radius

var target_attack_range: float:
  get:
    return get_parent().target_attack_range

var building_attack_range: float:
  get:
    return get_parent().building_attack_range


func _ready() -> void:
  attack.hit_filter = _can_hit_target


func _physics_process(delta: float) -> void:
  if NavigationServer3D.map_get_iteration_id(navigation_agent.get_navigation_map()) == 0:
    return

  _time_to_retarget -= delta
  var needs_target := not is_instance_valid(_navigation_target) or _navigation_target.is_queued_for_deletion()
  if _time_to_retarget <= 0.0 or needs_target:
    _navigation_target = _choose_navigation_target()
    _time_to_retarget = retarget_interval
    if not _navigation_target:
      navigation_agent.target_position = global_position
      attack_target = null
      return

  # The first destination can be the origin, the agent's default position.
  if needs_target or navigation_agent.target_position != _navigation_target.global_position:
    navigation_agent.target_position = _navigation_target.global_position

  # The Attack Component owns the committed swing, including its impact check.
  if not attack.is_ready:
    attack_target = null
    return
  attack_target = _choose_attack_target()
  if attack_target and _is_facing(attack_target):
    attack.perform_attack(attack_target)


func _choose_navigation_target() -> Node3D:
  var fallback: Node3D
  for preference in target_preferences:
    for candidate in _ranked_candidates(preference):
      if _is_target_reachable(candidate):
        return candidate
      # If everything is enclosed, approach the edge of the path and attack the
      # Building in the way. Hunger only overrides threats for reachable Survivors.
      if not fallback and preference != TargetPreference.NEAREST_SURVIVOR:
        fallback = candidate
  return fallback


func _ranked_candidates(preference: TargetPreference) -> Array[Node3D]:
  var candidates: Array[Node3D] = []
  var group := building_group if preference == TargetPreference.NEAREST_THREAT else survivor_group
  for candidate: Node3D in get_tree().get_nodes_in_group(group):
    if candidate.is_queued_for_deletion():
      continue
    match preference:
      TargetPreference.NEAREST_SURVIVOR:
        if _within_hunger_radius(candidate):
          candidates.append(candidate)
      TargetPreference.NEAREST_THREAT:
        if candidate.has_method("can_hit_target") and candidate.can_hit_target(get_parent()):
          candidates.append(candidate)
      TargetPreference.RANDOM_SURVIVOR:
        candidates.append(candidate)

  if preference == TargetPreference.RANDOM_SURVIVOR:
    candidates.shuffle()
    # Keep a random choice until a higher priority or an obstruction displaces it.
    if is_instance_valid(_navigation_target) and candidates.has(_navigation_target):
      candidates.erase(_navigation_target)
      candidates.push_front(_navigation_target)
  else:
    candidates.sort_custom(_sort_by_distance_to_self)
  return candidates


func _within_hunger_radius(survivor: Node3D) -> bool:
  # Keep approaching a sheltered Survivor, but allow attacks on nearby Buildings.
  return not survivor.is_in_group(SHELTERED_SURVIVORS) \
    and global_position.distance_to(survivor.global_position) <= hunger_radius


func _is_target_reachable(target: Node3D) -> bool:
  if _in_reach(target):
    return true

  var map := navigation_agent.get_navigation_map()
  var path := NavigationServer3D.map_get_path(map, global_position, target.global_position, true)
  if path.is_empty():
    return false

  var tolerance := navigation_agent.target_desired_distance + reachable_distance_tolerance
  return path[-1].distance_to(target.global_position) <= tolerance


func _get_attack_range_for_target(target: Node3D) -> float:
  return building_attack_range if target.is_in_group(building_group) else target_attack_range


func _can_hit_target(target: Node3D, is_splash := false) -> bool:
  return _in_reach(target, is_splash) and _is_facing(target, is_splash)


func _is_facing(target: Node3D, is_splash := false) -> bool:
  var offset := target.global_position - global_position
  offset.y = 0.0
  var half_angle := PI / 2.0 if is_splash else MELEE_HALF_ANGLE
  return global_basis.z.angle_to(offset) <= half_angle


func _in_reach(target: Node3D, is_splash := false) -> bool:
  if not target.is_inside_tree() or target.is_queued_for_deletion():
    return false
  if target.is_in_group(SHELTERED_SURVIVORS):
    return false
  # Splash uses the Attack Effect radius around the impact.
  if not is_splash and global_position.distance_to(target.global_position) > _get_attack_range_for_target(target):
    return false
  return _melee_blocker(target) == null


func _melee_blocker(target: Node3D) -> Node3D:
  var query := PhysicsRayQueryParameters3D.create(
    global_position + MELEE_HEIGHT, target.global_position + MELEE_HEIGHT, MELEE_BLOCKERS)
  var hit := get_world_3d().direct_space_state.intersect_ray(query)
  # A Survivor's HoverBody belongs to the Survivor; a Building is its own collider.
  if hit.is_empty() or hit.collider == target or target.is_ancestor_of(hit.collider):
    return null
  return hit.collider


func _sort_by_distance_to_self(a: Node3D, b: Node3D) -> bool:
  return global_position.distance_squared_to(a.global_position) < global_position.distance_squared_to(b.global_position)


func _nearest_in_reach(group: String, reach: float) -> Node3D:
  var nearest: Node3D
  for candidate: Node3D in get_tree().get_nodes_in_group(group):
    var distance := global_position.distance_to(candidate.global_position)
    if distance <= reach and _in_reach(candidate):
      reach = distance
      nearest = candidate
  return nearest


func _choose_attack_target() -> Node3D:
  # A Survivor can enter melee reach between navigation updates, from any direction.
  var survivor := _nearest_in_reach(survivor_group, minf(target_attack_range, hunger_radius))
  if survivor:
    return survivor

  if _navigation_target.is_in_group(survivor_group) and _within_hunger_radius(_navigation_target):
    # Don't stop for unrelated Buildings or for cover we can walk around.
    var blocker := _melee_blocker(_navigation_target)
    if blocker and blocker.is_in_group(building_group) and not _has_detour() and _in_reach(blocker):
      return blocker
    return null

  if _in_reach(_navigation_target):
    return _navigation_target
  return _nearest_in_reach(building_group, building_attack_range)


func _has_detour() -> bool:
  if not navigation_agent.is_target_reachable():
    return false
  var last_index := navigation_agent.get_current_navigation_path().size() - 1
  return navigation_agent.get_current_navigation_path_index() < last_index
