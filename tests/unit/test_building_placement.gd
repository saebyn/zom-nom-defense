extends GutTest

const WALL_TYPE := preload("res://Config/Buildings/wall.tres")
const TURRET_TYPE := preload("res://Config/Buildings/turret.tres")
const COMPLETION_EFFECT_PATH := "res://Common/Effects/construction_complete/construction_complete.tscn"

class TestBuildingPlacement extends Utility_BuildingPlacement:
  func _validate_placement(_target_position: Vector3) -> BuildingPlacementStatus:
    return BuildingPlacementStatus.NONE

var _initial_scrap: int
var _initial_buildings_placed_total: int
var _initial_buildings_placed_by_type: Dictionary
var _initial_game_state: GameManager.GameState
var _initial_paused: bool
var _initial_time_scale: float


func before_each() -> void:
  _initial_scrap = CurrencyManager.current_scrap
  _initial_buildings_placed_total = StatsManager.buildings_placed_total
  _initial_buildings_placed_by_type = StatsManager.buildings_placed_by_type.duplicate()
  _initial_game_state = GameManager.current_state
  _initial_paused = get_tree().paused
  _initial_time_scale = Engine.time_scale
  get_tree().paused = false
  Engine.time_scale = 1.0


func after_each() -> void:
  CurrencyManager.current_scrap = _initial_scrap
  StatsManager.buildings_placed_total = _initial_buildings_placed_total
  StatsManager.buildings_placed_by_type = _initial_buildings_placed_by_type
  GameManager.set_game_state(_initial_game_state)
  get_tree().paused = _initial_paused
  Engine.time_scale = _initial_time_scale


func test_blueprint_becomes_a_building_at_the_preview_transform() -> void:
  var world := Node3D.new()
  world.position = Vector3(12.0, 0.0, -8.0)
  world.rotation.y = PI / 4.0
  add_child_autofree(world)
  var placement := _make_placement(world)

  var building_type: Resource_BuildingType = WALL_TYPE.duplicate()
  building_type.cost = 1
  building_type.build_time = 0.1
  CurrencyManager.current_scrap = 10
  watch_signals(placement)
  watch_signals(AudioManager)
  placement._on_building_spawn_requested(building_type)
  placement._preview.global_position = Vector3(3.0, 2.0, -4.0)
  placement._preview.global_rotation = Vector3(0.0, PI / 2.0, 0.0)
  var expected_transform := placement._preview.global_transform

  placement._place_building()

  var blueprint := _get_blueprint(placement)
  assert_not_null(blueprint, "Confirmation should leave a Blueprint")
  var footprint := Rect2()
  if blueprint:
    footprint = blueprint.footprint
    assert_true(blueprint.global_transform.is_equal_approx(expected_transform))
    assert_true(blueprint.is_visible_in_tree())
  assert_false(placement.busy, "Confirmation should clear placement mode")
  assert_eq(CurrencyManager.current_scrap, 9, "Confirmation should spend Scrap immediately")
  assert_null(_get_placed_building(world), "No Building should be active yet")
  assert_eq(_get_completion_effects(world).size(), 0, "A Blueprint should not play the completion puff yet")
  assert_signal_not_emitted(placement, "building_placed")
  assert_eq(StatsManager.buildings_placed_total, _initial_buildings_placed_total)

  assert_true(await wait_for_signal(placement.building_placed, 2.0), "The Blueprint should auto-build")
  assert_false(is_instance_valid(blueprint), "Completion should remove the Blueprint")
  assert_eq(CurrencyManager.current_scrap, 9, "Completion should not charge Scrap again")
  assert_signal_emit_count(placement, "building_placed", 1)
  assert_signal_emitted_with_parameters(AudioManager, "sound_played", [Resource_SoundEffect.SoundEffect.BUILDING_COMPLETE])
  var effects := _get_completion_effects(world)
  assert_eq(effects.size(), 1, "Completion should play one puff in the world")
  if not effects.is_empty():
    var puff_position := effects[0].global_position
    assert_true(
      footprint.has_point(Vector2(puff_position.x, puff_position.z)),
      "The puff should start within the Building footprint"
    )
    assert_almost_eq(puff_position.y, 2.0, 0.01, "The puff should start at the placement height")
  assert_eq(StatsManager.buildings_placed_total, _initial_buildings_placed_total + 1)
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
  await wait_seconds(1.0)
  assert_eq(_get_completion_effects(world).size(), 0, "The puff should clean itself up after playback")


