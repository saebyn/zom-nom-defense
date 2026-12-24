extends GutTest

# Approximate distance from each joint to the underside of the mesh on contact.
# Headless Godot provides bone poses but no rendered mesh to measure.
const CONTACT_RADII := {
  "LeftToes": 0.0, "RightToes": 0.0, "Hips": 0.15, "Chest": 0.15, "Head": 0.2,
}

var _stats: Dictionary
var _achievements: Dictionary


func before_each() -> void:
  _stats = StatsManager.get_save_data().duplicate(true)
  _achievements = AchievementManager.get_save_data()


func after_each() -> void:
  StatsManager.load_data(_stats)
  AchievementManager.load_data(_achievements)


func test_enemy_falls_to_the_floor_before_removal(enemy_type = use_parameters([
  preload("res://Config/Enemies/basic_zombie.tres"),
  preload("res://Config/Enemies/tank_zombie.tres"),
  preload("res://Config/Enemies/boss_zombie.tres"),
])) -> void:
  var enemy: Node3D = enemy_type.scene.instantiate()
  enemy.load_resource(enemy_type)
  add_child_autofree(enemy)
  enemy.scrap_reward = 0
  var animation: AnimationTree = enemy.get_node("AnimationTree")
  animation.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
  # Let the animation tree bind to the model selected by the Enemy type.
  await get_tree().process_frame
  animation.advance(0.0)
  animation.advance(0.25)
  var skeleton: Skeleton3D = enemy.get_node("Zombie/Root/Skeleton3D")
  var world_to_floor := enemy.global_transform.affine_inverse()

  enemy.health.take_damage(enemy.health.hitpoints)
  animation.advance(0.0)
  # Contact shifts from the feet to the torso and head as the Enemy falls.
  # Measure clearance above the original floor in unscaled model units.
  var lowest := INF
  var highest_contact := -INF
  for frame in 192: # 3.2 seconds, just before removal.
    animation.advance(1.0 / 60.0)
    var contact := INF
    var pose_to_floor := world_to_floor * skeleton.global_transform
    for bone in CONTACT_RADII:
      var joint := skeleton.get_bone_global_pose(skeleton.find_bone(bone)).origin
      contact = minf(contact, (pose_to_floor * joint).y - CONTACT_RADII[bone])
    lowest = minf(lowest, contact)
    highest_contact = maxf(highest_contact, contact)

  assert_gte(lowest, -0.05, "The Enemy must not sink through the floor")
  assert_lte(highest_contact, 0.15, "The Enemy must not float above the floor")
  var head := skeleton.get_bone_global_pose(skeleton.find_bone("Head")).origin
  var head_height := (world_to_floor * skeleton.to_global(head)).y
  assert_between(head_height, 0.15, 0.3, "The head should come to rest on the floor")
  assert_false(enemy.is_queued_for_deletion(), "The landing should be visible")
  animation.advance(0.15)
  assert_true(enemy.is_queued_for_deletion(), "The Enemy should be removed after the fall")
