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

func _bone_rotations(skeleton: Skeleton3D) -> Array[Quaternion]:
  var rotations: Array[Quaternion] = []
  for bone in skeleton.get_bone_count():
    rotations.append(skeleton.get_bone_pose_rotation(bone))
  return rotations

func test_idle_survivor_reacts_only_to_positive_damage():
  var survivor := _add_survivor(2)
  var health := survivor.get_node("Health") as Component_Health
  var animation_tree := survivor.get_node("AnimationTree") as AnimationTree
  var mesh := survivor.mesh as MeshInstance3D
  var skeleton := mesh.get_node(mesh.skeleton) as Skeleton3D
  await wait_process_frames(2)
  var starting_pose := _bone_rotations(skeleton)
  await wait_until(func(): return _bone_rotations(skeleton) != starting_pose, 0.5)
  assert_ne(_bone_rotations(skeleton), starting_pose, "The Survivor should animate at idle")

  watch_signals(animation_tree)
  health.take_damage(0, "test")
  await wait_process_frames(5)
  assert_signal_not_emitted(animation_tree.animation_started, "Zero damage should not interrupt idle")

  health.take_damage(1, "test")
  assert_true(await wait_for_signal(animation_tree.animation_started, 0.5))
  assert_signal_emitted_with_parameters(animation_tree.animation_started, [&"survivor_hit_reaction"])

func test_panic_detection_radius():
  # Arrange - place enemy far away
  enemy_node.global_position = Vector3(20, 0, 0)
  
  # Act & Assert
  assert_false(panic_behavior._check_for_nearby_enemies(), "Should not detect enemy far away")
  
  # Arrange - place enemy nearby
  enemy_node.global_position = Vector3(5, 0, 0)
  
  # Act & Assert
  assert_true(panic_behavior._check_for_nearby_enemies(), "Should detect enemy within radius")

func test_hit_stops_panic_until_the_hit_reaction_finishes():
  var survivor := _add_survivor()
  var panic := survivor.get_node("Component_PanicBehavior") as Component_PanicBehavior
  var health := survivor.get_node("Health") as Component_Health
  var animation_tree := survivor.get_node("AnimationTree") as AnimationTree
  # Make spawn the only destination and start far enough away to hit mid-run.
  panic.panic_move_radius = 0.0
  survivor.position += Vector3.RIGHT * 2.0

  enemy_node.global_position = Vector3(5, 0, 0)
  var start := survivor.position
  await wait_until(func(): return not survivor.position.is_equal_approx(start), 1.0)
  var movement := survivor.position - start
  assert_gt(movement.length(), 0.0, "The Survivor should flee from a nearby Enemy")
  assert_gt(survivor.basis.z.normalized().dot(movement.normalized()), 0.99,
    "The Survivor should face the direction of travel")

  var position_before_hit := survivor.position
  watch_signals(panic)
  # Sample at the signal: the Survivor may already be moving again when GUT resumes.
  var positions_at_reaction_end: Array[Vector3] = []
  animation_tree.animation_finished.connect(func(clip: StringName):
    if clip == &"survivor_hit_reaction":
      positions_at_reaction_end.append(survivor.position)
  , CONNECT_ONE_SHOT)
  health.take_damage(1, "test")
  assert_signal_emitted_with_parameters(panic.movement_changed, [false])
  assert_true(await wait_for_signal(animation_tree.animation_finished, 2.0), "The hit reaction should finish")
  assert_eq(positions_at_reaction_end, [position_before_hit], "The Survivor should stay put during the hit reaction")

  await wait_until(func(): return survivor.position.distance_to(position_before_hit) > 0.05, 1.0)
  assert_gt(survivor.position.distance_to(position_before_hit), 0.05,
    "An Enemy still nearby should trigger a fresh panic after the hit reaction")

func test_panicking_survivor_stops_at_a_wall_and_resumes_when_clear(
  wall_type = use_parameters(["house", "crates"])
) -> void:
  var wall: Node3D
  var midpoint := Vector3(0, 0, -1.5)
  if wall_type == "house":
    wall = preload("res://Stages/Scenarios/scenario_3/main_house.tscn").instantiate()
    add_child_autofree(wall)
    var panel: Node3D = wall.get_node("House/StaticBody3D/CollisionShape3D40")
    wall.global_position += midpoint - panel.global_position
  else:
    wall = preload("res://Config/Buildings/wall.tres").scene.instantiate()
    wall.position = midpoint
    add_child_autofree(wall)
    wall.place(add_child_autofree(NavigationRegion3D.new()))

  # The Survivor's parent need not share the wall's orientation.
  var group: Node3D = add_child_autofree(Node3D.new())
  group.rotation.y = PI / 2.0
  var survivor := _add_survivor()
  survivor.reparent(group)
  var panic: Component_PanicBehavior = survivor.panic_behavior
  # Flee back to spawn in one tick, crossing the wall if the path isn't checked.
  panic.panic_move_radius = 0.0
  panic.panic_move_speed = 240.0
  survivor.global_position.z = -3.0
  watch_signals(panic)
  enemy_node.position = Vector3(5, 0, 0)
  await wait_physics_frames(5)

  assert_gt(survivor.global_position.z, -3.0, "The Survivor can approach the wall")
  assert_lt(survivor.global_position.z, -1.85, "Leave room for the Survivor's body")
  assert_signal_emitted_with_parameters(panic.movement_changed, [false])

  wall.queue_free()
  await wait_physics_frames(4)
  assert_almost_eq(survivor.global_position.z, 0.0, 0.1, "The Survivor can finish the run")


func test_panic_stops_when_enemy_leaves():
  watch_signals(panic_behavior)
  # Arrange - start with enemy nearby to trigger panic
  enemy_node.global_position = Vector3(5, 0, 0)
  panic_behavior._physics_process(0.016)
  panic_behavior.current_panic_destination = Vector3(2, 0, 0)
  panic_behavior._physics_process(0.016)
  assert_true(panic_behavior.is_panicking, "Should be panicking with enemy nearby")
  assert_signal_emitted_with_parameters(panic_behavior, "movement_changed", [true])
  
  # Act - move enemy far away
  enemy_node.global_position = Vector3(20, 0, 0)
  panic_behavior._physics_process(0.016)
  
  # Assert
  assert_false(panic_behavior.is_panicking, "Should stop panicking when enemy leaves")
  assert_signal_emitted_with_parameters(panic_behavior, "movement_changed", [false])
  assert_signal_emit_count(panic_behavior, "movement_changed", 2,
    "Movement changes only when the Survivor starts and stops")

func test_panic_movement_stays_within_radius():
  # Arrange
  var spawn_pos = survivor_node.global_position
  enemy_node.global_position = Vector3(5, 0, 0)
  panic_behavior._physics_process(0.016) # Start panic
  
  # Act - simulate multiple frames of movement
  for i in range(100):
    panic_behavior._physics_process(0.1)
  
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
