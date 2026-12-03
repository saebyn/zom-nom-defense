extends Node

# Run against a packaged HUD with the game's own autoloads and imported textures.
func _ready() -> void:
  GameManager.set_game_state(GameManager.GameState.PLAYING)
  var icons_ok := _check_speed_controls($HUD/SpeedControls)
  var tree_ok := _check_tech_tree($HUD/TechTree)
  if icons_ok and tree_ok:
    print("Windows UI smoke test passed")
    get_tree().quit(0)
  else:
    get_tree().quit(1)

func _check_speed_controls(controls: UI_SpeedControls) -> bool:
  var button := controls.pause_button
  var pause_icon := button.icon
  if pause_icon == null or not button.text.is_empty():
    push_error("Playing HUD is missing its graphical Pause button")
    return false
  button.pressed.emit()
  if not GameManager.is_paused() or button.icon == null or button.icon == pause_icon or not button.text.is_empty():
    push_error("Pausing did not switch to a graphical Resume button")
    return false
  button.pressed.emit()
  if GameManager.is_paused() or button.icon != pause_icon:
    push_error("Resuming did not restore the Pause button")
    return false
  return true

func _check_tech_tree(tech_tree: UI_TechTree) -> bool:
  GameManager.open_tech_tree()
  var card := tech_tree.tech_node_cards.get("tur_scrap_shooter") as UI_TechNodeCard
  if not tech_tree.is_visible_in_tree() or card == null or not card.is_visible_in_tree():
    push_error("Opening the Tech Tree did not show the Scrap Shooter card")
    return false
  card.selected.emit()
  if not tech_tree.detail_unlocks.text.contains("Scrap Shooter"):
    push_error("Scrap Shooter card did not show its Building unlock")
    return false
  return true
