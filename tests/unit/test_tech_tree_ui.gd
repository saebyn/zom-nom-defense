extends GutTest

## Unit tests for TechTree UI
## Tests tech tree UI initialization, node selection, and unlock functionality

const HUD_SCENE := preload("res://Stages/UI/main_ui/ui.tscn")
var viewport: SubViewport
var hud: MainUI
var tech_tree: UI_TechTree

const BYPASS_SETTING = "zom_nom_defense/debug/bypass_tech_requirements"
var _previous_bypass_setting: bool
var _previous_state: GameManager.GameState
var _previous_paused: bool
var _previous_currency: Vector3i
var _previous_tech: Dictionary

func before_each():
  _previous_bypass_setting = ProjectSettings.get_setting(BYPASS_SETTING, false)
  _previous_state = GameManager.current_state
  _previous_paused = GameManager.is_paused()
  _previous_currency = Vector3i(CurrencyManager.current_scrap, CurrencyManager.current_xp, CurrencyManager.current_level)
  _previous_tech = TechTreeManager.get_save_data().duplicate(true)
  ProjectSettings.set_setting(BYPASS_SETTING, false)
  TechTreeManager.reset_tech_tree()
  CurrencyManager.current_scrap = 100
  CurrencyManager.current_xp = 0
  CurrencyManager.current_level = 1
  GameManager.set_game_state(GameManager.GameState.PLAYING)
  GameManager.resume_game()

  viewport = SubViewport.new()
  viewport.size = Vector2i(1280, 720)
  viewport.gui_embed_subwindows = true
  add_child_autofree(viewport)
  hud = HUD_SCENE.instantiate()
  hud.process_mode = Node.PROCESS_MODE_ALWAYS
  viewport.add_child(hud)
  tech_tree = hud.get_node("TechTree")
  GameManager.open_tech_tree()
  await wait_process_frames(3)

func after_each():
  GameManager.close_tech_tree()
  GameManager.set_game_state(_previous_state)
  get_tree().paused = _previous_paused
  ProjectSettings.set_setting(BYPASS_SETTING, _previous_bypass_setting)
  CurrencyManager.current_scrap = _previous_currency.x
  CurrencyManager.current_xp = _previous_currency.y
  CurrencyManager.current_level = _previous_currency.z
  TechTreeManager.load_data(_previous_tech)

func test_tech_tree_initializes():
  # Assert
  assert_not_null(tech_tree, "Tech tree should be instantiated")
  assert_true(tech_tree is UI_TechTree, "Should be a TechTree instance")

func test_modal_shows_debug_warning_only_while_tech_requirements_are_bypassed() -> void:
  assert_false(_has_visible_tech_bypass_warning(), "Normal play should not show a debug warning")

  GameManager.close_tech_tree()
  ProjectSettings.set_setting(BYPASS_SETTING, true)
  _press_action("toggle_tech_tree")
  assert_true(_has_visible_tech_bypass_warning(), "Opening with the bypass enabled should warn the player")

  GameManager.close_tech_tree()
  ProjectSettings.set_setting(BYPASS_SETTING, false)
  _press_action("toggle_tech_tree")
  assert_false(_has_visible_tech_bypass_warning(), "Reopening with the bypass disabled should hide the warning")

func _has_visible_tech_bypass_warning() -> bool:
  for label: Label in tech_tree.find_children("*", "Label"):
    if label.is_visible_in_tree() and label.text == "Debug: Tech requirements and Scrap costs are bypassed.":
      return true
  return false

func test_tech_tree_loads_all_nodes():
  # Assert - verify that tech node cards were created
  assert_gt(tech_tree.tech_node_cards.size(), 0, "Should create tech node cards")
  assert_eq(tech_tree.tech_node_cards.size(), TechTreeManager.tech_nodes.size(), "Should create one card per tech node")
  for tech_id: String in tech_tree.tech_node_cards:
    var tech := TechTreeManager.get_tech_node(tech_id)
    assert_true(tech.player_attack_effect != null or not BuildingRegistry.get_buildings_requiring_tech(tech_id).is_empty(),
      "Expected %s to provide a click effect or gate a registered building" % tech_id)

func test_detail_panel_hidden_initially():
  # Assert
  assert_false(tech_tree.detail_panel.visible, "Detail panel should be hidden initially")

