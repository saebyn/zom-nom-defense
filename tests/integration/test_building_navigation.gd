extends GutTest

const WALL_TYPE := preload("res://Config/Buildings/wall.tres")
const PLACEMENT_SCENE := preload("res://Utilities/Placement/building_placement/building_placement.tscn")

var _initial_scrap: int
var _initial_buildings_placed_total: int
var _initial_buildings_placed_by_type: Dictionary


func before_each() -> void:
  _initial_scrap = CurrencyManager.current_scrap
  _initial_buildings_placed_total = StatsManager.buildings_placed_total
  _initial_buildings_placed_by_type = StatsManager.buildings_placed_by_type.duplicate()


func after_each() -> void:
  CurrencyManager.current_scrap = _initial_scrap
  StatsManager.buildings_placed_total = _initial_buildings_placed_total
  StatsManager.buildings_placed_by_type = _initial_buildings_placed_by_type


func test_short_buildings_block_their_centers_but_leave_room_to_pass() -> void:
  var viewport := SubViewport.new()
  viewport.own_world_3d = true
  add_child_autofree(viewport)
  var world := Node3D.new()
  viewport.add_child(world)
  _add_floor(world)
  var main := preload("res://Stages/Game/main/main.tscn").instantiate()
  var region: NavigationRegion3D = main.get_node("NavigationRegion3D")
  main.remove_child(region)
  main.free()
  world.add_child(region)
  var centers := [Vector3(-5, 0, 0), Vector3.ZERO, Vector3(5, 0, 0)]
  var types := ["turret", "electric_fence", "attack_speed_beacon"]
  for i in types.size():
    var building_type: Resource_BuildingType = load("res://Config/Buildings/%s.tres" % types[i])
    var building: Entity_PlaceableBuilding = building_type.scene.instantiate()
    building.building_type = building_type
    building.position = centers[i]
    world.add_child(building)
    building.place(region)
  region.bake_navigation_mesh(false)
  await wait_physics_frames(4)
  for i in centers.size():
    assert_gt(_horizontal_gap(region, centers[i]), 0.5, types[i])
  assert_lt(_horizontal_gap(region, centers[2] + Vector3.BACK * 1.6), 0.1,
    "The narrow Beacon leaves a path beyond its physical depth and the Enemy radius")


func test_initial_test_scenario_paths_reach_the_survivor_before_building() -> void:
  var viewport := SubViewport.new()
  viewport.own_world_3d = true
  add_child_autofree(viewport)
  var main := preload("res://Stages/Game/main/main.tscn").instantiate()
  var region: NavigationRegion3D = main.get_node("NavigationRegion3D")
  main.remove_child(region)
  main.free()
  viewport.add_child(region)
  var scenario := preload("res://Stages/Scenarios/scenario_test.tscn").instantiate()
  var survivor: Vector3 = scenario.get_node("Survivor1").position
  var area: MeshInstance3D = scenario.enemy_spawner.spawn_areas[0]
  var bounds := area.transform * area.get_aabb()
  # Keep the authored geometry without starting a Wave or assigning a Survivor profile.
  scenario.set_script(null)
  scenario.get_node("System_EnemySpawner").free()
  scenario.get_node("Survivor1").free()
  viewport.add_child(scenario)
  var navigation := Main_NavigationController.new()
  navigation.navigation_region = region
  viewport.add_child(navigation)
  assert_true(await navigation.prepare_initial_navigation())

  # Check both nearby debug spawns and the furthest reaches of the Wave spawn area.
  for spawn in [survivor + Vector3.FORWARD * 7.0, survivor + Vector3.FORWARD * 72.0,
      bounds.position, bounds.end]:
    var path := NavigationServer3D.map_get_path(region.get_navigation_map(), spawn, survivor, true)
    assert_false(path.is_empty())
    if not path.is_empty():
      assert_lt(path[0].distance_to(spawn), 1.0, "Path should start at the Enemy at %v" % spawn)
      assert_lt(path[-1].distance_to(survivor), 0.5, "Path should end at the Survivor")


