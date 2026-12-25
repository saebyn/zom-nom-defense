extends Control

const STEAM_PAGE_URL := ""

var _next_scenario_id := ""

@onready var completion_time_label = %Panel/MarginContainer/VBoxContainer/CompletionTimeLabel
@onready var best_time_label = %Panel/MarginContainer/VBoxContainer/BestTimeLabel
@onready var buildings_reclaimed_label = %Panel/MarginContainer/VBoxContainer/BuildingsReclaimedLabel
@onready var scrap_reclaimed_label = %Panel/MarginContainer/VBoxContainer/ScrapReclaimedLabel
@onready var remaining_scrap_label = %Panel/MarginContainer/VBoxContainer/RemainingScrapLabel
@onready var converted_to_xp_label = %Panel/MarginContainer/VBoxContainer/ConvertedToXPLabel
@onready var bonus_xp_label = %Panel/MarginContainer/VBoxContainer/BonusXPLabel
@onready var total_xp_label = %Panel/MarginContainer/VBoxContainer/TotalXPLabel
@onready var current_level_label = %Panel/MarginContainer/VBoxContainer/CurrentLevelLabel
@onready var next_scenario_button: Button = %NextScenarioButton
@onready var scenario_selection_button: Button = %ScenarioSelectionButton

func _ready():
  # Initially hide the victory menu
  visible = false
  
  %MainMenuButton.pressed.connect(GameManager.return_to_main_menu)
  if not STEAM_PAGE_URL.is_empty():
    %WishlistButton.visible = true
    %WishlistButton.pressed.connect(OS.shell_open.bind(STEAM_PAGE_URL))
  $Scroll.resized.connect(_layout_panels)
  _layout_panels()

  # Connect to GameManager state changes
  GameManager.game_state_changed.connect(_on_game_state_changed)


func _layout_panels() -> void:
  # Stack the panels when UI scaling leaves too little horizontal space.
  var panels: BoxContainer = %Panels
  var width: float = %Panel.get_combined_minimum_size().x + %DemoPanel.get_combined_minimum_size().x
  panels.vertical = $Scroll.size.x < width + panels.get_theme_constant("separation")


func _on_game_state_changed(new_state: GameManager.GameState):
  match new_state:
    GameManager.GameState.VICTORY:
      var scenario := ScenarioManager.get_scenario_metadata(ScenarioManager.get_current_scenario_id())
      %DemoPanel.visible = scenario.get("ends_demo", false)
      %ScenarioName.visible = %DemoPanel.visible
      %ScenarioName.text = scenario.get("name", "")
      _update_stats()
      _update_next_scenario()
      visible = true
      var primary_button := next_scenario_button if next_scenario_button.visible else scenario_selection_button
      primary_button.grab_focus()
    _:
      visible = false


func _update_stats() -> void:
  var stats = ScenarioManager.last_scenario_stats
  
  if stats.is_empty():
    MyLogger.warn("VictoryMenu", "No scenario stats available")
    return
  
  # Format and display completion time
  var completion_time = stats.get("completion_time", 0.0)
  completion_time_label.text = "Completion Time: %s" % _format_time(completion_time)
  
  # Display best time
  var scenario_id = stats.get("scenario_id", "")
  var best_time = ScenarioManager.get_best_time(scenario_id)
  if best_time > 0.0:
    var is_new_record = stats.get("is_new_record", false)
    var record_indicator = " ⭐" if is_new_record else ""
    best_time_label.text = "Best Time: %s%s" % [_format_time(best_time), record_indicator]
  else:
    best_time_label.text = "Best Time: --:--"
  
  # Display building reclaim stats
  var buildings_count = stats.get("buildings_reclaimed", 0)
  buildings_reclaimed_label.text = "Buildings Reclaimed: %d" % buildings_count
  
  var scrap_reclaimed = stats.get("scrap_reclaimed", 0)
  scrap_reclaimed_label.text = "Scrap Reclaimed: +%d" % scrap_reclaimed
  
  # Display scrap conversion stats
  var scrap_converted = stats.get("scrap_converted", 0)
  remaining_scrap_label.text = "Remaining Scrap: %d" % scrap_converted
  
  var xp_from_conversion = stats.get("xp_gained_from_conversion", 0)
  converted_to_xp_label.text = "Converted to XP: +%d ✨" % xp_from_conversion
  
  # Display bonus XP
  var bonus_xp = stats.get("bonus_xp_earned", 0)
  if bonus_xp > 0:
    bonus_xp_label.text = "Completion Bonus: +%d XP ⭐" % bonus_xp
    bonus_xp_label.visible = true
  else:
    bonus_xp_label.visible = false
  
  # Total XP earned (conversion + bonus)
  var total_xp = xp_from_conversion + bonus_xp
  total_xp_label.text = "Total XP Earned: %d" % total_xp
  
  # Display current level and progress
  var current_level = CurrencyManager.get_level()
  var current_xp = CurrencyManager.get_xp()
  var xp_for_next_level = CurrencyManager.get_xp_for_next_level()
  current_level_label.text = "Current Level: %d (%d / %d XP)" % [current_level, current_xp, xp_for_next_level]


func _update_next_scenario() -> void:
  _next_scenario_id = ScenarioManager.get_next_unlocked_scenario_id(ScenarioManager.get_current_scenario_id())
  next_scenario_button.visible = not _next_scenario_id.is_empty()
  if next_scenario_button.visible:
    var metadata := ScenarioManager.get_scenario_metadata(_next_scenario_id)
    next_scenario_button.text = "Next Scenario: %s" % metadata.get("name", _next_scenario_id)
  # Give Scenario Selection the same emphasis as Next Scenario on the final Victory.
  scenario_selection_button.add_theme_font_size_override("font_size", 16 if next_scenario_button.visible else 22)
  scenario_selection_button.size_flags_stretch_ratio = 1.0 if next_scenario_button.visible else 1.5


func _on_next_scenario_pressed() -> void:
  if not _next_scenario_id.is_empty():
    GameManager.start_scenario(_next_scenario_id)


## Format seconds to MM:SS
func _format_time(seconds: float) -> String:
  var minutes = int(seconds) / 60
  var remaining_seconds = int(seconds) % 60
  return "%d:%02d" % [minutes, remaining_seconds]


func _on_replay_scenario_pressed() -> void:
  GameManager.restart_scenario()


func _on_scenario_selection_pressed() -> void:
  GameManager.return_to_scenario_selection()
