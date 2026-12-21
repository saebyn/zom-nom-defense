extends Node
class_name Main_TwitchGameBridge

## One connection and one chat command for the lifetime of the application.
@export var joinqueue_command: TwitchCommand

var service = Twitch
var connected := false
var connecting := false
var display_name := ""
var _welcomed := false
signal status_changed

func _ready() -> void:
  joinqueue_command.command_received.connect(_on_joinqueue_command_received)
  service.api.unauthenticated.connect(_on_twitch_unauthenticated)
  if SettingsManager.twitch_enabled:
    ensure_connected()

func ensure_connected() -> bool:
  if not SettingsManager.twitch_enabled:
    return false
  if connected:
    return true
  if connecting:
    await status_changed
    return connected
  connecting = true
  status_changed.emit()
  connected = await _setup_chat()
  connecting = false
  status_changed.emit()
  if not connected and SettingsManager.twitch_enabled:
    _show_problem.call_deferred("Twitch integration failed to set up. Twitch features will be unavailable. Please check the logs for more details.")
  return connected

func _setup_chat() -> bool:
  if not await service.setup():
    return false
  var me = await service.get_current_user()
  if me == null or not SettingsManager.twitch_enabled:
    return false
  display_name = me.display_name
  var chat := TwitchEventsubDefinition.CHANNEL_CHAT_MESSAGE
  var condition := {"broadcaster_user_id": me.id, "user_id": me.id}
  if not service.eventsub.has_subscription(chat, condition):
    service.eventsub.subscribe(TwitchEventsubConfig.create(chat, condition))
  if not _welcomed and SettingsManager.twitch_welcome_message != "":
    _welcomed = true
    service.chat(SettingsManager.twitch_welcome_message)
  return true

func _on_twitch_unauthenticated() -> void:
  if not connected:
    return
  connected = false
  display_name = ""
  status_changed.emit()
  if SettingsManager.twitch_enabled:
    _show_problem.call_deferred("Twitch connection was lost. Open Settings to reconnect.")

func _show_problem(message: String) -> void:
  if connected or not SettingsManager.twitch_enabled:
    return
  MyLogger.warn("TwitchBridge", message)
  var dialog := AcceptDialog.new()
  dialog.dialog_text = message
  dialog.title = "Problem"
  dialog.confirmed.connect(dialog.queue_free)
  dialog.canceled.connect(dialog.queue_free)
  add_child(dialog)
  dialog.popup_centered()

func _on_joinqueue_command_received(from_username: String, _info: TwitchCommandInfo, _arguments: PackedStringArray) -> void:
  if not connected or not SettingsManager.twitch_enabled or not SettingsManager.viewer_names_enabled:
    return
  MyLogger.info("TwitchBridge", "Received !joinqueue command from %s" % from_username)
  var survivor_name := from_username

  if SurvivorNameManager.add_name_to_priority_pool(survivor_name):
    MyLogger.info("TwitchBridge", "Added survivor name '%s' to priority pool" % survivor_name)
    service.chat("Thanks @%s! Your survivor name '%s' has been added to the priority pool for the next scenario." % [from_username, survivor_name])
  else:
    MyLogger.warn("TwitchBridge", "Survivor name '%s' is already in the priority pool" % survivor_name)
    service.chat("@%s, the survivor name '%s' is already in the priority pool." % [from_username, survivor_name])
