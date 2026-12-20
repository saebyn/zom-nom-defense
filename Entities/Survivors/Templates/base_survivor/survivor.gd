extends Node3D

enum ReactionIcon { ALARM, APPEAL, HURT, DEATH }

const HIT_REACTION_REQUEST := &"parameters/HitReaction/request"
const HIT_REACTION_ANIMATION := &"survivor_hit_reaction"
const LOCOMOTION_REQUEST := &"parameters/Locomotion/transition_request"
const YELPS := [&"Pleading", &"Frustrated", &"Alarmed", &"Panicking", &"Complaining"]
const YELP_COOLDOWN_MS := 2500

@export var skin_material: StandardMaterial3D
@export var dialogue_character: StringName ## Dialogic identifier when the Scenario gives this Survivor lines.
@export var hitpoints_override: int = -1 ## If set to a positive value, overrides the default health component's hitpoints

var health: Component_Health
var survivor_name: String = "" ## Name of this survivor (from their persistent profile)
var profile_id: String = "" ## Persistent profile id assigned by SurvivorNameManager
var voice_profile: MumblishVoiceProfile
var dialogue_voice: MumblishPlayer
var _voice_rng := RandomNumberGenerator.new()
var _next_yelp_ms := 0
var _pending_voice_report: Callable

@onready var mesh: MeshInstance3D = $Survivor/Root/Skeleton3D/Mesh
@onready var animation_tree: AnimationTree = $AnimationTree
@onready var panic_behavior: Component_PanicBehavior = $Component_PanicBehavior
@onready var voice: MumblishPlayer3D = $Voice
@onready var reaction_bubble: Sprite3D = $Voice/ReactionBubble

func _ready():
  # Assign (or create) a persistent survivor profile.
  # Returns the id of an alive carry-forward profile, or a freshly created one.
  profile_id = SurvivorNameManager.assign_next_profile()
  survivor_name = SurvivorNameManager.get_profile_name(profile_id)
  voice.bank = SurvivorNameManager.VOICE_BANK
  voice_profile = MumblishVoiceProfile.from_dict(SurvivorNameManager.get_profile(profile_id).voice)
  if not dialogue_character.is_empty():
    _setup_dialogue()
  if survivor_name.is_empty():
    MyLogger.warn("Survivor", "Could not get name for profile id '%s'" % profile_id)
  else:
    MyLogger.info("Survivor", "Survivor '%s' (profile %s) created" % [survivor_name, profile_id])

  # Find Health component via metadata
  if has_meta("health_component"):
    health = get_meta("health_component")
  
  # Connect health signals
  if health:
    if not health.died.is_connected(_on_died):
      health.died.connect(_on_died)
    if not health.damaged.is_connected(_on_health_damaged):
      health.damaged.connect(_on_health_damaged)

    # Override health if specified
    if hitpoints_override > 0:
      health.hitpoints = hitpoints_override

  # Add texture to mesh
  if skin_material and mesh:
    mesh.set_surface_override_material(0, skin_material)

  # Refresh health display now that survivor_name is set.
  # Health._ready() runs before the Survivor's _ready() (children initialise first),
  # so the name label would otherwise remain blank until the first hover event.
  if health:
    health.refresh_display()


func _on_died(damage_source: String = "unknown") -> void:
  MyLogger.info("Survivor", "Survivor '%s' (profile %s) has died. Source: %s" % [survivor_name, profile_id, damage_source])
  # Mark the profile as dead (releases name for future reuse)
  SurvivorNameManager.mark_profile_dead(profile_id)
  var parent := get_parent()
  # The last Survivor triggers Game Over and pauses the tree immediately.
  # Leave the voice at the death position until the take finishes.
  voice.reparent(parent)
  voice.process_mode = Node.PROCESS_MODE_ALWAYS
  voice.finished.connect(voice.queue_free, CONNECT_ONE_SHOT)
  if not _react(&"Death"):
    voice.queue_free()
  if parent and parent.has_method("on_survivor_died"):
    parent.on_survivor_died(self, damage_source)
  queue_free() # Remove the survivor from the scene when it dies.


