extends GutTest

const WALL_TYPE := preload("res://Config/Buildings/wall.tres")
const TURRET_TYPE := preload("res://Config/Buildings/turret.tres")

class TestBuildingPlacement extends Utility_BuildingPlacement:
  func _validate_placement(_target_position: Vector3) -> BuildingPlacementStatus:
    return BuildingPlacementStatus.NONE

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


func test_placed_building_keeps_preview_position_and_rotation() -> void:
  var world := Node3D.new()
  world.position = Vector3(12.0, 0.0, -8.0)
  world.rotation.y = PI / 4.0
  add_child_autofree(world)
  var placement := _make_placement(world)

  var building_type: Resource_BuildingType = WALL_TYPE.duplicate()
  building_type.cost = 1
  CurrencyManager.current_scrap = building_type.cost
  placement._on_building_spawn_requested(building_type)
  placement._preview.global_position = Vector3(3.0, 0.0, -4.0)
  placement._preview.global_rotation = Vector3(0.0, PI / 2.0, 0.0)
  var expected_transform := placement._preview.global_transform

  placement._place_building()

  var placed_building := _get_placed_building(world)
  assert_not_null(placed_building, "Placement should add the permanent building to the world")
  if placed_building:
    assert_true(
      placed_building.global_position.is_equal_approx(expected_transform.origin),
      "Placed building should keep the preview's global position"
    )
    assert_true(
      placed_building.global_transform.basis.is_equal_approx(expected_transform.basis),
      "Placed building should keep the preview's global rotation"
    )


func test_next_building_starts_at_the_last_selected_rotation(
  finish_action = use_parameters(["place_building", "place_cancel"])
) -> void:
  var world := Node3D.new()
  add_child_autofree(world)
  var placement := _make_placement(world)
  CurrencyManager.current_scrap = WALL_TYPE.cost + TURRET_TYPE.cost

  placement._on_building_spawn_requested(WALL_TYPE)
  await _press_placement_action("place_rotate_right")
  await _press_placement_action("place_rotate_right")
  await _press_placement_action("place_rotate_left")
  await _press_placement_action(finish_action)
  assert_false(placement.busy, "The first placement should have ended")

  var expected_basis := Basis(Vector3.UP, PI / 2.0)
  if finish_action == "place_building":
    var first_building := _get_placed_building(world)
    assert_not_null(first_building, "The first Building should be placed")
    if first_building:
      assert_true(
        first_building.basis.is_equal_approx(expected_basis),
        "The first Building should be placed at the selected 90-degree rotation"
      )

  placement._on_building_spawn_requested(TURRET_TYPE)
  var preview: Node3D
  for child in placement.get_children():
    if child.scene_file_path == TURRET_TYPE.preview.resource_path:
      preview = child
      break
  assert_not_null(preview, "The next Building should have a preview")
  if preview:
    assert_true(
      preview.basis.is_equal_approx(expected_basis),
      "The next preview should keep the selected 90-degree rotation"
    )


func test_turret_preview_and_placed_building_use_configured_base_range() -> void:
  var world := Node3D.new()
  add_child_autofree(world)
  var placement := _make_placement(world)
  var building_type: Resource_BuildingType = TURRET_TYPE.duplicate()
  building_type.base_effect_range = 23.0
  CurrencyManager.current_scrap = building_type.cost

  placement._on_building_spawn_requested(building_type)
  var indicator := placement.get_node_or_null("PlacementRangeIndicator") as MeshInstance3D
  assert_not_null(indicator, "A ranged Building should have a placement range indicator")
  if indicator:
    assert_almost_eq(indicator.get_aabb().size.x * indicator.scale.x * 0.5, 23.0, 0.01)

  placement._place_building()

  var turret := _get_placed_building(world) as Entity_RangedBuilding
  assert_not_null(turret)
  if turret:
    assert_eq(turret.effect_range, 23.0)
    var placed_indicator := turret.effect_range_indicator
    assert_almost_eq(placed_indicator.get_aabb().size.x * placed_indicator.scale.x * 0.5, 23.0, 0.01)
  await wait_process_frames(1)
  assert_false(is_instance_valid(indicator), "Confirming placement should free the preview indicator")


func test_switching_to_a_wall_clears_the_range_indicator() -> void:
  var world := Node3D.new()
  add_child_autofree(world)
  var placement := _make_placement(world)
  placement._on_building_spawn_requested(TURRET_TYPE)
  var indicator := placement.get_node_or_null("PlacementRangeIndicator")
  assert_not_null(indicator)

  placement._on_building_spawn_requested(WALL_TYPE)
  await wait_process_frames(1)

  assert_false(is_instance_valid(indicator), "Switching Buildings should free the old range indicator")
  assert_null(placement.get_node_or_null("PlacementRangeIndicator"), "A Wall should not have a range indicator")


func test_destroyed_building_does_not_leave_a_navigation_obstacle(
  building_type = use_parameters([WALL_TYPE, TURRET_TYPE])
) -> void:
  var navigation_region := NavigationRegion3D.new()
  add_child_autofree(navigation_region)
  var building: Entity_PlaceableBuilding = building_type.scene.instantiate()
  add_child_autofree(building)
  building.place(navigation_region)
  var obstacle := building.navigation_obstacle
  assert_true(is_instance_valid(obstacle), "Placement should create a navigation obstacle")

  building.health.take_damage(building.health.hitpoints)
  await wait_process_frames(2)

  assert_false(is_instance_valid(building), "Lethal damage should destroy the Building")
  assert_false(is_instance_valid(obstacle), "The Building's navigation obstacle should be freed too")


func _press_placement_action(action: StringName) -> void:
  # Press before nodes process so placement sees the action on this frame.
  await get_tree().process_frame
  Input.action_press(action)
  await get_tree().process_frame
  Input.action_release(action)


func _make_placement(world: Node3D) -> TestBuildingPlacement:
  var navigation_region := NavigationRegion3D.new()
  world.add_child(navigation_region)

  var placement := TestBuildingPlacement.new()
  var ground_raycast := RayCast3D.new()
  ground_raycast.name = "GroundDetectionRayCast3D"
  placement.add_child(ground_raycast)
  var building_raycast := RayCast3D.new()
  building_raycast.name = "BuildingDetectionRayCast3D2"
  placement.add_child(building_raycast)
  world.add_child(placement)
  placement.navigation_region = navigation_region
  placement.audio_player = AudioStreamPlayer.new()
  placement.add_child(placement.audio_player)
  return placement


func _get_placed_building(world: Node3D) -> Entity_PlaceableBuilding:
  for child in world.get_children():
    if child is Entity_PlaceableBuilding:
      return child
  return null
