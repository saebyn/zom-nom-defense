extends GutTest

## Regression coverage for the theme-only Scenario Selection rearrangement.
## Inspect the screen without adding it to the tree to avoid loading a real Save Slot.

const SelectScene = preload("res://Stages/UI/scenario_select/scenario_select.tscn")
const CardScene = preload("res://Stages/UI/scenario_select/scenario_card.tscn")

func test_selection_screen_separates_campaign_endless_and_debug() -> void:
  var screen = SelectScene.instantiate()
  var grid: GridContainer = screen.get_node("MarginContainer/VBoxContainer/ContentScroll/Content/ScenarioGrid")
  var endless: PanelContainer = screen.get_node("MarginContainer/VBoxContainer/ContentScroll/Content/EndlessMode")
  var debug_button: Button = screen.get_node("MarginContainer/VBoxContainer/DebugRow/TestScenarioButton")
  var logo: TextureRect = screen.get_node("MarginContainer/VBoxContainer/TopBar/Logo")

  assert_eq(grid.columns, 3, "The campaign starts with three columns")
  assert_not_null(endless, "Endless Mode has a separate, non-playable teaser panel")
  assert_not_null(debug_button, "Debug uses a plain button outside the campaign")
  assert_ne(debug_button.get_parent(), grid, "Test Scenario is not a campaign card")
  assert_not_null(logo.texture, "Scenario Selection reuses the existing game logo")
  screen.free()

func test_dev_scenario_is_excluded_from_campaign_cards() -> void:
  var screen = SelectScene.instantiate()
  var enabled_ids: Array[String] = ["scenario_1", "scenario_2", "scenario_4", "scenario_test"]

  assert_eq(screen._get_campaign_scenario_ids(enabled_ids),
    ["scenario_1", "scenario_2", "scenario_4"],
    "Development-only scenarios should not appear in the tutorial row")
  screen.free()

func test_completed_card_keeps_play_button_and_best_time() -> void:
  var card = CardScene.instantiate()
  add_child_autofree(card)
  card.configure("scenario_1", "Car Defense", "Defend a person on top of a car.", true, true, 372.0)

  var play: Button = card.get_node("MarginContainer/VBoxContainer/PlayButton")
  var best: Label = card.get_node("MarginContainer/VBoxContainer/BestTimeLabel")
  var requirement: Label = card.get_node("MarginContainer/VBoxContainer/LockMessageLabel")

  assert_true(play.visible, "Completed scenarios can be replayed")
  assert_false(play.disabled)
  assert_true(best.visible)
  assert_eq(best.text, "Best Time: 6:12")
  assert_false(requirement.visible)

func test_available_card_has_play_but_no_best_time() -> void:
  var card = CardScene.instantiate()
  add_child_autofree(card)
  card.configure("scenario_2", "Campfire Survivors", "Protect two survivors next to a campfire.", true, false, 0.0)

  assert_true(card.get_node("MarginContainer/VBoxContainer/PlayButton").visible)
  assert_false(card.get_node("MarginContainer/VBoxContainer/PlayButton").disabled)
  assert_false(card.get_node("MarginContainer/VBoxContainer/BestTimeLabel").visible)
  assert_false(card.get_node("MarginContainer/VBoxContainer/LockMessageLabel").visible)

func test_locked_card_shows_requirement_instead_of_play() -> void:
  var card = CardScene.instantiate()
  add_child_autofree(card)
  card.configure("scenario_4", "Pool Party", "Defend survivors in an inflatable pool.", false, false, 0.0)

  var play: Button = card.get_node("MarginContainer/VBoxContainer/PlayButton")
  var requirement: Label = card.get_node("MarginContainer/VBoxContainer/LockMessageLabel")

  assert_false(play.visible)
  assert_true(play.disabled)
  assert_true(requirement.visible)
  assert_eq(requirement.text, "Complete Campfire Survivors to unlock")

func test_card_replaces_loading_art_with_placeholder_when_missing() -> void:
  var card = CardScene.instantiate()
  add_child_autofree(card)
  var preview: TextureRect = card.get_node("MarginContainer/VBoxContainer/Preview")
  var placeholder: Label = preview.get_node("Placeholder")
  var art_path: String = ScenarioManager.get_scenario_metadata("scenario_1")["loading_art_path"]

  card.configure("scenario_1", "Car Defense", "", true, false, 0.0, art_path)
  assert_not_null(preview.texture)
  assert_false(placeholder.visible)

  card.configure("scenario_2", "Campfire Survivors", "", false, false, 0.0)
  assert_null(preview.texture)
  assert_true(placeholder.visible)
