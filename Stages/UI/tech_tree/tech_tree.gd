extends Control
class_name UI_TechTree

const TechNodeCardScene := preload("res://Stages/UI/tech_tree/tech_node_card.tscn")
const BRANCH_ORDER := ["Offensive", "Defensive", "Economy", "Support", "Click", "Advanced"]
const MODAL_FRACTION := Vector2(0.85, 0.80)
const MODAL_MAX_SIZE := Vector2(1350, 850)

@onready var modal: PanelContainer = %Modal
@onready var level_label: Label = %PlayerLevel
@onready var scrap_label: Label = %ScrapBalance
@onready var bypass_warning: PanelContainer = %BypassWarning
@onready var scroll_container: ScrollContainer = %MapScroll
@onready var tech_grid: GridContainer = %TechGrid
@onready var arrows: Control = %Arrows
@onready var detail_hint: Label = %DetailHint
@onready var detail_panel: VBoxContainer = %DetailPanel
@onready var detail_scroll: ScrollContainer = %DetailScroll
@onready var detail_name: Label = %DetailName
@onready var detail_branch: Label = %DetailBranch
@onready var detail_description: Label = %DetailDescription
@onready var detail_requirements: Label = %DetailRequirements
@onready var detail_cost: Label = %DetailCost
@onready var detail_unlocks: Label = %DetailUnlocks
@onready var detail_exclusivity: Label = %DetailExclusivity
@onready var unlock_button: Button = %UnlockButton
@onready var close_button: Button = %CloseButton
@onready var confirmation_dialog: ConfirmationDialog = $ConfirmationDialog

var selected_tech_id := ""
var tech_node_cards: Dictionary[String, UI_TechNodeCard] = {}
var _pending_unlock_id := ""

func _ready() -> void:
  GameManager.game_state_changed.connect(_on_game_state_changed)
  TechTreeManager.tech_unlocked.connect(func(_tech_id: String): _refresh_progression())
  TechTreeManager.progression_loaded.connect(_refresh_progression)
  CurrencyManager.scrap_changed.connect(func(_amount: int): _refresh_progression())
  CurrencyManager.level_up.connect(func(_level: int): _refresh_progression())
  CurrencyManager.progression_loaded.connect(_refresh_progression)

  close_button.pressed.connect(_on_close_pressed)
  unlock_button.pressed.connect(_on_unlock_button_pressed)
  confirmation_dialog.confirmed.connect(_on_confirmation_accepted)
  confirmation_dialog.canceled.connect(func(): _pending_unlock_id = "")
  confirmation_dialog.window_input.connect(_on_confirmation_input)

  resized.connect(_resize_modal)
  tech_grid.sort_children.connect(tech_grid.queue_redraw)
  tech_grid.sort_children.connect(arrows.queue_redraw)
  tech_grid.draw.connect(_draw_map_cells)
  arrows.draw.connect(_draw_prerequisites)
  arrows.resized.connect(arrows.queue_redraw)
  _build_progression_map()
  _resize_modal()
  if GameManager.current_state == GameManager.GameState.IN_TECH_TREE:
    _on_game_state_changed(GameManager.current_state)
  else:
    _refresh_progression()

func _resize_modal() -> void:
  modal.custom_minimum_size = (size * MODAL_FRACTION).min(MODAL_MAX_SIZE).floor()

func _on_game_state_changed(new_state: GameManager.GameState) -> void:
  visible = new_state == GameManager.GameState.IN_TECH_TREE
  if visible:
    _refresh_progression()
    close_button.grab_focus()
  else:
    confirmation_dialog.hide()
    _pending_unlock_id = ""

func _input(event: InputEvent) -> void:
  if not is_visible_in_tree() or GameManager.current_state != GameManager.GameState.IN_TECH_TREE:
    return
  _handle_close_input(event, get_viewport())

func _on_confirmation_input(event: InputEvent) -> void:
  # An exclusive Window receives its own keyboard events, not those of the parent viewport.
  _handle_close_input(event, confirmation_dialog)

func _handle_close_input(event: InputEvent, viewport: Viewport) -> void:
  var escape := event.is_action_pressed("toggle_in_game_menu", true) or event.is_action_pressed("ui_cancel")
  if not escape and not event.is_action_pressed("toggle_tech_tree", true):
    return
  viewport.set_input_as_handled()
  if not event.is_echo():
    if escape and confirmation_dialog.visible:
      _cancel_confirmation()
    else:
      _on_close_pressed()