func test_pool_party_survivors_are_reachable_after_a_fence_breach() -> void:
  var viewport := SubViewport.new()
  viewport.size = Vector2i(1280, 720)
  viewport.own_world_3d = true
  add_child_autofree(viewport)
  var main := preload("res://Stages/Game/main/main.tscn").instantiate()
  var region: NavigationRegion3D = main.get_node("NavigationRegion3D")
  var rig: Main_CameraController = main.get_node("CameraRig")
  main.remove_child(rig)
  main.remove_child(region)
  main.free()
  viewport.add_child(region)
  var scenario := preload("res://Stages/Scenarios/scenario_pool_party.tscn").instantiate()
  viewport.add_child(rig)
  rig.input_enabled = false
  rig.position = scenario.initial_camera_focus.position
  rig.position.y = 0.0
  var approaches: Array[Vector3] = []
  for area in scenario.enemy_spawner.spawn_areas:
    var surface: Transform3D = scenario.enemy_spawner.transform * area.transform
    approaches.append(surface.origin)
    for corner in 8:
      var point: Vector3 = surface * area.get_aabb().get_endpoint(corner)
      assert_false(rig.camera.is_position_in_frustum(point), "%s should spawn outside the opening view" % area.name)
  scenario.set_script(null)
  scenario.get_node("System_EnemySpawner").free()
  scenario.get_node("MainHouseYard/Fence/Building9").free()
  viewport.add_child(scenario)
  await wait_physics_frames(2)
  var navigation := Main_NavigationController.new()
  navigation.navigation_region = region
  viewport.add_child(navigation)
  assert_true(await navigation.prepare_initial_navigation())
  # Godot may warn once when reading the Pool's CSG for the first bake.
  for error in get_errors():
    if error.contains_text("Source geometry parsing"):
      assert_engine_error("Source geometry parsing")
  var map := region.get_navigation_map()
  var fence := scenario.get_node("MainHouseYard/Fence").get_children()
  assert_false(approaches.is_empty())
  for spawn in approaches:
    _assert_yard_approach(map, spawn, fence)
    for survivor in scenario.get_children():
      if not survivor.is_in_group("survivors"):
        continue
      var path := NavigationServer3D.map_get_path(map, spawn, survivor.global_position, true)
      assert_false(path.is_empty())
      if not path.is_empty():
        assert_lt(path[-1].distance_to(survivor.global_position), 1.5, survivor.name)

  var enemy: CharacterBody3D = preload("res://Entities/Enemies/Templates/base_enemy/enemy.tscn").instantiate()
  var threshold: Node3D = scenario.get_node("MainHouse/House/House/Floors/Floor_Threshold_1")
  enemy.position = threshold.to_global(Vector3(-2, 0.2, 0))
  viewport.add_child(enemy)
  var motion := threshold.global_basis * (Vector3.RIGHT * 4.0)
  assert_false(enemy.test_move(enemy.global_transform, motion, null, enemy.safe_margin),
    "An Enemy must physically fit through the back door on the route inside")


func _assert_yard_approach(map: RID, spawn: Vector3, fence: Array[Node]) -> void:
  var zombie := preload("res://Config/Enemies/basic_zombie.tres")
  var nearest: Node3D = fence[0]
  for section in fence:
    if spawn.distance_to(section.global_position) < spawn.distance_to(nearest.global_position):
      nearest = section
  # Measure the direct approach before any detour to a specific Survivor.
  # The fence center can snap to the inside, so aim just outside it.
  var approach := nearest.global_position.move_toward(spawn, 1.5)
  var route := NavigationServer3D.map_get_path(map, spawn, approach, true)
  assert_false(route.is_empty())
  if route.is_empty():
    return
  assert_lt(route[0].distance_to(spawn), 1.0, "Spawn on walkable ground at %v" % spawn)
  assert_lt(route[-1].distance_to(nearest.global_position), zombie.building_attack_range)


func test_scenario_fences_and_gates_reopen_when_destroyed() -> void:
  var viewport := SubViewport.new()
  viewport.own_world_3d = true
  add_child_autofree(viewport)
  var main := preload("res://Stages/Game/main/main.tscn").instantiate()
  var region: NavigationRegion3D = main.get_node("NavigationRegion3D")
  main.remove_child(region)
  main.free()
  viewport.add_child(region)
  var navigation := Main_NavigationController.new()
  navigation.navigation_region = region
  viewport.add_child(navigation)
  # Preserve the real placement relative to the pool ground and navigation grid.
  var scenario := preload("res://Stages/Scenarios/scenario_pool_party.tscn").instantiate()
  var fence: Node3D = scenario.get_node("MainHouseYard/Fence")
  var floor_body: StaticBody3D = scenario.get_node("landscape/StaticBody3D")
  fence.get_parent().remove_child(fence)
  floor_body.get_parent().remove_child(floor_body)
  scenario.free()
  viewport.add_child(floor_body)
  viewport.add_child(fence)
  navigation.watch_scenario_buildings(fence)
  assert_true(await navigation.prepare_initial_navigation())
  for part in ["Building9/CollisionShape3D_Left", "Building14/CollisionShape3D"]:
    var shape: CollisionShape3D = fence.get_node(part)
    var center := shape.global_position
    var building: Entity_Building = shape.get_parent()
    assert_gt(_horizontal_gap(region, center), 0.25, part)
    building.health.take_damage(building.health.hitpoints)
    assert_true(await wait_until(region.is_baking, 1.0), "Breach requests a bake immediately")
    assert_true(await wait_for_signal(region.bake_finished, 15.0))
    assert_true(await wait_until(func(): return _horizontal_gap(region, center) < 0.1, 1.0))


