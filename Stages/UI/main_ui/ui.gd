extends Control
class_name MainUI

signal building_spawn_requested(building: Resource_BuildingType)
signal minimap_ground_updated(regions: Array[PackedVector3Array])

@onready var spawn_indicator: Control = $SpawnIndicator
@onready var hotbar: UI_Hotbar = $Hotbar
@onready var controller_hint: Label = $ControllerHint
var _hint_placing := false
@onready var stats_display: Control = $StatsDisplay
@onready var fps_overlay: Control = $FpsOverlay
@onready var sound_effect_display: Control = $SoundEffectDisplay
@onready var pause_menu: UI_PauseMenu = $PauseMenuLayer/PauseMenu
@onready var cursor_tooltip: Control = $CursorTooltip
@onready var cursor_tooltip_label: Label = $CursorTooltip/TooltipLabel


func _ready() -> void:
  GameManager.game_state_changed.connect(_update_focus)
  _update_focus(GameManager.current_state)


func _update_focus(state: GameManager.GameState) -> void:
  # Keep Tab and directional navigation in the modal, which opts back into focus.
  focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if state in [
    GameManager.GameState.IN_TECH_TREE, GameManager.GameState.IN_HOTBAR_CUSTOMIZER
  ] else Control.FOCUS_BEHAVIOR_INHERITED


func _unhandled_input(event: InputEvent) -> void:
  if GameManager.current_state == GameManager.GameState.IN_HOTBAR_CUSTOMIZER:
    return
  if event.is_action_pressed("toggle_in_game_menu") or (
      GameManager.current_state == GameManager.GameState.IN_GAME_MENU and event.is_action_pressed("ui_cancel")):
    get_viewport().set_input_as_handled()
    if not pause_menu.close_submenu():
      GameManager.toggle_in_game_menu()
  elif event.is_action_pressed("toggle_tech_tree") and GameManager.is_playing():
    get_viewport().set_input_as_handled()
    _toggle_tech_tree()


func _process(_delta: float) -> void:
  if not GameManager.is_playing() or Dialogic.Text.is_textbox_visible():
    controller_hint.hide()
    return
  _update_controller_hint()
  if Input.is_action_just_pressed("toggle_stats"):
    _toggle_stats_display()
  elif Input.is_action_just_pressed("toggle_fps"):
    _toggle_fps_overlay()
  elif Input.is_action_just_pressed("toggle_sound_effects"):
    _toggle_sound_effect_display()


func _update_controller_hint() -> void:
  if not ControllerPointer.using_controller or hotbar.pause_feedback.visible:
    controller_hint.hide()
    return
  var placing := hotbar.placement != null and hotbar.placement.busy
  if controller_hint.visible and placing == _hint_placing:
    return
  _hint_placing = placing
  controller_hint.show()
  if placing:
    controller_hint.text = "%s: Place    %s / %s: Rotate    %s: Cancel" % [
      _pad_label("place_building"), _pad_label("place_rotate_left"),
      _pad_label("place_rotate_right"), _pad_label("place_cancel")]
  else:
    controller_hint.text = "Right stick: Aim    %s: Attack or collect    %s / %s: Hotbar" % [
      _pad_label("attack_or_collect"), _pad_label("hotbar_previous"), _pad_label("hotbar_next")]

func _pad_label(action: StringName) -> String:
  for event in InputMap.action_get_events(action):
    if event is InputEventJoypadButton or event is InputEventJoypadMotion:
      return UI_KeybindButton.controller_label(event)
  return "Unbound"

func _input(event: InputEvent) -> void:
  if event is InputEventMouseMotion:
    cursor_tooltip.position = event.position


func request_building_spawn(building: Resource_BuildingType) -> void:
  MyLogger.info("UI", "Requesting building spawn: %s" % building.name)
  building_spawn_requested.emit(building)

## Called when an enemy spawns to show the spawn indicator (legacy)
func _on_enemy_spawned(enemy: Node3D) -> void:
  if spawn_indicator and spawn_indicator.has_method("show_spawn_notification"):
    spawn_indicator.show_spawn_notification(enemy)
  # Also update wave progress if we have a current wave
  if spawn_indicator and spawn_indicator.has_method("_update_wave_display"):
    spawn_indicator._update_wave_display()

## Called when a wave starts to show wave information
func _on_wave_started(wave: System_Wave, wave_number: int, total_waves: int) -> void:
  if spawn_indicator and spawn_indicator.has_method("show_wave_started"):
    spawn_indicator.show_wave_started(wave, wave_number, total_waves)

## Called when a wave is completed
func _on_wave_completed(wave: System_Wave, wave_number: int) -> void:
  if spawn_indicator and spawn_indicator.has_method("show_wave_completed"):
    spawn_indicator.show_wave_completed(wave, wave_number)

## Called when a building is removed to show removal feedback
func show_building_removed(refund_amount: int) -> void:
  if spawn_indicator and spawn_indicator.has_method("show_building_removed"):
    spawn_indicator.show_building_removed(refund_amount)

## Toggle the tech tree UI visibility
func _toggle_tech_tree() -> void:
  MyLogger.info("UI", "Toggling Tech Tree UI")
  if GameManager.current_state == GameManager.GameState.IN_TECH_TREE:
    GameManager.close_tech_tree()
  elif GameManager.is_playing():
    GameManager.open_tech_tree()

## Toggle the stats display visibility
func _toggle_stats_display() -> void:
  if stats_display:
    stats_display.toggle_visibility()
    MyLogger.info("UI", "Stats display toggled: %s" % ("visible" if stats_display.visible else "hidden"))

## Toggle the FPS overlay visibility
func _toggle_fps_overlay() -> void:
  if fps_overlay:
    fps_overlay.toggle_visibility()
    MyLogger.info("UI", "FPS overlay toggled: %s" % ("visible" if fps_overlay.visible else "hidden"))

## Toggle the sound effect display visibility
func _toggle_sound_effect_display() -> void:
  if sound_effect_display:
    sound_effect_display.toggle_display()
    MyLogger.info("UI", "Sound effect display toggled: %s" % ("visible" if sound_effect_display.visible else "hidden"))


## Methods to respond to building placement events,
## which can be connected to the BuildingPlacement signals

func building_placement_status(status: Utility_BuildingPlacement.BuildingPlacementStatus) -> void:
  if status == Utility_BuildingPlacement.BuildingPlacementStatus.NONE:
    cursor_tooltip.visible = false
  else:
    cursor_tooltip.visible = true

  match status:
    Utility_BuildingPlacement.BuildingPlacementStatus.NO_PLACEABLE_BUILDING:
      cursor_tooltip_label.text = "No placeable building selected."
    Utility_BuildingPlacement.BuildingPlacementStatus.OUTSIDE_BORDER:
      cursor_tooltip_label.text = "Cannot place building outside the border."
    Utility_BuildingPlacement.BuildingPlacementStatus.BUILDING_COLLISION:
      cursor_tooltip_label.text = "Cannot place building here: Collides with another building."
    Utility_BuildingPlacement.BuildingPlacementStatus.NO_TERRAIN_SUPPORT:
      cursor_tooltip_label.text = "Cannot place building here: Invalid terrain support."
    Utility_BuildingPlacement.BuildingPlacementStatus.INSUFFICIENT_CLEARANCE:
      cursor_tooltip_label.text = "Cannot place building here: Insufficient clearance."
    Utility_BuildingPlacement.BuildingPlacementStatus.INSUFFICIENT_FUNDS:
      cursor_tooltip_label.text = "Cannot place building here: Insufficient funds."
