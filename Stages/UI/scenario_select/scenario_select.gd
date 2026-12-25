extends Control

class_name UI_ScenarioSelect

## Scenario selection UI that displays available scenarios and handles scenario loading
## Shows completion status and best times, and enforces unlock progression

const ScenarioCardScene = preload("res://Stages/UI/scenario_select/scenario_card.tscn")
const TEST_SCENARIO_ID := "scenario_test"
const MAX_COLUMNS := 3
const CARD_MIN_WIDTH := 300.0
const CARD_SPACING := 15.0

@onready var scenario_container: GridContainer = $MarginContainer/VBoxContainer/ContentScroll/Content/ScenarioGrid
@onready var scenario_scroll: ScrollContainer = $MarginContainer/VBoxContainer/ContentScroll
@onready var back_button: Button = $MarginContainer/VBoxContainer/TopBar/BackButton
@onready var test_scenario_button: Button = $MarginContainer/VBoxContainer/DebugRow/TestScenarioButton

func _ready():
  # Keep the active Save Slot or restore the startup selection.
  SaveManager.initialize_active_slot()

  GameManager.set_game_state(GameManager.GameState.MAIN_MENU)
  MyLogger.info("ScenarioSelect", "Scenario selection screen loaded")
  get_tree().paused = false

  back_button.pressed.connect(_on_back_button_pressed)
  test_scenario_button.pressed.connect(_on_test_scenario_pressed)
  scenario_scroll.resized.connect(_update_scenario_columns)

  _populate_scenarios()
  _update_scenario_columns()

  for card in scenario_container.get_children():
    if not card.play_button.disabled:
      card.play_button.grab_focus()
      return
  back_button.grab_focus()

func _unhandled_input(event: InputEvent) -> void:
  if is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
    get_viewport().set_input_as_handled()
    _on_back_button_pressed()

## Keep future scenarios in the campaign, but not development-only entries.
func _get_campaign_scenario_ids(enabled_ids: Array[String]) -> Array[String]:
  var campaign_ids: Array[String] = []
  for scenario_id in enabled_ids:
    var metadata: Dictionary = ScenarioManager.get_scenario_metadata(scenario_id)
    if not metadata.get("dev_only", false):
      campaign_ids.append(scenario_id)
  return campaign_ids

## Populate the campaign cards separately from the optional debug button.
func _populate_scenarios():
  for child in scenario_container.get_children():
    child.queue_free()

  var enabled_ids: Array[String] = ScenarioManager.get_all_scenario_ids()
  test_scenario_button.visible = enabled_ids.has(TEST_SCENARIO_ID)
  test_scenario_button.disabled = not ScenarioManager.is_scenario_unlocked(TEST_SCENARIO_ID)

  for scenario_id in _get_campaign_scenario_ids(enabled_ids):
    var scenario_card = ScenarioCardScene.instantiate()
    scenario_container.add_child(scenario_card)

    var metadata = ScenarioManager.get_scenario_metadata(scenario_id)
    scenario_card.configure(
      scenario_id,
      metadata.get("name", "Unknown Scenario"),
      metadata.get("description", ""),
      ScenarioManager.is_scenario_unlocked(scenario_id),
      ScenarioManager.is_scenario_completed(scenario_id),
      ScenarioManager.get_best_time(scenario_id),
      metadata.get("loading_art_path", "")
    )
    scenario_card.scenario_selected.connect(_on_scenario_selected)

## Three cards per row at normal desktop widths; wrap on smaller viewports.
## The scroll container accommodates additional campaign rows in the future.
func _update_scenario_columns() -> void:
  if scenario_scroll.size.x <= 0.0:
    return
  # Leave a little room for the vertical scrollbar when content grows.
  var usable_width := maxf(0.0, scenario_scroll.size.x - 20.0)
  var columns := clampi(int((usable_width + CARD_SPACING) / (CARD_MIN_WIDTH + CARD_SPACING)), 1, MAX_COLUMNS)
  scenario_container.columns = columns

func _on_test_scenario_pressed() -> void:
  _on_scenario_selected(TEST_SCENARIO_ID)

## Handle scenario selection
func _on_scenario_selected(scenario_id: String):
  var metadata = ScenarioManager.get_scenario_metadata(scenario_id)
  var scene_path = metadata.get("scene_path", "")

  if not ScenarioManager.is_scenario_unlocked(scenario_id):
    MyLogger.warn("ScenarioSelect", "Attempted to select locked scenario: %s" % scenario_id)
    return

  if scene_path.is_empty():
    MyLogger.error("ScenarioSelect", "Scenario %s has no scene path configured" % scenario_id)
    _show_scenario_unavailable_message(metadata.get("name", scenario_id))
    return

  GameManager.start_scenario(scenario_id)

## Show a message when scenario is not yet available
func _show_scenario_unavailable_message(scenario_name: String):
  MyLogger.info("ScenarioSelect", "Scenario '%s' is coming soon!" % scenario_name)

## Handle back button press - return to main menu
func _on_back_button_pressed():
  MyLogger.info("ScenarioSelect", "Back button pressed - returning to main menu")
  var main_menu_path = "res://Stages/UI/main_menu/main_menu.tscn"
  var error = get_tree().change_scene_to_file(main_menu_path)
  if error != OK:
    MyLogger.error("ScenarioSelect", "Failed to load main menu: %s (Error: %d)" % [main_menu_path, error])