func test_selecting_tech_node_shows_details():
  tech_tree.tech_node_cards["tur_scrap_shooter"].selected.emit()

  assert_true(tech_tree.detail_panel.visible, "Detail panel should be visible after selection")
  assert_eq(tech_tree.detail_name.text, "Scrap Shooter", "Tech name should be displayed")
  assert_eq(tech_tree.detail_unlocks.text, "Unlocks:\n• Buildings: Scrap Shooter",
    "The unlock list should name the registered building, not show its internal ID")

  tech_tree.tech_node_cards["clk_double_tap"].selected.emit()
  assert_eq(tech_tree.detail_unlocks.text, "Unlocks:\n• Player click effect",
    "A click-only node should not list any buildings")

func test_unlock_button_enabled_for_available_tech():
  # Arrange
  CurrencyManager.current_level = 1
  tech_tree._on_tech_node_selected("tur_scrap_shooter")
  
  # Assert
  assert_false(tech_tree.unlock_button.disabled, "Unlock button should be enabled for available tech")
  assert_eq(tech_tree.unlock_button.text, "Unlock", "Button should show 'Unlock'")

func test_unlock_button_disabled_for_unlocked_tech():
  # Arrange
  CurrencyManager.current_level = 1
  TechTreeManager.unlock_tech("tur_scrap_shooter")
  tech_tree._on_tech_node_selected("tur_scrap_shooter")
  
  # Assert
  assert_true(tech_tree.unlock_button.disabled, "Unlock button should be disabled for unlocked tech")
  assert_eq(tech_tree.unlock_button.text, "Already Unlocked", "Button should show 'Already Unlocked'")

func test_unlock_button_disabled_for_locked_tech():
  # Arrange
  CurrencyManager.current_level = 1
  
  # Act - select a tech that requires level 3
  tech_tree.tech_node_cards["clk_double_tap"].selected.emit()
  
  # Assert
  assert_true(tech_tree.unlock_button.disabled, "Unlock button should be disabled for locked tech")

func test_unlock_button_updates_when_scrap_threshold_reached():
  # Arrange - select a tech with insufficient scrap (tur_scrap_shooter costs 75 scrap)
  CurrencyManager.current_level = 1
  CurrencyManager.current_scrap = 0
  tech_tree._on_tech_node_selected("tur_scrap_shooter")
  assert_true(tech_tree.unlock_button.disabled, "Unlock button should be disabled with insufficient scrap")
  
  # Act - simulate earning scrap (outside the tech tree) then reopening the tech tree
  GameManager.close_tech_tree()
  CurrencyManager.current_scrap = 75
  _press_action("toggle_tech_tree")
  await wait_process_frames(2)
  
  # Assert - unlock button should now reflect that the tech can be unlocked
  assert_false(tech_tree.unlock_button.disabled, "Unlock button should be enabled when tech tree is reopened after scrap threshold is reached")
  assert_eq(tech_tree.unlock_button.text, "Unlock", "Button should show 'Unlock'")

func test_tech_node_card_state_updates_on_unlock():
  # Arrange
  CurrencyManager.current_level = 1
  var card = tech_tree.tech_node_cards.get("tur_scrap_shooter")
  assert_not_null(card, "Card should exist")
  
  # Act - unlock the tech
  TechTreeManager.unlock_tech("tur_scrap_shooter")
  await wait_process_frames(2)
  
  # Assert - card state should update
  assert_eq(card.current_state, UI_TechNodeCard.NodeState.UNLOCKED, "Card should show as unlocked")

func test_tech_node_card_state_updates_on_lock():
  # Arrange
  CurrencyManager.current_level = 3
  TechTreeManager.unlock_tech("clk_hydraulic_mouse")
  
  # Act - unlock a mutually exclusive tech
  assert_true(TechTreeManager.unlock_tech("clk_double_tap"))
  await wait_process_frames(2)
  
  # Assert - mutually exclusive tech card should update
  var shock_click_card = tech_tree.tech_node_cards["clk_shock_click"]
  assert_eq(shock_click_card.current_state, UI_TechNodeCard.NodeState.PERMANENTLY_LOCKED, "Card should show as permanently locked")

