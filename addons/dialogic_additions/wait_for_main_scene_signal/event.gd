@tool
class_name ZomNomWaitForMainSceneSignalEvent
extends ZomNomWaitEvent

## Waits for an attempt milestone or an available Scrap balance.


### Settings

## The signal name to wait for on GameManager or CurrencyManager.
var signal_name: String = "enemy_appeared"
var minimum_scrap: int = 0

const TUTORIAL_SIGNALS := [
  "enemy_appeared", "enemy_attacked", "building_placed", "scrap_shooter_placed",
  "wave_cleared", "scrap_changed",
]


#region EXECUTE
################################################################################
func _wait() -> void:
  if signal_name == "scrap_changed":
    while CurrencyManager.get_scrap() < minimum_scrap:
      await CurrencyManager.scrap_changed
    return

  var milestones := {
    "enemy_appeared": GameManager.has_enemy_appeared,
    "enemy_attacked": GameManager.was_enemy_attacked,
    "building_placed": GameManager.was_building_placed,
    "scrap_shooter_placed": GameManager.has_placed_scrap_shooter,
    "wave_cleared": GameManager.has_wave_cleared,
  }
  if milestones.get(signal_name, false):
    return

  if not GameManager.has_signal(signal_name):
    push_error("[ZomNom] WaitForMainSceneSignal: GameManager does not have signal '%s'" % signal_name)
    return

  var signal_ref = GameManager.get(signal_name)
  if signal_ref is Signal:
    await signal_ref
    return

  push_error("[ZomNom] WaitForMainSceneSignal: could not resolve signal '%s'" % signal_name)

#endregion


#region INITIALIZE
################################################################################

func _init() -> void:
  event_name = "Wait For Main Scene Signal"
  event_description = "Pauses the timeline until an attempt milestone or Scrap balance is reached."
  set_default_color('Color5')
  event_category = "Zom Nom"
  event_sorting_index = 1

#endregion


#region SAVING/LOADING
################################################################################

func get_shortcode() -> String:
  return "zomnom_wait_main_signal"


func get_shortcode_parameters() -> Dictionary:
  return {
    "signal": {
      "property": "signal_name",
      "default": "enemy_appeared",
      "suggestions": _build_signal_suggestions
    },
    "scrap": {"property": "minimum_scrap", "default": 0},
  }


func _build_signal_suggestions() -> Dictionary:
  var suggestions := {}
  for signal_name_option in TUTORIAL_SIGNALS:
    suggestions[signal_name_option] = {"value": signal_name_option}
  return suggestions

#endregion


#region EDITOR REPRESENTATION
################################################################################

func build_event_editor() -> void:
  add_header_label("Wait for gameplay signal:")
  var options: Array[Dictionary] = []
  for signal_name_option in TUTORIAL_SIGNALS:
    options.append({"label": signal_name_option, "value": signal_name_option})
  add_header_edit("signal_name", ValueType.FIXED_OPTIONS, {
    "left_text": "",
    "options": options
  })
  add_body_edit("minimum_scrap", ValueType.NUMBER, {"left_text": "Minimum Scrap:", "mode": 1, "min": 0},
    'signal_name == "scrap_changed"')

#endregion