func _cancel_confirmation() -> void:
  confirmation_dialog.hide()
  _pending_unlock_id = ""
  unlock_button.grab_focus()

func _build_progression_map() -> void:
  var branches := {}
  var levels: Array[int] = []
  for tech: Resource_TechNode in TechTreeManager.tech_nodes.values():
    if not branches.has(tech.branch_name):
      branches[tech.branch_name] = {}
    var branch: Dictionary = branches[tech.branch_name]
    if not branch.has(tech.level_requirement):
      branch[tech.level_requirement] = []
    branch[tech.level_requirement].append(tech)
    if tech.level_requirement not in levels:
      levels.append(tech.level_requirement)
  levels.sort()

  # Keep the wireframe's branch order, but include any new branches from resources.
  var extra_branches := branches.keys()
  extra_branches.sort()
  var branch_names: Array = []
  for branch_name in BRANCH_ORDER:
    if branches.has(branch_name):
      branch_names.append(branch_name)
      extra_branches.erase(branch_name)
  branch_names.append_array(extra_branches)

  tech_grid.columns = levels.size() + 1
  _add_grid_heading("Branch", Vector2(92, 40))
  for level in levels:
    _add_grid_heading("Player Level %d" % level, Vector2(216, 40))
  for branch_name: String in branch_names:
    _add_grid_heading(branch_name if not branch_name.is_empty() else "Other", Vector2(92, 78))
    for level in levels:
      var cell := VBoxContainer.new()
      cell.alignment = BoxContainer.ALIGNMENT_CENTER
      cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
      cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
      cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
      cell.custom_minimum_size = Vector2(216, 78)
      cell.add_theme_constant_override("separation", 8)
      tech_grid.add_child(cell)
      cell.item_rect_changed.connect(arrows.queue_redraw)

      var techs: Array = branches[branch_name].get(level, [])
      techs.sort_custom(func(a: Resource_TechNode, b: Resource_TechNode):
        return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
      if not techs.is_empty():
        # The gaps around the stack leave room for the lines and cell dividers.
        _add_cell_spacer(cell)
        for tech: Resource_TechNode in techs:
          _create_tech_node_card(tech, cell)
        _add_cell_spacer(cell)

func _add_grid_heading(text: String, minimum: Vector2) -> void:
  var heading := Label.new()
  heading.text = text
  heading.custom_minimum_size = minimum
  heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
  heading.size_flags_vertical = Control.SIZE_FILL
  heading.add_theme_color_override("font_color", Color(0.82, 0.88, 0.83))
  tech_grid.add_child(heading)

func _add_cell_spacer(cell: VBoxContainer) -> void:
  var spacer := Control.new()
  spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
  cell.add_child(spacer)

func _create_tech_node_card(tech: Resource_TechNode, cell: VBoxContainer) -> void:
  var card := TechNodeCardScene.instantiate() as UI_TechNodeCard
  cell.add_child(card)
  tech_node_cards[tech.id] = card
  card.setup(tech)
  card.selected.connect(_on_tech_node_selected.bind(tech.id))
  card.unlock_requested.connect(_on_tech_node_unlock_requested.bind(tech.id))
  # Card moves can happen in a later container sort, even without a grid size change.
  card.item_rect_changed.connect(arrows.queue_redraw)

func _draw_map_cells() -> void:
  for i in range(tech_grid.get_child_count()):
    var cell := tech_grid.get_child(i) as Control
    var color := Color(0.12, 0.20, 0.22)
    if i < tech_grid.columns or i % tech_grid.columns == 0:
      color = Color(0.19, 0.29, 0.30)
    elif i % (2 * tech_grid.columns) < tech_grid.columns:
      color = Color(0.14, 0.23, 0.24)
    tech_grid.draw_rect(cell.get_rect(), color)

func _draw_prerequisites() -> void:
  for path in _prerequisite_paths():
    _draw_arrow(path)

func _prerequisite_paths() -> Array[PackedVector2Array]:
  var paths: Array[PackedVector2Array] = []
  var origin := arrows.global_position
  for card: UI_TechNodeCard in tech_node_cards.values():
    var destination := card.get_global_rect()
    destination.position -= origin
    for required_id in card.tech.prerequisite_tech_ids:
      var prerequisite := tech_node_cards.get(required_id) as UI_TechNodeCard
      if prerequisite:
        var source := prerequisite.get_global_rect()
        source.position -= origin
        paths.append(_arrow_path(source, destination))
  return paths

func _arrow_path(source: Rect2, destination: Rect2) -> PackedVector2Array:
  # Feed each card at the middle of its nearest side, using the gutter before its column.
  var forward := source.position.x <= destination.position.x
  var start := Vector2(source.end.x if forward else source.position.x, source.get_center().y)
  var finish := Vector2(destination.position.x if forward else destination.end.x, destination.get_center().y)
  var bend := finish.x + (-12.0 if forward else 12.0)
  if source.position.x == destination.position.x:
    # Prerequisites stacked in one column connect around the right of the stack.
    finish.x = destination.end.x
    bend = maxf(start.x, finish.x) + 12.0
  return PackedVector2Array([start, Vector2(bend, start.y), Vector2(bend, finish.y), finish])

func _draw_arrow(path: PackedVector2Array) -> void:
  var color := Color(0.91, 0.73, 0.47)
  var tip := path[-1]
  var direction := signf(tip.x - path[-2].x)
  path[-1].x -= 6.0 * direction
  arrows.draw_polyline(path, color, 2.0, true)
  arrows.draw_colored_polygon(PackedVector2Array([
    tip, tip + Vector2(-7.0 * direction, -4.0), tip + Vector2(-7.0 * direction, 4.0)
  ]), color)

func _refresh_progression() -> void:
  level_label.text = "Player Level %d" % CurrencyManager.get_level()
  scrap_label.text = "%d Scrap" % CurrencyManager.get_scrap()
  bypass_warning.visible = TechTreeManager.are_requirements_bypassed()
  for tech_id in tech_node_cards:
    _update_tech_node_card(tech_id)
  _update_detail_panel()

func _update_tech_node_card(tech_id: String) -> void:
  var state := UI_TechNodeCard.NodeState.LOCKED
  if TechTreeManager.is_tech_unlocked(tech_id):
    state = UI_TechNodeCard.NodeState.UNLOCKED
  elif TechTreeManager.is_tech_locked(tech_id):
    state = UI_TechNodeCard.NodeState.PERMANENTLY_LOCKED
  elif TechTreeManager.can_unlock_tech(tech_id):
    state = UI_TechNodeCard.NodeState.AVAILABLE
  tech_node_cards[tech_id].update_state(state)

func _on_tech_node_selected(tech_id: String) -> void:
  if tech_node_cards.has(selected_tech_id):
    tech_node_cards[selected_tech_id].set_selected(false)
  selected_tech_id = tech_id
  tech_node_cards[tech_id].set_selected(true)
  detail_scroll.scroll_vertical = 0
  _update_detail_panel()

func _on_tech_node_unlock_requested(tech_id: String) -> void:
  _on_tech_node_selected(tech_id)
  _attempt_unlock(tech_id)

func _update_detail_panel() -> void:
  var tech := TechTreeManager.get_tech_node(selected_tech_id)
  detail_panel.visible = tech != null
  detail_hint.visible = tech == null
  if not tech:
    return
  detail_name.text = tech.display_name
  detail_branch.text = tech.branch_name
  detail_description.text = tech.description

  var requirements := PackedStringArray()
  requirements.append(_requirement("Player Level %d" % tech.level_requirement,
    CurrencyManager.get_level() >= tech.level_requirement))
  for prereq_id in tech.prerequisite_tech_ids:
    requirements.append(_requirement(_tech_name(prereq_id), TechTreeManager.is_tech_unlocked(prereq_id)))
  for branch_name in tech.requires_branch_completion:
    requirements.append(_requirement("Complete %s" % branch_name, TechTreeManager.is_branch_completed(branch_name)))
  detail_requirements.text = "Requirements:\n%s" % "\n".join(requirements)
  if tech.scrap_cost > 0:
    var cost := "%d Scrap" % tech.scrap_cost
    if TechTreeManager.is_tech_unlocked(tech.id):
      detail_cost.text = "Cost: %s (paid)" % cost
    else:
      detail_cost.text = "Cost:\n%s" % _requirement(cost, CurrencyManager.get_scrap() >= tech.scrap_cost)
  else:
    detail_cost.text = "Cost: Free"

  var building_names := PackedStringArray()
  for building_type in BuildingRegistry.get_buildings_requiring_tech(tech.id):
    building_names.append(building_type.name)
  building_names.sort()
  var unlocks := PackedStringArray()
  if not building_names.is_empty():
    unlocks.append("• Buildings: %s" % ", ".join(building_names))
  if tech.player_attack_effect:
    unlocks.append("• Player click effect")
  detail_unlocks.text = "Unlocks:\n%s" % ("\n".join(unlocks) if not unlocks.is_empty() else "None")

  var exclusive_names := _exclusive_names(tech)
  detail_exclusivity.text = ""
  if not exclusive_names.is_empty():
    detail_exclusivity.text = "Mutually exclusive with: %s." % ", ".join(exclusive_names)
  var locked_by := _find_what_locked_tech(tech.id)
  if not locked_by.is_empty():
    if not detail_exclusivity.text.is_empty():
      detail_exclusivity.text += "\n"
    detail_exclusivity.text += "Permanently locked by %s." % locked_by
  detail_exclusivity.visible = not detail_exclusivity.text.is_empty()

  unlock_button.disabled = true
  if TechTreeManager.is_tech_unlocked(tech.id):
    unlock_button.text = "Already Unlocked"
  elif TechTreeManager.is_tech_locked(tech.id):
    unlock_button.text = "Permanently Locked"
  elif TechTreeManager.can_unlock_tech(tech.id):
    unlock_button.text = "Unlock"
    unlock_button.disabled = false
  else:
    unlock_button.text = "Cannot Unlock"

func _requirement(text: String, met: bool) -> String:
  return "%s %s" % ["✓" if met else "✗", text]

func _tech_name(tech_id: String) -> String:
  var tech := TechTreeManager.get_tech_node(tech_id)
  return tech.display_name if tech else tech_id

func _exclusive_names(tech: Resource_TechNode) -> PackedStringArray:
  var names := PackedStringArray()
  for exclusive_id in tech.mutually_exclusive_with:
    names.append(_tech_name(exclusive_id))
  return names

func _find_what_locked_tech(tech_id: String) -> String:
  for other_id in TechTreeManager.unlocked_tech_ids:
    var other_tech := TechTreeManager.get_tech_node(other_id)
    if other_tech and tech_id in other_tech.mutually_exclusive_with:
      return other_tech.display_name
  return ""

func _on_unlock_button_pressed() -> void:
  _attempt_unlock(selected_tech_id)

func _attempt_unlock(tech_id: String) -> void:
  if tech_id.is_empty() or not TechTreeManager.can_unlock_tech(tech_id):
    return
  var tech := TechTreeManager.get_tech_node(tech_id)
  if not tech.mutually_exclusive_with.is_empty():
    _show_exclusive_warning(tech)
  else:
    _unlock_tech(tech_id)

func _show_exclusive_warning(tech: Resource_TechNode) -> void:
  _pending_unlock_id = tech.id
  var message := "Unlocking '%s' will permanently lock:\n\n" % tech.display_name
  for exclusive_name in _exclusive_names(tech):
    message += "  • %s\n" % exclusive_name
  message += "\nThis cannot be undone. Continue?"
  confirmation_dialog.dialog_text = message
  confirmation_dialog.popup_centered()

func _on_confirmation_accepted() -> void:
  var tech_id := _pending_unlock_id
  _pending_unlock_id = ""
  if not tech_id.is_empty():
    _unlock_tech(tech_id)

func _unlock_tech(tech_id: String) -> void:
  if TechTreeManager.unlock_tech(tech_id):
    if GameManager.current_state == GameManager.GameState.MAIN_MENU:
      SaveManager.save_menu_tech_choices()
    MyLogger.info("TechTree", "Successfully unlocked tech: %s" % tech_id)
  else:
    MyLogger.warn("TechTree", "Failed to unlock tech: %s" % tech_id)

func _on_close_pressed() -> void:
  GameManager.close_tech_tree()