func test_progression_map_places_cards_in_branch_and_player_level_cells():
  var grid := tech_tree.tech_grid
  assert_eq(grid.columns, 4)
  assert_eq(grid.get_child_count(), 20, "Header and every branch must have all four columns")
  assert_eq(grid.get_child(0).text, "Branch")
  for i in range(1, 4):
    assert_eq(grid.get_child(i).text, "Player Level %d" % i)
  var expected := {
    "Offensive": [["tur_scrap_shooter"], [], []],
    "Defensive": [["ob_crates"], ["ob_spike_barricade"], ["ob_electric_fence"]],
    "Support": [[], ["sup_overcharger"], ["sup_cooldown_beacon", "sup_range_amp"]],
    "Click": [["clk_hydraulic_mouse"], [], ["clk_double_tap", "clk_shock_click"]],
  }
  var index := 4
  for branch: String in expected:
    assert_eq(grid.get_child(index).text, branch)
    index += 1
    for expected_ids: Array in expected[branch]:
      var cell := grid.get_child(index) as VBoxContainer
      assert_not_null(cell, "Empty cells must still be represented by a VBoxContainer")
      if not cell:
        return
      var actual_ids := []
      for card in cell.get_children():
        if card is UI_TechNodeCard:
          actual_ids.append(card.tech.id)
      assert_eq(actual_ids, expected_ids)
      index += 1

func test_optional_icons_use_the_same_fixed_slot():
  var illustrated := tech_tree.tech_node_cards["tur_scrap_shooter"]
  var unillustrated := tech_tree.tech_node_cards["ob_crates"]
  assert_eq(illustrated.icon.texture, illustrated.tech.icon)
  assert_null(unillustrated.icon.texture)
  assert_eq(illustrated.icon.size, Vector2(32, 32))
  assert_eq(unillustrated.icon.size, illustrated.icon.size)

func test_prerequisite_arrows_connect_the_defensive_chain_and_support_and_click_forks():
  var paths := tech_tree._prerequisite_paths()
  var expected_edges := [
    ["ob_crates", "ob_spike_barricade"],
    ["ob_spike_barricade", "ob_electric_fence"],
    ["sup_overcharger", "sup_cooldown_beacon"],
    ["sup_overcharger", "sup_range_amp"],
    ["clk_hydraulic_mouse", "clk_double_tap"],
    ["clk_hydraulic_mouse", "clk_shock_click"],
  ]
  assert_eq(paths.size(), expected_edges.size(), "Only prerequisites should be connected")
  var origin := tech_tree.arrows.global_position
  for edge in expected_edges:
    var source := tech_tree.tech_node_cards[edge[0]].get_global_rect()
    var destination := tech_tree.tech_node_cards[edge[1]].get_global_rect()
    var start := Vector2(source.end.x, source.get_center().y) - origin
    var finish := Vector2(destination.position.x, destination.get_center().y) - origin
    assert_true(paths.any(func(path): return path[0] == start and path[-1] == finish),
      "%s should connect to %s at the middle of their facing sides" % edge)

func test_details_show_exclusivity_and_which_requirements_are_met():
  tech_tree.tech_node_cards["clk_shock_click"].selected.emit()
  assert_eq(tech_tree.detail_description.text, "Player clicks now splash damage in a small area of effect.")
  assert_eq(tech_tree.detail_exclusivity.text, "Mutually exclusive with: Double Tap.")
  assert_eq(tech_tree.detail_requirements.text, "Requirements:\n✗ Player Level 3\n✗ Hydraulic Mouse")
  assert_eq(tech_tree.detail_cost.text, "Cost: Free")

  CurrencyManager.current_level = 3
  CurrencyManager.level_up.emit(3)
  assert_eq(tech_tree.detail_requirements.text, "Requirements:\n✓ Player Level 3\n✗ Hydraulic Mouse")
  TechTreeManager.unlock_tech("clk_hydraulic_mouse", true)
  tech_tree.tech_node_cards["clk_double_tap"].selected.emit()
  assert_eq(tech_tree.detail_exclusivity.text, "Mutually exclusive with: Shock Click.")
  assert_eq(tech_tree.detail_requirements.text, "Requirements:\n✓ Player Level 3\n✓ Hydraulic Mouse")
  assert_eq(tech_tree.level_label.text, "Player Level 3")
  assert_false(tech_tree.unlock_button.disabled, "Unlocking a prerequisite should refresh its dependent")

  tech_tree.tech_node_cards["tur_scrap_shooter"].selected.emit()
  assert_eq(tech_tree.detail_cost.text, "Cost:\n✓ 75 Scrap")
  assert_true(CurrencyManager.spend_scrap(50))
  assert_eq(tech_tree.scrap_label.text, "50 Scrap")
  assert_eq(tech_tree.detail_cost.text, "Cost:\n✗ 75 Scrap")
  assert_true(tech_tree.unlock_button.disabled)

