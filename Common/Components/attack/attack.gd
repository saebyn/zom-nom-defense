# Attack.gd
# This script handles the attack logic for an enemy character.
# It checks if the target is valid and applies damage if possible.
# The attack has a cooldown to prevent continuous damage application.
extends Node
class_name Component_Attack

signal attack_accepted(target: Node) ## Emitted when the attack is successfully performed on a valid target.
signal attack_released ## Emitted when the attack reaches the point where the damage is applied.
signal attack_finished ## Emitted when the attack reaches the point where the animation is completed.
signal cooldown_ended ## Emitted when the attack cooldown ends, allowing the next attack to be performed.

enum AttackResult {
  SUCCESS,
  ON_COOLDOWN,
  INVALID_TARGET
}

enum AttackState {
  READY,
  STARTUP,
  RECOVERY,
  WAITING
}

@onready var attack_timer: Timer = $AttackTimer

@export_group("Damage Settings")
@export var damage_amount: float = 100.0 ## Amount of damage per attack
@export var attack_speed: float = 1.0 ## How many attacks per second
@export var damage_source: String = "unknown" ## Source identifier for damage tracking
@export var attack_effect: Resource_AttackEffect = null ## Attack effect resource for additional properties

@export_group("Sound Effects")
@export var hit_sound: Resource_SoundEffect.SoundEffect = Resource_SoundEffect.SoundEffect.DEFAULT
@export var crit_sound: Resource_SoundEffect.SoundEffect = Resource_SoundEffect.SoundEffect.PLAYER_ATTACK_CRIT
@export var audio_player: AudioStreamPlayer3D


var _attack_state: AttackState = AttackState.READY
var is_ready: bool:
  get:
    return _attack_state == AttackState.READY
var is_winding_up: bool:
  get:
    return _attack_state == AttackState.STARTUP
var current_target: Node = null
var hit_filter: Callable ## Optional (target, is_splash) -> bool check at impact.

const CRITICAL_DAMAGE_SOURCE: String = "critical"

func _ready():
  # Register this component in parent's metadata for discovery
  if get_parent():
    get_parent().set_meta("attack_component", self )

  if not audio_player:
    MyLogger.warn("Attack", "No AudioStreamPlayer assigned for Attack effect sounds.")

  if not attack_effect:
    # No attack effect assigned; create a fresh instance with default values.
    attack_effect = Resource_AttackEffect.new()
  else:
    # Duplicate inspector-assigned resource so each component has its own mutable instance.
    attack_effect = attack_effect.duplicate(true)


func perform_attack(target: Node) -> AttackResult:
  if _attack_state == AttackState.READY:
    MyLogger.debug("Attack", "Attempting to perform attack on target: %s" % target)
    # Find Health component via metadata
    var health := _get_target_health_component(target)
    if health == null:
      return AttackResult.INVALID_TARGET

    current_target = target
    _attack_state = AttackState.STARTUP
    # Start cooldown
    # if attack_speed is 10 attacks/second,
    # then the attack cooldown is 0.1 seconds/attack
    attack_timer.start(1.0 / attack_speed)
    attack_accepted.emit(target)
    return AttackResult.SUCCESS
   
  MyLogger.debug("Attack", "Attack is on cooldown. Cannot perform attack on target: %s" % target)
  return AttackResult.ON_COOLDOWN


func _can_hit(target: Node, is_splash := false) -> bool:
  return not hit_filter.is_valid() or hit_filter.call(target, is_splash)


func release_attack() -> void:
  if _attack_state != AttackState.STARTUP:
    MyLogger.warn("Attack", "Cannot release attack; not in STARTUP state.")
    return

  # Godot rejects freed objects before a typed Node parameter can be checked.
  if is_instance_valid(current_target) and _can_hit(current_target):
    var health := _get_target_health_component(current_target)

    if health:
      var did_crit = _roll_crit()
      # Only the direct hit carries the attack. Splash keeps the same defeat credit.
      health.take_damage(calculate_damage_amount(did_crit), damage_source, did_crit, self)
      if audio_player:
        AudioManager.play_sound(audio_player, crit_sound if did_crit else hit_sound)
      # Apply AoE splash to nearby enemies if radius is configured
      if attack_effect.aoe_radius > 0.0:
        _apply_aoe_splash(current_target, did_crit)
    else:
      MyLogger.warn("Attack", "No Health component found on target. Cannot apply damage.")
  else:
    MyLogger.debug("Attack", "Attack missed.")

  _attack_state = AttackState.RECOVERY
  attack_released.emit()