func test_first_rebake_reopens_the_building_footprint(
  action = use_parameters(["right-click", "lethal damage"])
) -> void:
  var viewport := SubViewport.new()
  viewport.size = Vector2i(640, 480)
  viewport.own_world_3d = true
  add_child_autofree(viewport)
  var world := Node3D.new()
  viewport.add_child(world)

  var camera := Camera3D.new()
  camera.position.y = 10.0
  camera.rotation.x = -PI / 2.0
  world.add_child(camera)
  camera.make_current()
  _add_floor(world)

  var region := NavigationRegion3D.new()
  region.navigation_mesh = NavigationMesh.new()
  region.navigation_mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
  region.navigation_mesh.geometry_collision_mask = 48 # Terrain and Building bake layers.
  region.navigation_mesh.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
  world.add_child(region)
  NavigationServer3D.map_set_use_async_iterations(region.get_navigation_map(), false)

  var navigation := Main_NavigationController.new()
  navigation.navigation_region = region
  world.add_child(navigation)

  var placement: Utility_BuildingPlacement = PLACEMENT_SCENE.instantiate()
  placement.navigation_region = region
  placement.camera = camera
  placement.audio_player = AudioStreamPlayer.new()
  placement.add_child(placement.audio_player)
  world.add_child(placement)
  placement.rebake_navigation_mesh.connect(navigation.rebake_navigation_mesh)

  var player_input := Main_PlayerInputController.new()
  player_input.building_placement = placement
  player_input.camera = camera
  world.add_child(player_input)

  var footprint := Vector3(0.5, 0.0, 0.0)
  var click_position := camera.unproject_position(footprint)
  var wall: Resource_BuildingType = WALL_TYPE.duplicate()
  wall.build_time = 0.4
  CurrencyManager.current_scrap = 2 * wall.cost
  watch_signals(placement)
  placement._on_building_spawn_requested(wall)
  var motion := InputEventMouseMotion.new()
  motion.position = click_position
  viewport.push_input(motion, true)
  await wait_physics_frames(3)
  placement._place_building()
  var blueprint := get_tree().get_first_node_in_group(Entity_BuildingBlueprint.GROUP) as Entity_BuildingBlueprint
  assert_not_null(blueprint)
  if not blueprint:
    return
  assert_signal_not_emitted(placement, "rebake_navigation_mesh", "The Blueprint does not change navigation")
  assert_false(blueprint.is_in_group("buildings"), "Enemies should not target a Blueprint")

  # This placement center is outside the Blueprint, but the new wall would overlap it.
  placement._on_building_spawn_requested(wall)
  var overlap_position := footprint + Vector3(1.25, 0.0, 0.0)
  placement._preview.global_position = overlap_position
  assert_eq(placement._validate_placement(overlap_position),
    Utility_BuildingPlacement.BuildingPlacementStatus.BUILDING_COLLISION)
  placement._place_building()
  assert_true(placement.busy, "An overlapping placement should be rejected")
  assert_eq(CurrencyManager.current_scrap, wall.cost, "Rejected placement should not cost Scrap")
  placement._cancel_building_placement()

  var placement_baked: bool = await wait_for_signal(region.bake_finished, 2.0)
  assert_true(placement_baked, "Blueprint completion should trigger a bake")
  if not placement_baked:
    return
  await wait_physics_frames(3)
  assert_gt(_horizontal_gap(region, footprint), 0.5, "The placed Building should block its footprint")

  var building: Entity_PlaceableBuilding
  for child in world.get_children():
    if child is Entity_PlaceableBuilding:
      building = child
      break
  assert_not_null(building, "Placement should create a Building")
  if not building:
    return

  if action == "right-click":
    var click := InputEventMouseButton.new()
    click.button_index = MOUSE_BUTTON_RIGHT
    click.position = click_position
    click.pressed = true
    viewport.push_input(click, true)
  else:
    building.health.take_damage(building.health.hitpoints)

  var removal_baked: bool = await wait_for_signal(region.bake_finished, 2.0)
  assert_false(is_instance_valid(building), "The Building should leave the scene")
  assert_true(removal_baked, "Removal should trigger a bake")
  if not removal_baked:
    return
  await wait_physics_frames(3)
  assert_lt(_horizontal_gap(region, footprint), 0.1, "The first bake should reopen the Building's footprint")


func _add_floor(world: Node3D) -> void:
  var floor_body := StaticBody3D.new()
  floor_body.collision_layer = 16
  floor_body.position.y = -0.05
  floor_body.add_to_group("navigation_mesh_source_group")
  var floor_collision := CollisionShape3D.new()
  var floor_shape := BoxShape3D.new()
  floor_shape.size = Vector3(20.0, 0.1, 20.0)
  floor_collision.shape = floor_shape
  floor_body.add_child(floor_collision)
  world.add_child(floor_body)


func _horizontal_gap(region: NavigationRegion3D, position: Vector3) -> float:
  var closest := NavigationServer3D.map_get_closest_point(region.get_navigation_map(), position)
  return Vector2(closest.x - position.x, closest.z - position.z).length()