func test_double_click_unlocks_available_tech():
  # Arrange
  CurrencyManager.current_level = 1
  var card = tech_tree.tech_node_cards.get("tur_scrap_shooter")
  assert_not_null(card, "Card should exist")
  watch_signals(card)
  
  # Ensure card is in AVAILABLE state
  card.update_state(UI_TechNodeCard.NodeState.AVAILABLE)
  
  # Act - simulate double-click
  var event = InputEventMouseButton.new()
  event.button_index = MOUSE_BUTTON_LEFT
  event.pressed = true
  event.double_click = true
  card._gui_input(event)
  
  # Assert
  assert_signal_emitted(card, "unlock_requested", "Double-click should emit unlock_requested signal")

func test_double_click_does_nothing_on_locked_tech():
  # Arrange
  var card = tech_tree.tech_node_cards.get("clk_double_tap")
  assert_not_null(card, "Card should exist")
  watch_signals(card)
  
  # Ensure card is in LOCKED state
  card.update_state(UI_TechNodeCard.NodeState.LOCKED)
  
  # Act - simulate double-click
  var event = InputEventMouseButton.new()
  event.button_index = MOUSE_BUTTON_LEFT
  event.pressed = true
  event.double_click = true
  card._gui_input(event)
  
  # Assert
  assert_signal_not_emitted(card, "unlock_requested", "Double-click on locked tech should not emit unlock_requested")
  assert_signal_emitted(card, "selected", "Should still emit selected signal")

func test_single_click_still_selects_tech():
  # Arrange
  CurrencyManager.current_level = 1
  var card = tech_tree.tech_node_cards.get("tur_scrap_shooter")
  assert_not_null(card, "Card should exist")
  watch_signals(card)
  
  # Act - simulate single click
  var event = InputEventMouseButton.new()
  event.button_index = MOUSE_BUTTON_LEFT
  event.pressed = true
  event.double_click = false
  card._gui_input(event)
  
  # Assert
  assert_signal_emitted(card, "selected", "Single-click should emit selected signal")
  assert_signal_not_emitted(card, "unlock_requested", "Single-click should not emit unlock_requested")

func test_small_viewport_scrolls_the_map_and_arrow_layer_without_moving_the_header_or_details():
  viewport.size = Vector2i(840, 500)
  tech_tree.tech_node_cards["clk_shock_click"].selected.emit()
  await wait_process_frames(5)
  var modal_rect := tech_tree.modal.get_global_rect()
  assert_eq(modal_rect.size, Vector2(714, 400))
  assert_eq(modal_rect.get_center(), Vector2(viewport.size) / 2.0)

  var header_rect := tech_tree.close_button.get_global_rect()
  var detail_rect := tech_tree.detail_panel.get_global_rect()
  var card := tech_tree.tech_node_cards["clk_shock_click"]
  var card_position := card.global_position
  var arrow_origin := tech_tree.arrows.global_position
  var paths_before_scroll := tech_tree._prerequisite_paths()
  assert_eq(arrow_origin, tech_tree.tech_grid.global_position)

  tech_tree.scroll_container.scroll_horizontal = 64
  tech_tree.scroll_container.scroll_vertical = 64
  await wait_process_frames(3)
  assert_eq(card.global_position, card_position - Vector2(64, 64))
  assert_eq(tech_tree.arrows.global_position, arrow_origin - Vector2(64, 64))
  assert_eq(tech_tree._prerequisite_paths(), paths_before_scroll, "Arrow endpoints should remain fixed relative to the grid")
  assert_eq(tech_tree.close_button.get_global_rect(), header_rect)
  assert_eq(tech_tree.detail_panel.get_global_rect(), detail_rect)

  viewport.size = Vector2i(2600, 1600)
  await wait_process_frames(5)
  assert_eq(tech_tree.modal.size, Vector2(1350, 850))
  assert_eq(tech_tree.modal.get_global_rect().get_center(), Vector2(viewport.size) / 2.0)