func _on_health_damaged(amount: float, hitpoints: int, damage_source: String = "unknown") -> void:
  MyLogger.debug("Survivor.Combat", "Survivor '%s' took %d damage from %s. Remaining HP: %d" % [survivor_name, amount, damage_source, hitpoints])
  if amount > 0.0 and hitpoints > 0:
    if dialogue_voice:
      dialogue_voice.stop()
    _react(&"Hurt")
    panic_behavior.set_suspended(true)
    animation_tree.set(HIT_REACTION_REQUEST, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


func _on_yelp_requested() -> void:
  if dialogue_voice and dialogue_voice.current_score:
    return
  if Time.get_ticks_msec() >= _next_yelp_ms:
    _react(YELPS[_voice_rng.randi_range(0, YELPS.size() - 1)])


func _react(reaction: StringName) -> bool:
  # Reactions play at real speed even during fast-forward.
  _next_yelp_ms = Time.get_ticks_msec() + YELP_COOLDOWN_MS
  if voice.react(reaction, voice_profile, _voice_rng.randi()) != OK:
    MyLogger.warn("Survivor", voice.last_error)
    return false
  # Replace any unplayed cue. Binding directly to AudioManager also lets the
  # detached death voice announce its start after this Survivor is freed.
  if _pending_voice_report.is_valid() and voice.started.is_connected(_pending_voice_report):
    voice.started.disconnect(_pending_voice_report)
  _pending_voice_report = AudioManager.report_survivor_voice.bind(survivor_name, reaction)
  voice.started.connect(_pending_voice_report, CONNECT_ONE_SHOT)
  # Interrupted takes don't emit finished. Wait for started before showing the new icon.
  reaction_bubble.hide()
  match reaction:
    &"Pleading", &"Complaining":
      reaction_bubble.frame = ReactionIcon.APPEAL
    &"Hurt":
      reaction_bubble.frame = ReactionIcon.HURT
    &"Death":
      reaction_bubble.frame = ReactionIcon.DEATH
    _:
      reaction_bubble.frame = ReactionIcon.ALARM
  return true


func _setup_dialogue() -> void:
  # Dialogue stays audible regardless of camera position or the tutorial pause.
  dialogue_voice = MumblishPlayer.new()
  dialogue_voice.bank = voice.bank
  dialogue_voice.bus = voice.bus
  dialogue_voice.process_mode = Node.PROCESS_MODE_ALWAYS
  add_child(dialogue_voice)
  dialogue_voice.started.connect(AudioManager.report_survivor_voice.bind(survivor_name, &"Speaking"))
  Dialogic.Text.text_started.connect(_on_text_started)
  Dialogic.Inputs.dialogic_action.connect(dialogue_voice.stop)
  Dialogic.timeline_ended.connect(dialogue_voice.stop)
  Dialogic.dialogic_paused.connect(dialogue_voice.stop)


func _on_text_started(info: Dictionary) -> void:
  dialogue_voice.stop()
  var speaker: DialogicCharacter = info.character
  if not speaker or speaker.get_identifier() != dialogue_character or Dialogic.Inputs.auto_skip.enabled:
    return
  voice.stop()
  reaction_bubble.hide()
  _next_yelp_ms = Time.get_ticks_msec() + YELP_COOLDOWN_MS
  var text: String = Dialogic.Text.dialog_text_parsed
  if dialogue_voice.speak(text, voice_profile, _voice_rng.randi()) != OK:
    MyLogger.warn("Survivor", dialogue_voice.last_error)


func _on_animation_tree_animation_finished(animation: StringName) -> void:
  if animation == HIT_REACTION_ANIMATION:
    panic_behavior.set_suspended(false)


func _on_panic_movement_changed(is_moving: bool) -> void:
  animation_tree.set(LOCOMOTION_REQUEST, "Run" if is_moving else "Idle")
