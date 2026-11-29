extends GutTest

## Unit tests for PanicBehavior component
## Tests panic detection, movement, and animation control

const SURVIVOR_SCENE := preload("res://Entities/Survivors/Templates/base_survivor/survivor.tscn")

var panic_behavior: Component_PanicBehavior
var survivor_node: Node3D
var enemy_node: Node3D
var saved_survivor_profiles: Dictionary

func before_each():
  # Create a survivor node
  survivor_node = Node3D.new()
  survivor_node.position = Vector3.ZERO
  add_child_autofree(survivor_node)
  
  # Wait for node to be in tree before setting global transforms
  await get_tree().process_frame
  
  # Create and attach panic behavior
  panic_behavior = Component_PanicBehavior.new()
  survivor_node.add_child(panic_behavior)
  
  # Create an enemy node for testing - start FAR AWAY to avoid triggering panic
  # The panic detection radius is 10.0, so we place the enemy at 100 units away
  enemy_node = Node3D.new()
  enemy_node.position = Vector3(100, 0, 0)  # Start far away from survivor
  enemy_node.add_to_group("enemies")
  add_child_autofree(enemy_node)
  
  # Wait for enemy node to be in tree
  await get_tree().process_frame

func after_each():
  if not saved_survivor_profiles.is_empty():
    SurvivorNameManager.load_data(saved_survivor_profiles)
    saved_survivor_profiles.clear()

func _add_survivor(hitpoints_override: int = -1) -> Node3D:
  saved_survivor_profiles = SurvivorNameManager.get_save_data()
  var survivor := SURVIVOR_SCENE.instantiate() as Node3D
  survivor.hitpoints_override = hitpoints_override
  survivor.get_node("Component_PanicBehavior").yelp_sound_chance = 0.0
  add_child_autofree(survivor)
  return survivor

func test_panic_behavior_initializes():
  var survivor := _add_survivor(2)
  var panic := survivor.get_node("Component_PanicBehavior") as Component_PanicBehavior
  var health := survivor.get_node("Health") as Component_Health
  var skeleton := survivor.get_node("Skeleton3D") as Skeleton3D
  var spine := skeleton.find_bone("Spine")
  var starting_pose := skeleton.get_bone_pose_rotation(spine)

  assert_eq(panic.survivor, survivor, "Survivor should be the parent node")
  assert_false(panic.is_panicking, "Should not be panicking initially")
  await wait_until(func(): return skeleton.get_bone_pose_rotation(spine).angle_to(starting_pose) > 0.01, 0.75)
  assert_gt(skeleton.get_bone_pose_rotation(spine).angle_to(starting_pose), 0.01,
    "A Survivor should animate at idle before panicking or taking damage")

  health.take_damage(0, "test")
  await wait_until(func(): return not skeleton.position.is_zero_approx(), 0.15)
  assert_true(skeleton.position.is_zero_approx(), "Zero damage should not shake the Survivor")

  health.take_damage(1, "test")
  await wait_until(func(): return not skeleton.position.is_zero_approx(), 0.5)
  assert_false(skeleton.position.is_zero_approx(), "A hit should shake an idle Survivor, even at 1 HP")
  await wait_until(func(): return skeleton.position.is_zero_approx(), 0.5)
  assert_true(skeleton.position.is_zero_approx(), "A Survivor should not remain offset after the shake")

func test_panic_detection_radius():
  # Arrange - place enemy far away
  enemy_node.global_position = Vector3(20, 0, 0)
  
  # Act & Assert
  assert_false(panic_behavior._check_for_nearby_enemies(), "Should not detect enemy far away")
  
  # Arrange - place enemy nearby
  enemy_node.global_position = Vector3(5, 0, 0)
  
  # Act & Assert
  assert_true(panic_behavior._check_for_nearby_enemies(), "Should detect enemy within radius")