func test_modal_dismissal_restores_prior_pause_state(
  dismissal = use_parameters(["Close", "Escape", "Hotkey"])
) -> void:
  for was_paused in [false, true]:
    GameManager.close_tech_tree()
    if was_paused:
      GameManager.pause_game()
    _press_action("toggle_tech_tree")
    assert_true(tech_tree.visible, "The hotkey should open the tech tree even when manually paused")
    assert_true(GameManager.is_paused())
    await wait_process_frames(2)
    match dismissal:
      "Close": _click(tech_tree.close_button.get_global_rect().get_center())
      "Escape": _press_action("toggle_in_game_menu")
      "Hotkey": _press_action("toggle_tech_tree")
    assert_false(tech_tree.visible)
    assert_eq(GameManager.current_state, GameManager.GameState.PLAYING, "Dismissal must not open the pause menu")
    assert_eq(GameManager.is_paused(), was_paused)

func test_escape_cancels_confirmation_before_closing_tech_tree():
  CurrencyManager.current_level = 3
  TechTreeManager.unlock_tech("clk_hydraulic_mouse", true)
  tech_tree.tech_node_cards["clk_shock_click"].selected.emit()
  _click(tech_tree.unlock_button.get_global_rect().get_center())
  assert_true(tech_tree.confirmation_dialog.visible)
  assert_string_contains(tech_tree.confirmation_dialog.dialog_text, "Double Tap")

  _press_action("toggle_in_game_menu")
  assert_false(tech_tree.confirmation_dialog.visible)
  assert_true(tech_tree.visible)
  assert_true(GameManager.is_paused())
  assert_false(TechTreeManager.is_tech_unlocked("clk_shock_click"))
  _press_action("toggle_in_game_menu")
  assert_false(tech_tree.visible)
  assert_false(GameManager.is_paused())

func test_hotkey_closes_the_tech_tree_even_during_confirmation():
  CurrencyManager.current_level = 3
  TechTreeManager.unlock_tech("clk_hydraulic_mouse", true)
  tech_tree.tech_node_cards["clk_double_tap"].selected.emit()
  _click(tech_tree.unlock_button.get_global_rect().get_center())
  assert_true(tech_tree.confirmation_dialog.visible)
  _press_action("toggle_tech_tree")
  assert_false(tech_tree.confirmation_dialog.visible)
  assert_false(tech_tree.visible)
  assert_false(GameManager.is_paused())
  assert_false(TechTreeManager.is_tech_unlocked("clk_double_tap"))

func test_backdrop_and_speed_shortcut_do_not_reach_gameplay():
  var underlying_button := Button.new()
  underlying_button.size = Vector2(50, 50)
  hud.add_child(underlying_button)
  hud.move_child(underlying_button, tech_tree.get_index())
  watch_signals(underlying_button)
  _click(Vector2(12, 12))
  assert_signal_not_emitted(underlying_button, "pressed")
  assert_true(tech_tree.visible, "Backdrop clicks must not dismiss the modal")
  assert_eq(underlying_button.get_focus_mode_with_override(), Control.FOCUS_NONE)
  assert_true(tech_tree.close_button.has_focus())

  Input.action_press("game_speed_increase")
  await wait_process_frames(2)
  Input.action_release("game_speed_increase")
  assert_true(GameManager.is_paused(), "The speed shortcut must not resume gameplay behind the modal")

func _press_action(action: String) -> void:
  var event := InputMap.action_get_events(action)[0].duplicate() as InputEventKey
  event.pressed = true
  viewport.push_input(event, true)
  event = event.duplicate()
  event.pressed = false
  viewport.push_input(event, true)

func _click(point: Vector2) -> void:
  var motion := InputEventMouseMotion.new()
  motion.position = point
  viewport.push_input(motion, true)
  for pressed in [true, false]:
    var event := InputEventMouseButton.new()
    event.position = point
    event.button_index = MOUSE_BUTTON_LEFT
    event.pressed = pressed
    viewport.push_input(event, true)
