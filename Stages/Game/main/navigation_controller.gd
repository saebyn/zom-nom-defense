extends Node
class_name Main_NavigationController

## NavigationController
##
## Rebuild navigation at Scenario startup and when a Building changes the walkable area.

@export var ui: MainUI ## Reference to main UI to send updates on bounding box
@export var navigation_region: NavigationRegion3D

## Tracks whether a rebake coroutine is already in progress to prevent overlapping bakes.
var _rebake_in_progress: bool = false
## Tracks whether a rebake was requested while one was already in progress.
var _rebake_queued: bool = false


func watch_scenario_buildings(scenario: Node3D) -> void:
  # The placement system already watches player-built Buildings. Fences and gates
  # authored in a Scenario bypass placement, so listen for their removal here.
  for source in get_tree().get_nodes_in_group("navigation_mesh_source_group"):
    if source is Entity_Building and scenario.is_ancestor_of(source):
      source.tree_exited.connect(rebake_navigation_mesh, CONNECT_DEFERRED | CONNECT_ONE_SHOT)


func rebake_navigation_mesh() -> void:
  if not is_inside_tree():
    return
  if _rebake_in_progress:
    # Queue one additional bake for after the current one finishes
    _rebake_queued = true
    MyLogger.debug("Navigation", "Rebake requested while one is in progress; queuing.")
    return

  _rebake_in_progress = true
  _rebake_queued = false

  MyLogger.info("Navigation", "Rebaking navigation mesh...")
  if navigation_region and navigation_region.navigation_mesh:
    if navigation_region.is_baking():
      MyLogger.debug("Navigation", "Navigation mesh is already baking, waiting...")
      await navigation_region.bake_finished

    navigation_region.bake_navigation_mesh()
    await navigation_region.bake_finished
    MyLogger.info("Navigation", "Navigation mesh rebaked!")

  _rebake_in_progress = false

  if _rebake_queued:
    _rebake_queued = false
    rebake_navigation_mesh()


func prepare_initial_navigation() -> bool:
  if not navigation_region or not navigation_region.navigation_mesh:
    return false
  await rebake_navigation_mesh()
  if navigation_region.navigation_mesh.get_polygon_count() == 0:
    return false

  # The bake can finish before the server has published the new region to path queries.
  var map := navigation_region.get_navigation_map()
  var deadline := Time.get_ticks_msec() + 10000
  while is_inside_tree() and Time.get_ticks_msec() < deadline:
    if NavigationServer3D.map_get_iteration_id(map) > 0:
      var owner_rid := NavigationServer3D.map_get_closest_point_owner(map, navigation_region.global_position)
      if owner_rid == navigation_region.get_rid():
        return true
    await get_tree().physics_frame
  return false
