extends GutTest

var original_stats: Dictionary
var original_progression: Dictionary
var original_achievements: Dictionary
var original_scrap: int
var original_waves: int
var original_state: GameManager.GameState

func before_each() -> void:
  original_state = GameManager.current_state
  GameManager.current_state = GameManager.GameState.PLAYING
  original_stats = StatsManager.get_save_data().duplicate(true)
  original_waves = StatsManager.waves_completed
  original_progression = CurrencyManager.get_save_data()
  original_scrap = CurrencyManager.get_scrap()
  original_achievements = AchievementManager.get_save_data()
  CurrencyManager.reset_data()
  StatsManager.reset_data()
  AchievementManager.reset_data()

func after_each() -> void:
  GameManager.current_state = original_state
  CurrencyManager.load_data(original_progression)
  CurrencyManager.current_scrap = original_scrap
  StatsManager.load_data(original_stats)
  StatsManager.waves_completed = original_waves
  AchievementManager.load_data(original_achievements)

func test_unlocks_once_at_threshold_and_survives_reload(
  example = use_parameters([
    ["first_blood", 1, 0.0],
    ["zombie_slayer", 50, 0.98],
    ["constructor", 1, 0.0],
    ["building_10", 10, 0.9],
    ["click_happy", 5, 0.8],
    ["scrap_collector", 100, 0.99],
    ["wave_rider", 1, 0.0],
    ["level_up", 100, 0.5],
  ])
) -> void:
  var id: String = example[0]
  var threshold: int = example[1]
  var advance: Callable
  match id:
    "first_blood", "zombie_slayer":
      advance = StatsManager.track_enemy_defeated.bind("basic")
    "constructor", "building_10":
      advance = StatsManager.track_building_placed.bind("crate")
    "click_happy":
      StatsManager.track_click_performed() # A miss shouldn't count.
      advance = StatsManager.track_enemy_click
    "scrap_collector":
      CurrencyManager.refund_scrap(1)
      advance = CurrencyManager.earn_scrap.bind(1)
    "wave_rider":
      advance = func(): ScenarioManager.wave_changed.emit("scenario_1", StatsManager.waves_completed + 1)
    "level_up":
      advance = CurrencyManager.earn_xp.bind(1)

  for i in threshold - 1:
    advance.call()
  assert_false(AchievementManager.is_achievement_unlocked(id))
  assert_almost_eq(AchievementManager.get_achievement_progress(id), example[2], 0.001)
  watch_signals(AchievementManager)
  advance.call()
  assert_true(AchievementManager.is_achievement_unlocked(id))
  assert_signal_emitted_with_parameters(AchievementManager, "achievement_unlocked", [AchievementManager.get_achievement(id)])

  var saved = JSON.parse_string(JSON.stringify(AchievementManager.get_save_data()))
  AchievementManager.reset_data()
  AchievementManager.load_data(saved)
  assert_true(AchievementManager.is_achievement_unlocked(id))
  assert_eq(AchievementManager.get_achievement_progress(id), 1.0)
  advance.call()
  assert_signal_emit_count(AchievementManager, "achievement_unlocked", 1)
