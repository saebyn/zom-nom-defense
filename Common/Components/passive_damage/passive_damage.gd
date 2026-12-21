@tool
extends Area3D
class_name Component_PassiveDamage

## Deals damage to enemies that enter/stay in contact with this area.
## Useful for spike traps, fire patches, barbed wire, etc.
##
## Usage: Add as child node to a building, configure damage settings,
## and add a CollisionShape3D child to define the damage area.

signal damage_dealt(target: Node, damage: int)

@export_group("Damage Settings")
@export var damage_amount: float = 10.0 ## Damage dealt per hit
@export var attack_speed: float = 1.0 ## Cooldown between damage ticks per enemy
@export var damage_source: String = "passive_damage" ## Source identifier for tracking
@export var target_group: String = "enemies" ## Which group to damage

@export_group("Audio")
@export var damage_sound: Resource_SoundEffect.SoundEffect = Resource_SoundEffect.SoundEffect.DEFAULT
@export var audio_player: AudioStreamPlayer3D

var _enemy_cooldowns: Dictionary = {} ## Maps enemy -> time until next damage
var _enemies_in_area: Array[Node] = []


func _ready():
  if Engine.is_editor_hint():
    return

  # Configure area to detect bodies on layer 4 (enemies)
  collision_mask = 4
  monitoring = true
  monitorable = false
  
  body_entered.connect(_on_body_entered)
  body_exited.connect(_on_body_exited)
  
  if not audio_player:
    MyLogger.warn("PassiveDamage", "No AudioStreamPlayer assigned for PassiveDamage effect sounds.")

  # Register in parent metadata for discovery
  if get_parent():
    get_parent().set_meta("passive_damage_component", self )
  
  MyLogger.debug("PassiveDamage", "PassiveDamage component initialized")


func _process(delta: float):
  if Engine.is_editor_hint():
    return
  
  # Update cooldowns for all enemies
  var enemies_to_remove = []
  for enemy in _enemy_cooldowns.keys():
    if not is_instance_valid(enemy):
      enemies_to_remove.append(enemy)
      continue
    
    _enemy_cooldowns[enemy] -= delta
    if _enemy_cooldowns[enemy] <= 0:
      _try_damage_enemy(enemy)
  
  # Cleanup invalid enemies
  for enemy in enemies_to_remove:
    _enemy_cooldowns.erase(enemy)


func _on_body_entered(body: Node):
  if Engine.is_editor_hint():
    return
  
  if body.is_in_group(target_group):
    _enemies_in_area.append(body)
    MyLogger.trace("PassiveDamage", "Enemy entered damage area: %s" % body.name)
    _try_damage_enemy(body)


func _on_body_exited(body: Node):
  if Engine.is_editor_hint():
    return
  
  if body in _enemies_in_area:
    _enemies_in_area.erase(body)
    MyLogger.trace("PassiveDamage", "Enemy exited damage area: %s" % body.name)
  
  if body in _enemy_cooldowns:
    _enemy_cooldowns.erase(body)


func _try_damage_enemy(enemy: Node):
  # Check if enemy still valid and not on cooldown
  if not is_instance_valid(enemy):
    return
  
  if enemy in _enemy_cooldowns and _enemy_cooldowns[enemy] > 0:
    return
  
  # Deal damage via Health component
  var health = null
  if enemy.has_meta("health_component"):
    health = enemy.get_meta("health_component")
  
  if health and health is Component_Health:
    health.take_damage(damage_amount, damage_source)
    _enemy_cooldowns[enemy] = attack_speed
    damage_dealt.emit(enemy, damage_amount)
    MyLogger.debug("PassiveDamage", "Dealt %d damage to %s" % [damage_amount, enemy.name])
    
    if audio_player:
      AudioManager.play_sound(audio_player, damage_sound)


func get_enemies_in_area() -> Array[Node]:
  return _enemies_in_area.duplicate()


func is_enemy_on_cooldown(enemy: Node) -> bool:
  return enemy in _enemy_cooldowns and _enemy_cooldowns[enemy] > 0