func test_panic_starts_when_enemy_nearby():
  var survivor := _add_survivor()
  var panic := survivor.get_node("Component_PanicBehavior") as Component_PanicBehavior
  var health := survivor.get_node("Health") as Component_Health
  var skeleton := survivor.get_node("Skeleton3D") as Skeleton3D
  var leg := skeleton.find_bone("LeftUpperLeg")
  await wait_process_frames(2)
  var idle_pose := skeleton.get_bone_pose_rotation(leg)

  enemy_node.global_position = Vector3(5, 0, 0)
  await wait_until(func(): return panic.is_panicking, 0.5)
  assert_true(panic.is_panicking, "Should start panicking when enemy nearby")
  # Keep the Survivor moving long enough to see a full shake, regardless of the random destination.
  panic.current_panic_destination = Vector3(panic.panic_move_radius, 0, 0)
  panic.panic_move_speed = 1.0
  panic.panic_move_interval = 5.0
  await wait_until(func(): return skeleton.get_bone_pose_rotation(leg).angle_to(idle_pose) > 0.25, 0.5)
  assert_gt(skeleton.get_bone_pose_rotation(leg).angle_to(idle_pose), 0.25,
    "A moving Survivor should switch from the idle pose to a running stride")

  var position_before_hit := survivor.position
  health.take_damage(1, "test")
  await wait_until(func(): return not skeleton.position.is_zero_approx(), 0.5)
  assert_false(skeleton.position.is_zero_approx(), "A hit should shake a running Survivor")
  var leg_pose_during_shake := skeleton.get_bone_pose_rotation(leg)
  var still_striding := func() -> bool:
    return not skeleton.position.is_zero_approx() \
      and skeleton.get_bone_pose_rotation(leg).angle_to(leg_pose_during_shake) > 0.15
  await wait_until(still_striding, 0.3)
  assert_true(still_striding.call(), "The running stride should keep animating during the shake")

  await wait_seconds(0.35)
  assert_true(skeleton.position.is_zero_approx(), "The shake should clear while the Survivor runs")
  var movement := survivor.position - position_before_hit
  assert_gt(movement.length(), 0.25,
    "Panic movement should continue during and after the shake")
  assert_gt(survivor.basis.z.normalized().dot(movement.normalized()), 0.99,
    "The Survivor should face the direction of travel")

  # Reaching a destination stops the run even though the enemy still triggers panic.
  panic.current_panic_destination = survivor.position
  await wait_seconds(0.15)
  assert_true(panic.is_panicking)
  assert_lt(skeleton.get_bone_pose_rotation(leg).angle_to(idle_pose), 0.15,
    "A Survivor who stops moving should return to the idle pose")

func test_panic_stops_when_enemy_leaves():
  watch_signals(panic_behavior)
  # Arrange - start with enemy nearby to trigger panic
  enemy_node.global_position = Vector3(5, 0, 0)
  panic_behavior._process(0.016)
  panic_behavior.current_panic_destination = Vector3(2, 0, 0)
  panic_behavior._process(0.016)
  assert_true(panic_behavior.is_panicking, "Should be panicking with enemy nearby")
  assert_signal_emitted_with_parameters(panic_behavior, "movement_changed", [true])
  
  # Act - move enemy far away
  enemy_node.global_position = Vector3(20, 0, 0)
  panic_behavior._process(0.016)
  
  # Assert
  assert_false(panic_behavior.is_panicking, "Should stop panicking when enemy leaves")
  assert_signal_emitted_with_parameters(panic_behavior, "movement_changed", [false])
  assert_signal_emit_count(panic_behavior, "movement_changed", 2,
    "Movement changes only when the Survivor starts and stops")

func test_panic_movement_stays_within_radius():
  # Arrange
  var spawn_pos = survivor_node.global_position
  enemy_node.global_position = Vector3(5, 0, 0)
  panic_behavior._process(0.016) # Start panic
  
  # Act - simulate multiple frames of movement
  for i in range(100):
    panic_behavior._process(0.1)
  
  # Assert - survivor should stay within panic_move_radius of spawn
  var distance_from_spawn = survivor_node.global_position.distance_to(spawn_pos)
  assert_lte(distance_from_spawn, panic_behavior.panic_move_radius + 0.5,
    "Survivor should stay within panic radius (got: %.2f)" % distance_from_spawn)

func test_panic_destination_chosen_within_radius():
  # Arrange
  var spawn_pos = panic_behavior.spawn_position
  
  # Act
  panic_behavior._choose_new_panic_destination()
  
  # Assert
  var distance = panic_behavior.current_panic_destination.distance_to(spawn_pos)
  assert_lte(distance, panic_behavior.panic_move_radius,
    "Panic destination should be within panic radius")

func test_multiple_enemies_trigger_panic():
  # Arrange - create multiple enemies
  var enemy2 = Node3D.new()
  enemy2.add_to_group("enemies")
  add_child_autofree(enemy2)
  
  # Wait for node to be in tree before setting global_position
  await get_tree().process_frame
  
  # Set position AFTER adding to tree and waiting
  enemy2.global_position = Vector3(15, 0, 0) # Far away
  enemy_node.global_position = Vector3(15, 0, 0) # Also far away
  
  # Act & Assert - no enemies nearby
  assert_false(panic_behavior._check_for_nearby_enemies(), "Should not detect enemies far away")
  
  # Arrange - move one enemy close
  enemy_node.global_position = Vector3(5, 0, 0)
  
  # Act & Assert - one enemy nearby
  assert_true(panic_behavior._check_for_nearby_enemies(), "Should detect one nearby enemy")

func test_play_yelp_sound_handles_missing_audio_player():
  # This test verifies that panic behavior can handle survivors without audio_player
  # by calling _play_yelp_sound which should gracefully handle missing audio_player
  enemy_node.global_position = Vector3(5, 0, 0)
  
  # Act - calling _play_yelp_sound should not crash even without audio_player
  # This verifies the nil check at the start of _play_yelp_sound works
  panic_behavior._play_yelp_sound()
  
  # Assert - no crash means the nil check passed
  assert_true(true, "Should handle missing audio_player gracefully")