func test_next_building_starts_at_the_last_selected_rotation(
  finish_action = use_parameters(["place_building", "place_cancel"])
) -> void:
  var world := Node3D.new()
  add_child_autofree(world)
  var placement := _make_placement(world)
  var building_type: Resource_BuildingType = WALL_TYPE.duplicate()
  building_type.build_time = 0.1
  CurrencyManager.current_scrap = building_type.cost + TURRET_TYPE.cost

  placement._on_building_spawn_requested(building_type)
  await _press_placement_action("place_rotate_right")
  await _press_placement_action("place_rotate_right")
  await _press_placement_action("place_rotate_left")
  await _press_placement_action(finish_action)
  assert_false(placement.busy, "The first placement should have ended")

  var expected_basis := Basis(Vector3.UP, PI / 2.0)
  if finish_action == "place_building":
    var blueprint := _get_blueprint(placement)
    assert_not_null(blueprint, "Confirmation should leave a Blueprint")
    if blueprint:
      assert_true(
        blueprint.basis.is_equal_approx(expected_basis),
        "The Blueprint should keep the selected 90-degree rotation"
      )
    assert_null(_get_placed_building(world), "No Building should be active yet")
    assert_true(await wait_for_signal(placement.building_placed, 2.0), "The Blueprint should auto-build")

    var first_building := _get_placed_building(world)
    assert_not_null(first_building, "The first Building should be placed")
    if first_building:
      assert_true(
        first_building.basis.is_equal_approx(expected_basis),
        "The first Building should be placed at the selected 90-degree rotation"
      )
  else:
    assert_null(_get_blueprint(placement), "Cancellation should not leave a Blueprint")
    assert_null(_get_placed_building(world), "Cancellation should not place a Building")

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
  await _press_placement_action("place_cancel")


func test_turret_preview_and_placed_building_use_configured_base_range() -> void:
  var world := Node3D.new()
  add_child_autofree(world)
  var placement := _make_placement(world)
  var building_type: Resource_BuildingType = TURRET_TYPE.duplicate()
  building_type.base_effect_range = 23.0
  building_type.build_time = 0.1
  CurrencyManager.current_scrap = building_type.cost

  placement._on_building_spawn_requested(building_type)
  var indicator := placement.get_node_or_null("PlacementRangeIndicator") as MeshInstance3D
  assert_not_null(indicator, "A ranged Building should have a placement range indicator")
  if indicator:
    assert_almost_eq(indicator.get_aabb().size.x * indicator.scale.x * 0.5, 23.0, 0.01)

  placement._place_building()

  assert_eq(get_tree().get_nodes_in_group(Entity_RangedBuilding.RANGED_BUILDINGS_GROUP).size(), 0,
    "A turret under construction should not act as a ranged Building")
  assert_true(await wait_for_signal(placement.building_placed, 2.0))
  var turret := _get_placed_building(world) as Entity_RangedBuilding
  assert_not_null(turret)
  if turret:
    assert_eq(turret.effect_range, 23.0)
    var placed_indicator := turret.effect_range_indicator
    assert_almost_eq(placed_indicator.get_aabb().size.x * placed_indicator.scale.x * 0.5, 23.0, 0.01)
    assert_false(placed_indicator.is_visible_in_tree(), "Finishing construction should not show range")
    turret.on_mouse_enter()
    assert_true(placed_indicator.is_visible_in_tree())
    turret.on_mouse_exit()
    assert_false(placed_indicator.is_visible_in_tree())
  assert_false(is_instance_valid(indicator), "Confirming placement should free the preview indicator")


func test_placement_coverage_follows_turret_past_wall_and_support_stays_circular() -> void:
  var world := Node3D.new()
  add_child_autofree(world)
  var placement := _make_placement(world)
  var ground := StaticBody3D.new()
  ground.collision_layer = 17
  var floor_shape := CollisionShape3D.new()
  floor_shape.shape = WorldBoundaryShape3D.new()
  ground.add_child(floor_shape)
  world.add_child(ground)
  var camera := Camera3D.new()
  world.add_child(camera)
  camera.position.y = 10.0
  camera.rotation.x = -PI / 2
  placement.camera = camera
  placement._on_building_spawn_requested(TURRET_TYPE)
  await wait_physics_frames(2)
  var indicator := placement.get_node("PlacementRangeIndicator") as MeshInstance3D
  var wall := CollisionShape3D.new()
  var box := BoxShape3D.new()
  box.size = Vector3(1, 2, 40)
  wall.shape = box
  wall.position = indicator.global_position + Vector3.RIGHT * 5
  ground.add_child(wall)
  camera.position.x += 1
  await wait_physics_frames(3)
  var coverage := indicator.global_transform * indicator.get_aabb()
  assert_almost_eq(coverage.end.x, wall.position.x - 0.5, 0.05)

  camera.position.x += 8
  await wait_physics_frames(3)
  coverage = indicator.global_transform * indicator.get_aabb()
  assert_almost_eq(coverage.position.x, wall.position.x + 0.5, 0.05)

  placement._on_building_spawn_requested(preload("res://Config/Buildings/range_amplifier.tres"))
  await wait_physics_frames(3)
  indicator = placement.get_node("PlacementRangeIndicator") as MeshInstance3D
  coverage = indicator.global_transform * indicator.get_aabb()
  assert_almost_eq(coverage.size.x, 30.0, 0.05)


