extends GutTest

const VIDEO_DIALOG := preload("res://Common/UI/settings_menu/video_confirm_dialog.tscn")


func test_video_changes_revert_once_after_15_real_seconds_at_4x() -> void:
  var dialog: UI_VideoSettingsConfirmDialog = add_child_autofree(VIDEO_DIALOG.instantiate())
  watch_signals(dialog)
  var previous_speed := Engine.time_scale
  Engine.time_scale = 4.0
  dialog.show_dialog()

  # Measure in real seconds, independently of the selected game speed.
  await get_tree().create_timer(14.5, true, false, true).timeout
  assert_true(dialog.visible)
  assert_signal_not_emitted(dialog, "settings_reverted")
  await get_tree().create_timer(1.0, true, false, true).timeout
  assert_false(dialog.visible)
  assert_signal_emit_count(dialog, "settings_reverted", 1)
  await get_tree().create_timer(1.0, true, false, true).timeout
  Engine.time_scale = previous_speed
  assert_signal_emit_count(dialog, "settings_reverted", 1)
