extends Control

class_name UI_MainMenu

## Main menu scene that handles navigation between different game states
## Sets the initial game state to MAIN_MENU and provides buttons for starting the game

const SettingsMenuScene = preload("res://Common/UI/settings_menu/settings_menu.tscn")
const TechTreeScene = preload("res://Stages/UI/tech_tree/tech_tree.tscn")
const AchievementListScene = preload("res://Stages/UI/achievement_list/achievement_list.tscn")
const MainMenuTips = preload("res://Stages/UI/main_menu/main_menu_tips.gd")
const TIP_SECONDS_PER_WORD := 2.0

@export var tips: Array[String] = MainMenuTips.TIPS.duplicate()

@onready var version_label: Label = $Version
@onready var current_song_label: Label = $CurrentSongLabel
@onready var tip_label: Label = $Tip
@onready var tip_timer: Timer = $TipTimer
@onready var save_slot_button: Button = $CurrentSave
@onready var play_button: Button = $LeftMenu/ButtonInset/Actions/Play
@onready var achievements_button: Button = $LeftMenu/ButtonInset/Actions/SecondaryInset/SecondaryActions/AchievementsButton
@onready var settings_button: Button = $LeftMenu/ButtonInset/Actions/SecondaryInset/SecondaryActions/UtilityRow/SettingsButton

var settings_menu = null
var tech_tree_ui = null
var achievement_list_ui = null
var _next_tip_index := 0

func _ready():
  # Set the initial game state when the main menu loads
  GameManager.set_game_state(GameManager.GameState.MAIN_MENU)
  MyLogger.info("MainMenu", "Main menu loaded")

  var version := str(ProjectSettings.get_setting("application/config/version", ""))
  version_label.text = "Dev build" if version.is_empty() else "v" + version
  
  # Restore the active Save Slot before reading any progression.
  # This must happen before clearing scenario state
  var has_save_slot := SaveManager.initialize_active_slot()
  play_button.disabled = not has_save_slot
  achievements_button.focus_neighbor_bottom = achievements_button.get_path_to(settings_button)
  if has_save_slot:
    play_button.grab_focus()
  else:
    save_slot_button.grab_focus()
  if has_save_slot:
    save_slot_button.text = "Save Slot %d" % SaveManager.current_save_slot
    save_slot_button.tooltip_text = "Change Save Slot"
  
  # Clear any active scenario (we're at menu, not in gameplay)
  # This happens after loading the save to ensure clean menu state
  ScenarioManager.clear_current_scenario()
  
  # Make sure the game is not paused
  get_tree().paused = false
  
  # Create and add settings menu
  _setup_settings_menu()

  AudioManager.song_started.connect(_on_song_change)
  _on_song_change(AudioManager.current_song)

  tips = tips.filter(func(tip: String) -> bool: return not tip.strip_edges().is_empty())
  _show_next_tip()

func _show_next_tip() -> void:
  if tips.is_empty():
    tip_label.text = ""
    return

  var tip := tips[_next_tip_index]
  tip_label.text = "Tip: " + tip
  _next_tip_index = (_next_tip_index + 1) % tips.size()
  var word_count := tip.replace("\t", " ").replace("\n", " ").replace("\r", " ").split(" ", false).size()
  tip_timer.start(TIP_SECONDS_PER_WORD * word_count)

func _setup_settings_menu():
  settings_menu = SettingsMenuScene.instantiate()
  add_child(settings_menu)
  settings_menu.closed.connect(_on_settings_menu_closed)

func _on_start_button_pressed():
  if play_button.disabled:
    return
  MyLogger.info("MainMenu", "Start button pressed")
  
  # Check how many scenarios are unlocked
  var unlocked_scenarios: Array[String] = []
  var scenario_ids = ScenarioManager.get_all_scenario_ids()
  for scenario_id in scenario_ids:
    if ScenarioManager.is_scenario_unlocked(scenario_id):
      unlocked_scenarios.append(scenario_id)
  
  # If only one scenario is unlocked, go directly to it
  # Otherwise show scenario selection screen
  if unlocked_scenarios.size() == 1:
    var scenario_id = unlocked_scenarios[0]
    MyLogger.info("MainMenu", "Only one scenario unlocked (%s) - starting directly" % scenario_id)
    GameManager.start_scenario(scenario_id)
  elif unlocked_scenarios.size() > 1:
    MyLogger.info("MainMenu", "Multiple scenarios unlocked - showing scenario select")
    _show_scenario_select()
  else:
    # Fallback: This should never happen as scenario_1 is always unlocked,
    # but handle gracefully just in case
    MyLogger.warn("MainMenu", "No scenarios unlocked - starting scenario_1 as fallback")
    GameManager.start_scenario("scenario_1")

func _on_settings_button_pressed():
  MyLogger.info("MainMenu", "Settings button pressed")
  if settings_menu:
    focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
    settings_menu.show_menu()

func _on_settings_menu_closed():
  focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
  settings_button.grab_focus()
  MyLogger.debug("MainMenu", "Settings menu closed")

func _on_tech_tree_button_pressed():
  MyLogger.info("MainMenu", "Tech Tree button pressed")
  _show_tech_tree()

func _show_tech_tree():
  # Create tech tree UI if not already open
  if tech_tree_ui == null:
    tech_tree_ui = TechTreeScene.instantiate()
    add_child(tech_tree_ui)
    tech_tree_ui.closed.connect(_on_tech_tree_closed)
  else:
    tech_tree_ui.visible = true

func _on_tech_tree_closed():
  MyLogger.debug("MainMenu", "Tech tree closed")
  tech_tree_ui = null

func _on_achievements_button_pressed():
  MyLogger.info("MainMenu", "Achievements button pressed")
  _show_achievements()

func _show_achievements():
  focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
  # Create achievement list UI if not already open
  if achievement_list_ui == null:
    achievement_list_ui = AchievementListScene.instantiate()
    add_child(achievement_list_ui)
    achievement_list_ui.closed.connect(_on_achievement_list_closed)
  else:
    achievement_list_ui.visible = true

func _on_achievement_list_closed():
  focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
  achievements_button.grab_focus()
  MyLogger.debug("MainMenu", "Achievement list closed")
  achievement_list_ui = null

func _on_save_slot_button_pressed():
  MyLogger.info("MainMenu", "Opening Save Slot picker")
  _show_save_slot_selection()

func _on_exit_button_pressed():
  MyLogger.info("MainMenu", "Exit button pressed - quitting game")
  get_tree().quit()

## Show scenario selection screen
func _show_scenario_select():
  var scenario_select_path = "res://Stages/UI/scenario_select/scenario_select.tscn"
  MyLogger.info("MainMenu", "Loading scenario select scene: %s" % scenario_select_path)
  
  var error = get_tree().change_scene_to_file(scenario_select_path)
  if error != OK:
    MyLogger.error("MainMenu", "Failed to load scenario select scene: %s (Error: %d)" % [scenario_select_path, error])

## Show save slot selection screen
func _show_save_slot_selection():
  var save_slot_path = "res://Stages/UI/save_slot_selection/save_slot_selection.tscn"
  MyLogger.info("MainMenu", "Loading save slot selection scene: %s" % save_slot_path)
  
  var error = get_tree().change_scene_to_file(save_slot_path)
  if error != OK:
    MyLogger.error("MainMenu", "Failed to load save slot selection scene: %s (Error: %d)" % [save_slot_path, error])


func _on_song_change(song_name: String):
  if song_name != "":
    current_song_label.text = "Current track: " + song_name
  else:
    current_song_label.text = "Current track: None"
