extends GutTest

const ENEMY_SCRIPT = preload("res://Entities/Enemies/Templates/base_enemy/enemy.gd")


func before_each() -> void:
  GameManager.set_game_state(GameManager.GameState.PLAYING)
  await get_tree().process_frame
  CurrencyManager.current_scrap = 0
  CurrencyManager.current_xp = 95
  CurrencyManager.current_level = 1
  StatsManager.reset_stats()
  AchievementManager.reset_data()


func after_each() -> void:
  StatsManager.reset_stats()
  AchievementManager.reset_data()
  GameManager.set_game_state(GameManager.GameState.MAIN_MENU)


func test_lethal_critical_hit_credits_only_player_attacks(
  source = use_parameters(["player", "turret"])
) -> void:
  var enemy := preload("res://Entities/Enemies/Templates/base_enemy/enemy.tscn").instantiate()
  add_child_autofree(enemy)
  enemy.health.hitpoints = 15
  var attack: Component_Attack = preload("res://Common/Components/attack/attack.tscn").instantiate()
  add_child_autofree(attack)
  attack.damage_source = source
  attack.damage_amount = 10.0
  attack.attack_effect.crit_chance = 1.0
  attack.attack_effect.crit_multiplier = 2.0

  assert_eq(attack.perform_attack(enemy), Component_Attack.AttackResult.SUCCESS)
  attack.release_attack()
  attack.finish_attack()

  assert_eq(StatsManager.get_enemies_defeated_total(), 1)
  assert_eq(StatsManager.get_enemies_defeated_by_hand(), 1 if source == "player" else 0)


func test_enemy_death_awards_scrap_without_xp_or_level_change() -> void:
  # TODO this is not a great way to construct the enemy,
  # because it leave out the resources from the scene.
  var enemy = autofree(ENEMY_SCRIPT.new())
  enemy.scrap_reward = 15
  enemy.enemy_type = "test_enemy"

  enemy._on_died("player")
  await get_tree().process_frame

  assert_eq(CurrencyManager.current_scrap, 15, "Enemy death should award configured scrap")
  assert_eq(CurrencyManager.current_xp, 95, "Enemy death should not award XP")
  assert_eq(CurrencyManager.current_level, 1, "Enemy death should not change player level")
  assert_eq(StatsManager.enemies_defeated_total, 1, "Enemy death should still be tracked")
  assert_eq(StatsManager.enemies_defeated_by_hand, 1, "Player defeats should still be tracked")
