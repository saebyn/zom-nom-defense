extends GutTest

const SURVIVOR := preload("res://Entities/Survivors/Templates/base_survivor/survivor.tscn")

var profiles: Dictionary
var paused: bool
var world: Node3D
var survivor: Node3D
var voice: MumblishPlayer3D


func before_each() -> void:
  process_mode = Node.PROCESS_MODE_ALWAYS
  profiles = SurvivorNameManager.get_save_data()
  paused = get_tree().paused
  get_tree().paused = false
  world = add_child_autofree(Node3D.new())
  world.process_mode = Node.PROCESS_MODE_PAUSABLE
  survivor = SURVIVOR.instantiate()
  world.add_child(survivor)
  voice = survivor.voice


func after_each() -> void:
  get_tree().paused = paused
  SurvivorNameManager.load_data(profiles)


func test_only_positive_damage_plays_hurt_on_the_sound_effects_bus() -> void:
  assert_eq(voice.bus, &"Sound Effects")
  watch_signals(voice)
  survivor.health.take_damage(0)
  await wait_seconds(0.15)
  assert_signal_not_emitted(voice, "started")
  survivor.health.take_damage(1)
  assert_true(await wait_for_signal(voice.started, 1.0), "Damage plays a reaction")
  if voice.current_score:
    assert_eq(voice.current_score.events.map(func(beat): return beat.v), ["ah", "mm"], "Hurt")


func test_panic_yelps_have_a_cooldown_but_damage_can_interrupt() -> void:
  var bubble: Sprite3D = survivor.get("reaction_bubble")
  assert_not_null(bubble, "Identify the Survivor making the sound")
  if not bubble:
    return
  assert_false(bubble.is_visible_in_tree())
  var enemy := Node3D.new()
  enemy.add_to_group("enemies")
  world.add_child(enemy)
  survivor.panic_behavior.yelp_sound_chance = 100.0 # Request one on every physics tick.
  watch_signals(voice)
  watch_signals(AudioManager)
  assert_true(await wait_for_signal(voice.started, 1.0), "A panicking Survivor yelps")
  assert_true(bubble.is_visible_in_tree(), "Mark the Survivor as the yelp starts")
  var yelp_icon := bubble.frame
  await wait_physics_frames(6)
  assert_signal_emit_count(voice, "started", 1, "Repeated panic does not restart the yelp")
  assert_signal_not_emitted(AudioManager, "sound_played", "No recorded yelp underneath")
  survivor.health.take_damage(1)
  assert_true(await wait_for_signal(voice.started, 1.0))
  assert_signal_emit_count(voice, "started", 2, "Damage takes priority over the yelp")
  assert_true(bubble.is_visible_in_tree())
  assert_ne(bubble.frame, yelp_icon, "Damage replaces the panic symbol")
  assert_true(await wait_for_signal(voice.finished, 1.0))
  assert_false(bubble.is_visible_in_tree(), "Remove the bubble when the sound finishes")


func test_sound_display_only_names_reactions_that_start_even_after_death() -> void:
  var display: UI_SoundEffectDisplay = add_child_autofree(
    preload("res://Common/UI/sound_effect_display/sound_effect_display.tscn").instantiate()
  )
  display.toggle_display()
  var speaker: String = survivor.survivor_name
  survivor.panic_behavior.yelp_requested.emit()
  survivor.health.take_damage(1) # Replaces the yelp before it can start.
  assert_eq(display.container.get_child_count(), 0, "Queued reactions are silent")
  assert_true(await wait_for_signal(voice.started, 1.0))
  assert_eq(display.container.get_children().map(func(label): return label.text),
    ["%s is hurt" % speaker], "Only the audible reaction appears")

  survivor.health.take_damage(survivor.health.hitpoints)
  assert_true(await wait_for_signal(voice.started, 1.0))
  assert_true(display.container.get_children().any(func(label): return label.text == "%s died" % speaker),
    "The death reaction keeps the Survivor's name")


func test_death_finishes_at_game_over_after_the_survivor_is_freed() -> void:
  watch_signals(AudioManager)
  survivor.health.take_damage(survivor.health.hitpoints)
  get_tree().paused = true
  assert_signal_not_emitted(AudioManager, "sound_played", "No recorded death underneath")
  await get_tree().process_frame
  await get_tree().process_frame
  assert_false(is_instance_valid(survivor))
  assert_true(is_instance_valid(voice), "Death outlives the Survivor")
  if not is_instance_valid(voice):
    return
  # GUT measures timeouts in game seconds, but voice playback uses real seconds.
  var timeout := 2.0 * Engine.time_scale
  if not voice.current_score:
    await wait_for_signal(voice.started, timeout)
  assert_not_null(voice.current_score, "Death starts while gameplay is paused")
  if not voice.current_score:
    return
  assert_eq(voice.current_score.events.map(func(beat): return beat.v), ["uh", "ah", "oh"])
  assert_true(await wait_for_signal(voice.finished, timeout), "Death finishes while gameplay is paused")
  await get_tree().process_frame
  assert_false(is_instance_valid(voice), "Release the player when the reaction finishes")