func finish_attack() -> void:
  if _attack_state != AttackState.RECOVERY:
    MyLogger.warn("Attack", "Cannot finish attack; not in RECOVERY state.")
    return

  _attack_state = AttackState.WAITING
  attack_finished.emit()
  if attack_timer.is_stopped():
    _transition_waiting_to_ready()


func cancel():
  if _attack_state == AttackState.READY:
    MyLogger.warn("Attack", "Cannot cancel attack; already in READY state.")
    return

  if _attack_state == AttackState.WAITING:
    MyLogger.warn("Attack", "Cannot cancel attack; already in WAITING state.")
    return

  MyLogger.debug("Attack", "Attack canceled.")
  _attack_state = AttackState.WAITING
  if attack_timer.is_stopped():
    _transition_waiting_to_ready()


func _transition_waiting_to_ready() -> void:
  assert(
    _attack_state == AttackState.WAITING,
    "Cannot transition to READY from state: %s" % _attack_state
  )
  current_target = null
  _attack_state = AttackState.READY
  cooldown_ended.emit()



func _on_AttackTimer_timeout():
  assert(
    _attack_state != AttackState.READY,
    "Attack timer timeout called in invalid state: %s" % _attack_state
  )

  # Only perform cooldown reset if the attack is in WAITING state,
  # otherwise it will be reset when the attack finishes.
  if _attack_state == AttackState.WAITING:
    _transition_waiting_to_ready()


func _get_target_health_component(target: Node) -> Component_Health:
  if target.has_meta("health_component"):
    var health = target.get_meta("health_component")
    if health is Component_Health:
      return health
  return null

## Returns true if a critical hit should occur based on attack_effect.crit_chance.
func _roll_crit() -> bool:
  assert(attack_effect != null, "Attack effect resource must be assigned to roll for critical hits.")
  return randf() < attack_effect.crit_chance

## Applies splash damage to all enemies within aoe_radius of the primary target,
## excluding the primary target itself. Damage is scaled by the aoe_falloff curve
## (sampled at normalized distance 0–1) and optionally by the crit multiplier.
func _apply_aoe_splash(primary_target: Node, is_crit: bool) -> void:
  assert(attack_effect != null, "Attack effect resource must be assigned to apply AoE splash damage.")

  if primary_target is not Node3D:
    return
  var target_pos: Vector3 = (primary_target as Node3D).global_position
  var apply_crit_to_splash := is_crit and attack_effect.crit_applies_to_splash
  var base_splash_damage := calculate_damage_amount(apply_crit_to_splash)

  for group in attack_effect.aoe_target_groups:
    for target in get_tree().get_nodes_in_group(group):
      if target == primary_target:
        continue
      if target is not Node3D:
        continue
      var dist: float = (target as Node3D).global_position.distance_to(target_pos)
      if dist > attack_effect.aoe_radius or not _can_hit(target, true):
        continue
      var falloff_mult := 1.0
      if attack_effect.aoe_falloff:
        var normalized_dist: float = clamp(dist / attack_effect.aoe_radius, 0.0, 1.0)
        falloff_mult = max(0.0, attack_effect.aoe_falloff.sample(normalized_dist))
      var splash_damage := base_splash_damage * falloff_mult
      if splash_damage <= 0.0:
        continue
      if target.has_meta("health_component"):
        var health = target.get_meta("health_component")
        if health is Component_Health:
          MyLogger.debug("Attack", "AoE splash hit %s for %.1f damage (falloff=%.2f)" % [target, splash_damage, falloff_mult])
          health.take_damage(splash_damage, damage_source)

func calculate_damage_amount(is_crit: bool = false) -> float:
  assert(attack_effect != null, "Attack effect resource must be assigned to calculate damage.")

  var final_damage = damage_amount
  final_damage *= attack_effect.damage_multiplier
  if is_crit:
    final_damage *= attack_effect.crit_multiplier
  return final_damage
