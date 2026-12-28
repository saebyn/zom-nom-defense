extends GutTest

const TEST_SLOT := 6
const SCENARIO_ID := "scenario_2"
const BYPASS_TECH := "zom_nom_defense/debug/bypass_tech_requirements"


func test_campfire_restart_repeats_tutorials_and_exit_removes_dialogue() -> void:
  var tree := get_tree()
  var previous_scene := tree.current_scene
  tree.current_scene = null
  var enabled := SettingsManager.tutorial_enabled
  SettingsManager.tutorial_enabled = true
  GameManager.start_scenario(SCENARIO_ID)
  for attempt in 2:
    if attempt == 1:
      GameManager.toggle_in_game_menu()
      GameManager.restart_scenario()
    assert_true(await wait_for_signal(ScenarioManager.scenario_started, 20.0))
    await wait_process_frames(5)
    assert_string_contains(Dialogic.Text.dialog_text_parsed, "Stacked Crates")
    await Dialogic.end_timeline(true)
    var spawner: System_EnemySpawner = tree.current_scene.current_scenario.enemy_spawner
    var enemy: Node3D = spawner.spawn_enemy(preload("res://Config/Enemies/sprinter_zombie.tres"))
    enemy.global_position = Vector3.ZERO
    await wait_process_frames(5)
    assert_string_contains(Dialogic.Text.dialog_text_parsed, "Sprinter")

  GameManager.toggle_in_game_menu()
  GameManager.return_to_main_menu()
  await wait_process_frames(5)
  assert_null(Dialogic.current_timeline)
  assert_false(Dialogic.Styles.has_active_layout_node(), "The Survivor portrait and input layer leave with the Scenario")
  SettingsManager.tutorial_enabled = enabled
  if tree.current_scene and tree.current_scene != previous_scene:
    tree.current_scene.queue_free()
  tree.current_scene = previous_scene


func test_restart_discards_attempt_changes_but_saves_lifetime_activity() -> void:
  var tree := get_tree()
  var previous_scene := tree.current_scene
  tree.current_scene = null # Do not replace the test runner's scene.
  var original_bypass: bool = ProjectSettings.get_setting(BYPASS_TECH, false)
  ProjectSettings.set_setting(BYPASS_TECH, false)
  SaveManager.delete_save_slot(TEST_SLOT)
  SaveManager.create_new_game(TEST_SLOT)
  ScenarioManager.set_current_scenario_id(SCENARIO_ID)
  GameManager.set_game_state(GameManager.GameState.PLAYING)
  GameManager.begin_scenario_attempt()
  CurrencyManager.earn_scrap(100)
  assert_true(TechTreeManager.unlock_tech("tur_scrap_shooter", true))
  StatsManager.track_enemy_defeated("basic_enemy", true)
  ScenarioManager.set_current_wave(1)
  ScenarioManager.set_current_wave(2)
  GameManager.toggle_in_game_menu()

  GameManager.restart_scenario()
  # With cached scenes, the loading screen can come and go between physics ticks.
  await tree.scene_changed
  assert_eq(tree.current_scene.scene_file_path, GameManager.SCENARIO_LOADING_SCREEN)
  assert_eq(tree.current_scene.get_node("%ScenarioTitle").text, "Campfire Survivors")
  assert_true(tree.current_scene.get_node("%ScenarioArt").is_visible_in_tree())
  assert_false(tree.current_scene.get_node("%Placeholder").is_visible_in_tree())
  assert_false(tree.current_scene.play_intro, "Retry bypasses the opening camera move")
  assert_eq(GameManager.current_state, GameManager.GameState.LOADING_SCENARIO)
  assert_true(await wait_for_signal(ScenarioManager.scenario_started, 20.0))

  var selected_path: String = ScenarioManager.get_scenario_metadata(SCENARIO_ID).scene_path
  assert_eq(tree.current_scene.current_scenario.scene_file_path, selected_path)
  assert_eq(ScenarioManager.get_current_scenario_id(), SCENARIO_ID)
  assert_eq(ScenarioManager.get_current_wave(), 0)
  assert_true(GameManager.is_playing())
  assert_false(GameManager.is_paused())
  assert_eq(CurrencyManager.get_scrap(), CurrencyManager.starting_scrap)
  assert_false(TechTreeManager.is_tech_unlocked("tur_scrap_shooter"))
  assert_eq(StatsManager.get_enemies_defeated_total(), 1)
  ScenarioManager.set_current_wave(1)
  assert_eq(StatsManager.get_max_waves_completed(), 2)

  StatsManager.track_enemy_defeated("basic_enemy", true)
  GameManager.toggle_in_game_menu()
  GameManager.return_to_main_menu()
  await wait_process_frames(2)

  assert_eq(GameManager.current_state, GameManager.GameState.MAIN_MENU)
  assert_eq(ScenarioManager.get_current_scenario_id(), "")
  assert_true(SaveManager.load_save_slot(TEST_SLOT))
  assert_eq(StatsManager.get_enemies_defeated_total(), 2)
  assert_true(AchievementManager.is_achievement_unlocked("first_blood"))
  assert_false(TechTreeManager.is_tech_unlocked("tur_scrap_shooter"))
  if tree.current_scene and tree.current_scene != previous_scene:
    tree.current_scene.queue_free()
  tree.current_scene = previous_scene
  SaveManager.delete_save_slot(TEST_SLOT)
  for system in SaveManager.managed_systems:
    system.reset_data()
  ProjectSettings.set_setting(BYPASS_TECH, original_bypass)
