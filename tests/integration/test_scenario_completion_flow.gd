extends GutTest

const SLOT := 9
const UNLOCK_ALL := "zom_nom_defense/debug/unlock_all_scenarios"
const CAMPAIGN := [
  {"id": "scenario_1", "next": "scenario_2", "bonus": 50, "player_level": 1, "xp": 60},
  {"id": "scenario_2", "next": "scenario_4", "bonus": 100, "player_level": 2, "xp": 70},
  {"id": "scenario_4", "next": "", "bonus": 50, "player_level": 2, "xp": 130},
]
var previous_unlock_all: bool


func before_each() -> void:
  process_mode = Node.PROCESS_MODE_ALWAYS
  previous_unlock_all = ProjectSettings.get_setting(UNLOCK_ALL, false)
  ProjectSettings.set_setting(UNLOCK_ALL, false)
  SaveManager.delete_save_slot(SLOT)
  assert_true(SaveManager.create_new_game(SLOT))


func after_each() -> void:
  GameManager.abandon_scenario_attempt()
  GameManager.resume_game()
  GameManager.set_game_state(GameManager.GameState.MAIN_MENU)
  ScenarioManager.clear_current_scenario()
  ScenarioManager.reset_attempt()
  SaveManager.delete_save_slot(SLOT)
  for system in SaveManager.managed_systems:
    system.reset_data()
  ProjectSettings.set_setting(UNLOCK_ALL, previous_unlock_all)


func _start_scenario(id: String) -> Stage_Scenario:
  GameManager.resume_game()
  ScenarioManager.set_current_scenario_id(id)
  GameManager.begin_scenario_attempt()
  GameManager.set_game_state(GameManager.GameState.PLAYING)
  var scenario: Stage_Scenario = ScenarioManager.instantiate_scenario()
  scenario.process_mode = Node.PROCESS_MODE_PAUSABLE
  # Keep the authored Waves and their real timers, skipping only combat and delays.
  scenario.enemy_spawner.initial_spawn_delay = 0.0
  for child in scenario.enemy_spawner.get_children():
    if child is System_Wave:
      child.start_delay = 0.0
      child.duration = 0.05
      child.enemy_counts.fill(0)
      # Grouped Waves derive their Enemy counts from the schedule on startup.
      for group in child.get_children():
        if group is System_WaveGroup:
          group.spawn_times.clear()
  add_child_autofree(scenario)
  if id == "scenario_1":
    # The opening conversation pauses play. Its textbox appears before the
    # threaded portrait load finishes; closing it early frees the portrait's parent.
    await wait_until(_intro_ready, 4.0)
    await Dialogic.end_timeline(true)
    GameManager.resume_game()
  return scenario


func _intro_ready() -> bool:
  if not GameManager.is_paused() or not Dialogic.Styles.has_active_layout_node():
    return false
  var layout: Node = Dialogic.Styles.get_layout_node()
  return not layout.find_children("*", "DialogicPortrait", true, false).is_empty()


func test_campaign_unlocks_each_successor_at_victory_and_after_reload() -> void:
  watch_signals(ScenarioManager)
  for entry in CAMPAIGN:
    var id: String = entry.id
    var successor: String = entry.next
    assert_true(ScenarioManager.is_scenario_unlocked(id), id)
    assert_false(ScenarioManager.is_scenario_completed(id), id)
    if successor:
      assert_false(ScenarioManager.is_scenario_unlocked(successor), successor)
    var scenario := await _start_scenario(id)
    # Each clear converts 20 Scrap to 10 XP. Campfire Survivors also crosses
    # the first Player Level threshold, carrying the remainder into Pool Party.
    CurrencyManager.earn_scrap(20)
    GameManager.game_state_changed.connect(func(state):
      assert_eq(state, GameManager.GameState.VICTORY, id)
      assert_true(ScenarioManager.is_scenario_completed(id), id)
      assert_eq(ScenarioManager.get_next_unlocked_scenario_id(id), successor, id)
    , CONNECT_ONE_SHOT)
    # wait_for_signal watches every signal on its source until teardown. The
    # campaign frees each Enemy Spawner before loading the next Scenario.
    assert_true(await wait_until(func(): return GameManager.current_state == GameManager.GameState.VICTORY, 4.0), id)
    assert_eq(ScenarioManager.get_current_wave(), scenario.enemy_spawner.get_total_waves(), id)
    var stats := ScenarioManager.last_scenario_stats
    assert_eq(stats.get("scenario_id"), id)
    assert_eq(stats.get("bonus_xp_earned"), entry.bonus, id)
    assert_eq(stats.get("xp_gained_from_conversion"), 10, id)
    assert_true(stats.get("is_new_record", false), id)
    var elapsed := scenario.get_elapsed_time()
    assert_gt(elapsed, 0.0, id)
    assert_eq(stats.get("completion_time"), elapsed, id)
    assert_eq(CurrencyManager.get_level(), entry.player_level, id)
    assert_eq(CurrencyManager.get_xp(), entry.xp, id)
    assert_signal_emitted_with_parameters(ScenarioManager, "scenario_completed", [id])
    if successor:
      assert_signal_emitted_with_parameters(ScenarioManager, "scenario_unlocked", [successor])
    scenario.free()
    ScenarioManager.clear_current_scenario()
    assert_true(SaveManager.load_save_slot(SLOT))
    assert_true(ScenarioManager.is_scenario_completed(id), id)
    assert_eq(ScenarioManager.get_next_unlocked_scenario_id(id), successor, id)
    assert_almost_eq(ScenarioManager.get_best_time(id), elapsed, 0.00001, id)
    assert_eq(CurrencyManager.get_level(), entry.player_level, id)
    assert_eq(CurrencyManager.get_xp(), entry.xp, id)


func test_nonpositive_bonus_only_awards_xp_from_scrap(bonus = use_parameters([0, -50])) -> void:
  var scenario := await _start_scenario("scenario_2")
  scenario.completion_bonus_xp = bonus
  CurrencyManager.earn_scrap(60)
  assert_true(await wait_for_signal(scenario.enemy_spawner.all_waves_completed, 4.0))
  assert_eq(ScenarioManager.last_scenario_stats.get("bonus_xp_earned"), 0)
  assert_eq(ScenarioManager.last_scenario_stats.get("xp_gained_from_conversion"), 30)
  assert_eq(CurrencyManager.get_xp(), 30)


func test_missing_scenario_id_still_reaches_victory_without_a_bogus_record() -> void:
  var scenario := await _start_scenario("scenario_2")
  ScenarioManager.clear_current_scenario()
  assert_true(await wait_for_signal(scenario.enemy_spawner.all_waves_completed, 4.0))
  assert_eq(GameManager.current_state, GameManager.GameState.VICTORY)
  assert_true(SaveManager.load_save_slot(SLOT))
  assert_true(ScenarioManager.completed_scenarios.is_empty())
  assert_true(ScenarioManager.scenario_best_times.is_empty())
