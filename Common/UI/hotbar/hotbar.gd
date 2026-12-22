"""
Hotbar.gd

A dynamic hotbar component that displays available building types and allows quick access.
Supports both mouse clicks and keyboard shortcuts for building selection.
Includes configuration capabilities to change which buildings are in which slots.
"""
extends Control
class_name UI_Hotbar

signal building_selected(building: Resource_BuildingType)

const REJECTION_SOUND_COOLDOWN_MS := 350
const Customizer := preload("res://Common/UI/hotbar/hotbar_customizer.gd")

@export var max_slots: int = 6 # Maximum number of hotbar slots
@export var spacing: int = 8 # Spacing between slots
@export var button_scene: PackedScene # Scene for individual hotbar buttons

@onready var slots_container: HBoxContainer = $SlotsContainer
@onready var customizer: Customizer = $CustomizerLayer/Customizer
@onready var pause_feedback: PanelContainer = $PauseFeedback
@onready var pause_feedback_timer: Timer = $PauseFeedbackTimer
@onready var rejection_audio: AudioStreamPlayer = $RejectionAudio

var slot_building_ids: Array[String] = [] ## Building IDs for each slot
var slot_buttons: Array[HotbarButton] = [] ## Button references for each slot
var _last_rejection_sound_ms := -REJECTION_SOUND_COOLDOWN_MS
var _pending_landings: Array[int] = []
var placement: Utility_BuildingPlacement
var _last_slot := -1

func _ready() -> void:
  _setup_ui()
  _connect_signals()
  _populate_default_hotbar()
  set_process(false)

func _process(_delta: float) -> void:
  # Monitor active rejection feedback, including while gameplay is paused.
  if not _can_show_feedback() or (pause_feedback.visible and not GameManager.is_paused()):
    _hide_pause_feedback()
  elif not pause_feedback.visible and not rejection_audio.playing:
    set_process(false)

func _can_show_feedback() -> bool:
  return (GameManager.is_playing() and is_visible_in_tree()
    and not Dialogic.Text.is_textbox_visible())

func _show_pause_feedback(slot_index: int) -> void:
  if not _can_show_feedback():
    return
  # Hover tooltips otherwise cover the notice above the hotbar.
  for button in slot_buttons:
    button.hide_tooltip()
  pause_feedback.show()
  # Reuse one notice and timer; repeated attempts extend it without stacking effects.
  pause_feedback_timer.start()
  _show_rejection_feedback(slot_index)

func _show_rejection_feedback(slot_index: int) -> void:
  if not _can_show_feedback():
    return
  slot_buttons[slot_index].show_rejection_feedback()
  var now := Time.get_ticks_msec()
  if now - _last_rejection_sound_ms >= REJECTION_SOUND_COOLDOWN_MS:
    AudioManager.play_sound(rejection_audio, Resource_SoundEffect.SoundEffect.ERROR)
    _last_rejection_sound_ms = now
  set_process(true)

func _hide_pause_feedback() -> void:
  pause_feedback.hide()
  pause_feedback_timer.stop()
  rejection_audio.stop()
  for button in slot_buttons:
    button.stop_rejection_feedback()
  set_process(false)

func _setup_ui() -> void:
  # Create the container if it doesn't exist
  if not slots_container:
    slots_container = HBoxContainer.new()
    slots_container.name = "SlotsContainer"
    add_child(slots_container)
  
  # Set container properties
  slots_container.add_theme_constant_override("separation", spacing)
  
  # Create hotbar slots
  _create_slots()

func _create_slots() -> void:
  # Clear existing slots
  for button in slot_buttons:
    if is_instance_valid(button):
      button.queue_free()
  slot_buttons.clear()
  
  # Create new slots
  for i in range(max_slots):
    var slot_button = button_scene.instantiate() as HotbarButton
    
    # Connect button signals for both left and right click
    slot_button.pressed.connect(_on_slot_pressed.bind(i))
    slot_button.gui_input.connect(_on_slot_gui_input.bind(i))
    
    slots_container.add_child(slot_button)
    slot_buttons.append(slot_button)

func _connect_signals() -> void:
  # Connect to BuildingRegistry for dynamic updates
  if BuildingRegistry:
    BuildingRegistry.building_types_updated.connect(_on_building_types_updated)
  GameManager.game_state_changed.connect(_on_game_state_changed)
  customizer.close_requested.connect(GameManager.close_hotbar_customizer)
  customizer.building_assigned.connect(set_slot_building)
  customizer.slot_dropped.connect(_move_slot_building)
  for i in range(max_slots):
    customizer.register_slot(slot_buttons[i], i)

func _on_game_state_changed(state: GameManager.GameState) -> void:
  if state != GameManager.GameState.IN_HOTBAR_CUSTOMIZER and customizer.visible:
    customizer.close(self)
  if state != GameManager.GameState.IN_TECH_TREE:
    if state == GameManager.GameState.PLAYING:
      for slot_index in _pending_landings:
        slot_buttons[slot_index].show_landing_feedback()
    _pending_landings.clear()

func _populate_default_hotbar() -> void:
  """Populate hotbar with default buildings from registry"""
  MyLogger.info("Hotbar", "Populating hotbar with default buildings")
  
  # Initialize the slot_building_ids array
  slot_building_ids.clear()
  
  if BuildingRegistry:
    var available = BuildingRegistry.available_building_types
    for i in range(max_slots):
      if i < available.size():
        slot_building_ids.append(available[i].id)
        MyLogger.info("Hotbar", "Setting slot %d to %s" % [i, available[i].name])
      else:
        slot_building_ids.append("") # Empty slot
  else:
    # Fill with empty slots if registry not available
    for i in range(max_slots):
      slot_building_ids.append("")
  
  # Update all slot visuals
  for i in range(max_slots):
    _update_slot_visual(i)

