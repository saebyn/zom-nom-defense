extends GutTest

const BRIDGE := preload("res://Config/Twitch/twitch_bridge.tscn")

class FakeTwitch extends RefCounted:
  signal unauthenticated
  signal resume_setup
  var api: RefCounted:
    get: return self
  var eventsub: RefCounted:
    get: return self
  var attempts := 0
  var delay_setup := false
  var success := true
  var messages: Array[String] = []
  var subscriptions: Array[TwitchEventsubConfig] = []

  func setup() -> bool:
    attempts += 1
    if delay_setup:
      await resume_setup
    return success

  func get_current_user() -> Dictionary:
    return {"id": "123", "display_name": "Streamer"}

  func chat(message: String) -> void:
    messages.append(message)

  func subscribe(config: TwitchEventsubConfig) -> void:
    subscriptions.append(config)

  func has_subscription(definition: TwitchEventsubDefinition, condition: Dictionary) -> bool:
    for sub in subscriptions:
      if sub.definition == definition and sub.condition == condition:
        return true
    return false

var original_enabled: bool
var original_welcome: String
var original_viewers: bool
var original_queue: Array[String]

func before_each() -> void:
  original_enabled = SettingsManager.twitch_enabled
  original_welcome = SettingsManager.twitch_welcome_message
  original_viewers = SettingsManager.viewer_names_enabled
  original_queue = SurvivorNameManager.priority_pool.duplicate()

func after_each() -> void:
  SettingsManager.twitch_enabled = original_enabled
  SettingsManager.twitch_welcome_message = original_welcome
  SettingsManager.viewer_names_enabled = original_viewers
  SurvivorNameManager.priority_pool = original_queue

func test_startup_connects_once_and_sends_one_welcome() -> void:
  SettingsManager.twitch_enabled = true
  SettingsManager.twitch_welcome_message = "Hello!"
  var service := FakeTwitch.new()
  var bridge = autofree(BRIDGE.instantiate())
  bridge.service = service
  add_child(bridge)
  assert_eq(service.attempts, 1)
  assert_true(await bridge.ensure_connected())
  assert_eq(service.attempts, 1)
  assert_eq(service.messages, ["Hello!"])
  assert_eq(service.subscriptions.size(), 1)

func test_opening_settings_during_startup_shares_the_pending_connection() -> void:
  SettingsManager.twitch_enabled = true
  var service := FakeTwitch.new()
  service.delay_setup = true
  var bridge = autofree(BRIDGE.instantiate())
  bridge.service = service
  add_child(bridge)
  bridge.ensure_connected()
  service.resume_setup.emit()
  assert_eq(service.attempts, 1)
  assert_true(bridge.connected)

func test_reconnect_keeps_one_welcome_and_one_chat_subscription() -> void:
  SettingsManager.twitch_enabled = true
  SettingsManager.twitch_welcome_message = "Hello!"
  var service := FakeTwitch.new()
  var bridge = autofree(BRIDGE.instantiate())
  bridge.service = service
  add_child(bridge)
  service.unauthenticated.emit()
  assert_false(bridge.connected)
  assert_true(await bridge.ensure_connected())
  assert_eq(service.attempts, 2)
  assert_eq(service.messages, ["Hello!"])
  assert_eq(service.subscriptions.size(), 1)

func test_join_queue_respects_current_settings_after_connecting() -> void:
  SettingsManager.twitch_enabled = false
  SettingsManager.twitch_welcome_message = ""
  SurvivorNameManager.priority_pool.clear()
  var service := FakeTwitch.new()
  var bridge = autofree(BRIDGE.instantiate())
  bridge.service = service
  add_child(bridge)
  assert_eq(service.attempts, 0)
  SettingsManager.twitch_enabled = true
  SettingsManager.viewer_names_enabled = false
  assert_true(await bridge.ensure_connected())
  var command: TwitchCommand = bridge.joinqueue_command
  command.command_received.emit("Ignored", null, PackedStringArray())
  SettingsManager.viewer_names_enabled = true
  command.command_received.emit("Viewer", null, PackedStringArray())
  SettingsManager.twitch_enabled = false
  command.command_received.emit("Disabled", null, PackedStringArray())
  assert_eq(SurvivorNameManager.priority_pool, ["Viewer"])
  assert_eq(service.messages.size(), 1)

func test_join_queue_lives_outside_the_scenario() -> void:
  var main: Node = autofree(preload("res://Stages/Game/main/main.tscn").instantiate())
  assert_false(main.has_node("TwitchGameBridge"))
  assert_false(main.has_node("JoinQueueCommand"))
  var bridge := get_node_or_null("/root/TwitchBridge") as Main_TwitchGameBridge
  assert_not_null(bridge)
  if bridge:
    assert_eq(bridge.joinqueue_command.command, "joinqueue")

func test_twitch_problem_message_can_be_dismissed(
  action = use_parameters(["confirm", "cancel"])
) -> void:
  SettingsManager.twitch_enabled = true
  var service := FakeTwitch.new()
  service.success = action == "cancel"
  var bridge: Node = autofree(BRIDGE.instantiate())
  bridge.service = service
  add_child(bridge)
  if service.success:
    service.unauthenticated.emit()
  await wait_process_frames(2)
  var dialogs := bridge.find_children("*", "AcceptDialog", false, false)
  assert_eq(dialogs.size(), 1)
  if dialogs.is_empty():
    return
  var dialog: AcceptDialog = dialogs[0]
  assert_true(dialog.visible)
  assert_string_contains(dialog.dialog_text, "Twitch")
  if action == "confirm":
    dialog.get_ok_button().pressed.emit()
  else:
    dialog.notification(Window.NOTIFICATION_WM_CLOSE_REQUEST)
  await wait_process_frames(2)
  assert_false(is_instance_valid(dialog))
