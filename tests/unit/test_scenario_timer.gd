extends GutTest

## Unit tests for Scenario timer functionality
## Tests accurate time tracking, pause handling, and integration with scenario completion

# Test-specific Scenario class that allows controlling pause state
class TestScenario extends Stage_Scenario:
  var _test_is_paused: bool = false
  
  func _is_paused() -> bool:
    return _test_is_paused
  
  func set_test_paused(paused: bool) -> void:
    _test_is_paused = paused

var scenario_instance: TestScenario

func before_each():
  # Create a test Scenario instance with controllable pause state
  scenario_instance = TestScenario.new()
  # Keep the spawner off-tree so only the test starts Waves.
  scenario_instance.enemy_spawner = autofree(System_EnemySpawner.new())
  add_child_autofree(scenario_instance)
  
  # Set up the scenario
  ScenarioManager.set_current_scenario_id("scenario_1")
  GameManager.set_game_state(GameManager.GameState.PLAYING)

func after_each():
  GameManager.resume_game()
  ScenarioManager.clear_current_scenario()
  GameManager.set_game_state(GameManager.GameState.MAIN_MENU)

func _start_wave() -> void:
  scenario_instance.enemy_spawner.wave_started.emit(autofree(System_Wave.new()))

## Basic Timer Functionality Tests

func test_timer_starts_at_zero():
  # Assert
  assert_eq(scenario_instance.scenario_elapsed_time, 0.0, "Timer should start at 0")
  assert_false(scenario_instance.is_timing, "Timer should not be running initially")
  assert_false(scenario_instance.timer_started, "Timer should not have started yet")

func test_timer_starts_on_first_wave():
  # Arrange
  assert_false(scenario_instance.timer_started, "Timer not started initially")
  
  # Act - Simulate first wave starting
  _start_wave()
  
  # Assert
  assert_true(scenario_instance.timer_started, "Timer should be started after first wave")
  assert_true(scenario_instance.is_timing, "Timer should be running")
  assert_eq(scenario_instance.scenario_elapsed_time, 0.0, "Elapsed time should start at 0")

func test_timer_accumulates_time():
  # Arrange
  _start_wave()
  
  # Act - Simulate time passing via _process
  scenario_instance._process(1.0) # 1 second
  scenario_instance._process(0.5) # 0.5 seconds
  scenario_instance._process(0.5) # 0.5 seconds
  
  # Assert
  assert_almost_eq(scenario_instance.scenario_elapsed_time, 2.0, 0.01, "Timer should accumulate 2 seconds")
  assert_true(scenario_instance.is_timing, "Timer should still be running")

func test_timer_stops_on_scenario_completion():
  # Arrange
  _start_wave()
  scenario_instance._process(5.0) # Simulate 5 seconds passing
  
  # Act
  var elapsed = scenario_instance._stop_timer()
  
  # Assert
  assert_almost_eq(elapsed, 5.0, 0.01, "Should return elapsed time")
  assert_false(scenario_instance.is_timing, "Timer should be stopped")
  assert_almost_eq(scenario_instance.scenario_elapsed_time, 5.0, 0.01, "Elapsed time should be preserved")

func test_timer_doesnt_accumulate_when_stopped():
  # Arrange
  _start_wave()
  scenario_instance._process(3.0)
  scenario_instance._stop_timer()
  
  # Act - Process more time after stopping
  scenario_instance._process(10.0)
  
  # Assert
  assert_almost_eq(scenario_instance.scenario_elapsed_time, 3.0, 0.01, "Time should not accumulate after stopping")

## Pause Handling Tests

func test_timer_pauses_when_game_paused():
  # Arrange
  _start_wave()
  scenario_instance._process(2.0) # 2 seconds
  
  # Act - Pause the game using test control
  scenario_instance.set_test_paused(true)
  scenario_instance._process(5.0) # This time should NOT count
  
  # Assert
  assert_almost_eq(scenario_instance.scenario_elapsed_time, 2.0, 0.01, "Time should not accumulate while paused")
  assert_true(scenario_instance.is_timing, "Timer should still be marked as 'timing'")

func test_timer_resumes_when_game_unpaused():
  # Arrange
  _start_wave()
  scenario_instance._process(2.0)
  
  # Act - Pause using test control
  scenario_instance.set_test_paused(true)
  scenario_instance._process(5.0) # Should not accumulate
  
  # Resume
  scenario_instance.set_test_paused(false)
  scenario_instance._process(3.0) # Should accumulate
  
  # Assert
  assert_almost_eq(scenario_instance.scenario_elapsed_time, 5.0, 0.01, "Should accumulate 2 + 3 seconds (not the paused 5)")

func test_timer_handles_multiple_pause_resume_cycles():
  # Arrange
  _start_wave()
  
  # Act - Use test pause control for multiple pause/resume cycles
  scenario_instance._process(1.0) # +1 = 1
  scenario_instance.set_test_paused(true)
  scenario_instance._process(10.0) # Ignored
  scenario_instance.set_test_paused(false)
  scenario_instance._process(2.0) # +2 = 3
  scenario_instance.set_test_paused(true)
  scenario_instance._process(20.0) # Ignored
  scenario_instance.set_test_paused(false)
  scenario_instance._process(1.5) # +1.5 = 4.5
  
  # Assert
  assert_almost_eq(scenario_instance.scenario_elapsed_time, 4.5, 0.01, "Should only count time when not paused")

## Integration Tests

func test_get_elapsed_time_returns_current_time():
  # Arrange
  _start_wave()
  scenario_instance._process(7.3)
  
  # Act
  var elapsed = scenario_instance.get_elapsed_time()
  
  # Assert
  assert_almost_eq(elapsed, 7.3, 0.01, "Should return current elapsed time")
  assert_true(scenario_instance.is_timing, "Timer should still be running")

func test_timer_only_starts_once():
  # Act - Try to start timer multiple times
  _start_wave()
  scenario_instance._process(2.0)
  _start_wave()
  scenario_instance._process(1.0)
  _start_wave()
  scenario_instance._process(1.0)
  
  # Assert
  assert_almost_eq(scenario_instance.scenario_elapsed_time, 4.0, 0.01, "Should accumulate all time from first start")

func test_timer_stops_on_game_over():
  # Arrange
  _start_wave()
  scenario_instance._process(3.0)
  
  # Act - Trigger game over
  scenario_instance.survivor_count = 1
  scenario_instance.on_survivor_died(null, "test")
  
  # Assert
  assert_false(scenario_instance.is_timing, "Timer should stop on game over")
  assert_almost_eq(scenario_instance.scenario_elapsed_time, 3.0, 0.01, "Time should be preserved")