func test_blueprints_build_independently_after_pause_and_respect_game_speed() -> void:
  var world := Node3D.new()
  add_child_autofree(world)
  var placement := _make_placement(world)
  var fast_type: Resource_BuildingType = WALL_TYPE.duplicate()
  fast_type.build_time = 0.3
  var slow_type: Resource_BuildingType = TURRET_TYPE.duplicate()
  assert_eq(slow_type.build_time, 5.0, "Existing Buildings default to five seconds")
  CurrencyManager.current_scrap = fast_type.cost + slow_type.cost

  placement._on_building_spawn_requested(fast_type)
  placement._place_building()
  placement._on_building_spawn_requested(slow_type)
  placement._preview.position.x = 6.0
  placement._place_building()
  assert_eq(get_tree().get_nodes_in_group(Entity_BuildingBlueprint.GROUP).size(), 2)

  get_tree().paused = true
  await get_tree().create_timer(0.45, true).timeout
  assert_null(_get_placed_building(world), "Construction must not advance while paused")
  get_tree().paused = false
  assert_true(await wait_for_signal(placement.building_placed, 2.0))
  var remaining := _get_blueprint(placement)
  assert_not_null(remaining, "The slower Blueprint should still be under construction")
  if remaining:
    assert_eq(remaining.building_type.id, slow_type.id)

  Engine.time_scale = 8.0
  await get_tree().create_timer(1.5, true, false, true).timeout
  assert_null(_get_blueprint(placement), "Speeding up gameplay should speed up construction")
  assert_eq(StatsManager.buildings_placed_total, _initial_buildings_placed_total + 2)


func test_game_over_discards_blueprints_without_refund() -> void:
  var world := Node3D.new()
  add_child_autofree(world)
  var placement := _make_placement(world)
  GameManager.set_game_state(GameManager.GameState.PLAYING)
  watch_signals(world)
  CurrencyManager.current_scrap = TURRET_TYPE.cost
  placement._on_building_spawn_requested(TURRET_TYPE)
  placement._place_building()
  var blueprint := _get_blueprint(placement)
  assert_not_null(blueprint)

  GameManager.set_game_state(GameManager.GameState.GAME_OVER)
  await wait_process_frames(1)
  assert_false(is_instance_valid(blueprint))
  assert_null(_get_placed_building(world))
  assert_signal_not_emitted(world, "child_entered_tree", "Discarding a Blueprint should not spawn a puff")
  assert_eq(CurrencyManager.current_scrap, 0)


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


func test_building_registers_its_own_damage_component_at_runtime(
  config = use_parameters([
    {"id": "electric_fence", "child": "DotEffect", "key": "dot_effect_component"},
    {"id": "spike_barricade", "child": "PassiveDamage", "key": "passive_damage_component"},
  ])
) -> void:
  var building_type := BuildingRegistry.get_building_type(config.id)
  var building := building_type.scene.instantiate()
  # Check before _ready() can overwrite a copy saved by the editor.
  assert_false(building.has_meta(config.key), "The scene must not store a copy of the damage component")

  add_child_autofree(building)
  var component := building.get_node(config.child)
  assert_eq(building.get_meta(config.key), component)
  assert_eq(component.audio_player, building.get_node("AudioStreamPlayer3D"))
  if component is Component_DotEffect:
    assert_false(component._tick_timer.is_stopped())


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
  for pressed in [true, false]:
    var event := InputEventAction.new()
    event.action = action
    event.pressed = pressed
    Input.parse_input_event(event)
    await get_tree().process_frame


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


func _get_completion_effects(world: Node3D) -> Array[Node3D]:
  var effects: Array[Node3D] = []
  for node in world.find_children("*", "Node3D", true, false):
    if node.scene_file_path == COMPLETION_EFFECT_PATH:
      effects.append(node)
  return effects


func _get_blueprint(placement: TestBuildingPlacement) -> Entity_BuildingBlueprint:
  for child in placement.get_children():
    if child is Entity_BuildingBlueprint:
      return child
  return null