func _get_building_by_id(building_id: String) -> Resource_BuildingType:
  """Get building resource by ID from the registry"""
  if building_id.is_empty() or not BuildingRegistry:
    return null
  
  for building in BuildingRegistry.available_building_types:
    if building.id == building_id:
      return building
  
  return null

func _update_slot_visual(slot_index: int) -> void:
  """Update the visual representation of a slot"""
  if slot_index >= slot_buttons.size() or slot_index >= slot_building_ids.size():
    return
  
  var button = slot_buttons[slot_index]
  var building_id = slot_building_ids[slot_index]
  var building = _get_building_by_id(building_id)

  button.load(slot_index, building)

func _on_slot_pressed(slot_index: int) -> void:
  """Handle left click on slot - select building for placement"""
  if not GameManager.is_playing() or not is_visible_in_tree():
    return
  if slot_index < 0 or slot_index >= slot_buttons.size():
    return
  var building = get_slot_building(slot_index)
  if not building:
    _show_rejection_feedback(slot_index)
    return
  # Block world placement when the game is paused (speed = 0 or in-game menu)
  if GameManager.is_paused():
    _show_pause_feedback(slot_index)
    return
  
  _last_slot = slot_index
  slot_buttons[slot_index].show_selection_feedback()
  AudioManager.play_sound_2d(Resource_SoundEffect.SoundEffect.UI_CONFIRM)
  MyLogger.info("Hotbar", "Selected building: %s from slot %d" % [building.name, slot_index + 1])
  building_selected.emit(building)

func _on_slot_gui_input(event: InputEvent, slot_index: int) -> void:
  """Handle GUI input for advanced slot interactions"""
  if customizer.visible:
    if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
      customizer.select_slot(slot_index)
    return
  if not GameManager.is_playing():
    return
  
  if event is InputEventMouseButton and event.pressed:
    if event.button_index == MOUSE_BUTTON_RIGHT:
      if not Dialogic.Text.is_textbox_visible():
        slot_buttons[slot_index].accept_event()
        _hide_pause_feedback()
        GameManager.open_hotbar_customizer()
        customizer.open(slot_index, slots_container)
    elif event.button_index == MOUSE_BUTTON_LEFT and slot_buttons[slot_index].disabled:
      # Empty slots retain their disabled styling, so they do not emit pressed.
      _on_slot_pressed(slot_index)

func set_slot_building(slot_index: int, building: Resource_BuildingType) -> void:
  """Set a building for a specific slot"""
  if slot_index < 0 or slot_index >= max_slots:
    MyLogger.warn("Hotbar", "Invalid slot index: %d" % slot_index)
    return
  
  # Ensure array is large enough
  while slot_building_ids.size() <= slot_index:
    slot_building_ids.append("")
  
  var building_id = building.id if building else ""
  if slot_building_ids[slot_index] == building_id:
    return
  slot_building_ids[slot_index] = building_id
  _update_slot_visual(slot_index)
  _pending_landings.erase(slot_index)
  if building:
    if GameManager.current_state == GameManager.GameState.IN_TECH_TREE:
      slot_buttons[slot_index].stop_landing_feedback()
      _pending_landings.append(slot_index)
    else:
      slot_buttons[slot_index].show_landing_feedback()

func _move_slot_building(source: int, destination: int) -> void:
  if source == destination:
    return
  var building := get_slot_building(source)
  if not building:
    return
  set_slot_building(source, get_slot_building(destination))
  set_slot_building(destination, building)

func _pressed(event: InputEvent, action: StringName) -> bool:
  if event is InputEventJoypadMotion:
    return Input.is_action_just_pressed_by_event(action, event, true)
  return event.is_action_pressed(action, false, true)

func _input(event: InputEvent) -> void:
  if not GameManager.is_playing() or not is_visible_in_tree() or Dialogic.Text.is_textbox_visible():
    return
  if event is InputEventMouseMotion or not event.is_pressed() or event.is_echo():
    return
  for slot_index in range(mini(max_slots, 6)):
    if _pressed(event, "hotbar_slot_%d" % (slot_index + 1)):
      get_viewport().set_input_as_handled()
      _on_slot_pressed(slot_index)
      return
  if placement and placement.busy:
    return
  var direction := 0
  if _pressed(event, "hotbar_next"):
    direction = 1
  elif _pressed(event, "hotbar_previous"):
    direction = -1
  if direction == 0:
    return
  get_viewport().set_input_as_handled()
  var index := _last_slot if _last_slot >= 0 or direction > 0 else 0
  for step in max_slots:
    index = posmod(index + direction, max_slots)
    if get_slot_building(index):
      _on_slot_pressed(index)
      return

func _on_building_types_updated(added_types: Array[Resource_BuildingType], removed_types: Array[Resource_BuildingType]) -> void:
  MyLogger.info("Hotbar", "Building types updated. Added: %d, Removed: %d" % [added_types.size(), removed_types.size()])

  # Fill existing empty slots first; don't silently replace Buildings that were removed.
  for added in added_types:
    var empty_slot := slot_building_ids.find("")
    if empty_slot == -1:
      break
    set_slot_building(empty_slot, added)

  for removed in removed_types:
    for i in range(max_slots):
      if slot_building_ids[i] == removed.id:
        clear_slot(i)
  if customizer.visible:
    customizer.refresh_buildings()

func get_slot_building(slot_index: int) -> Resource_BuildingType:
  """Get the building for a specific slot"""
  if slot_index < 0 or slot_index >= slot_building_ids.size():
    return null
  
  var building_id = slot_building_ids[slot_index]
  return _get_building_by_id(building_id)

func clear_slot(slot_index: int) -> void:
  """Clear a specific slot"""
  set_slot_building(slot_index, null)
