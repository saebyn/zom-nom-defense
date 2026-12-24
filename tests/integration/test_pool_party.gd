extends GutTest


func _pool_party_spawner() -> System_EnemySpawner:
  var path: String = ScenarioManager.get_scenario_metadata("scenario_4").scene_path
  assert_eq(path, "res://Stages/Scenarios/scenario_pool_party.tscn")
  var scenario: Stage_Scenario = load(path).instantiate()
  var spawner := scenario.enemy_spawner
  scenario.remove_child(spawner)
  scenario.free()
  return add_child_autofree(spawner)


func test_existing_save_slot_id_starts_a_four_wave_pool_party() -> void:
  var spawner := _pool_party_spawner()
  await wait_process_frames(2)
  assert_eq(spawner.get_total_waves(), 4)


func test_pool_party_gives_time_to_build_then_sends_frail_and_ordinary_zombies_from_the_west() -> void:
  var spawner := _pool_party_spawner()
  var opening_types: Array[String] = []
  var spawn_counts := {}
  spawner.enemy_spawned.connect(func(enemy):
    var number := spawner.get_current_wave_number()
    spawn_counts[number] = spawn_counts.get(number, 0) + 1
    if number == 1:
      opening_types.append(enemy.enemy_type)
      assert_lt(enemy.global_position.x, 25.0, "Wave 1 should approach the west fence")
    enemy.queue_free()
  )
  spawner.wave_completed.connect(func(wave):
    assert_eq(wave.get_remaining_enemies(), 0, "Every Wave must finish spawning before its cutoff")
  )

  var previous_speed := Engine.time_scale
  Engine.time_scale = 20.0
  # Four Scrap Pickups take twelve harvests at 0.5s each; Blueprints need another 5s.
  await wait_seconds(12.0)
  assert_true(spawn_counts.is_empty(), "Allow time to harvest and build before the first spawn")
  var finished: bool = await wait_for_signal(spawner.all_waves_completed, 180.0)
  Engine.time_scale = previous_speed
  assert_true(finished)
  assert_eq(spawn_counts.size(), 4, "All four Waves should send Enemies")
  assert_has(opening_types, "weak_zombie")
  assert_has(opening_types, "basic_zombie")
  for enemy_type in opening_types:
    assert_has(["weak_zombie", "basic_zombie"], enemy_type)
