extends GutTest

func test_gameplay_scene_supplies_the_join_queue_command_and_ui() -> void:
  var main: Node = autofree(preload("res://Stages/Game/main/main.tscn").instantiate())
  var bridge: Main_TwitchGameBridge = main.get_node("TwitchGameBridge")
  assert_eq(bridge.joinqueue_command, main.get_node("JoinQueueCommand"))
  assert_eq(bridge.ui, main.get_node("UI"))

func test_twitch_problem_message_can_be_dismissed(
  action = use_parameters(["confirm", "cancel"])
) -> void:
  var ui: MainUI = add_child_autofree(preload("res://Stages/UI/main_ui/ui.tscn").instantiate())
  ui.show_problem_message("Twitch connection lost")
  var dialogs := ui.find_children("*", "AcceptDialog", false, false)
  assert_eq(dialogs.size(), 1)
  if dialogs.is_empty():
    return
  var dialog: AcceptDialog = dialogs[0]
  assert_true(dialog.visible)
  assert_eq(dialog.dialog_text, "Twitch connection lost")
  if action == "confirm":
    dialog.get_ok_button().pressed.emit()
  else:
    dialog.notification(Window.NOTIFICATION_WM_CLOSE_REQUEST)
  await wait_process_frames(2)
  assert_false(is_instance_valid(dialog))
