@tool
class_name ZomNomWaitEvent
extends DialogicEvent

## Base class for all Zom Nom "wait for condition" Dialogic events.
## Handles hiding and showing the dialog textbox around the wait.
## Subclasses implement _wait() with the actual await logic.

var _execution_id := 0


#region EXECUTE
################################################################################

func _execute() -> void:
  var execution_id := _execution_id
  dialogic.Text.hide_textbox()
  await _wait()
  if execution_id != _execution_id:
    return
  dialogic.Text.show_textbox()
  finish()


func _clear_state() -> void:
  _execution_id += 1


## Override in subclasses to implement the actual wait condition.
## This method should contain an await expression.
func _wait() -> void:
  pass

#endregion
