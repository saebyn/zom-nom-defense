extends MultiMeshInstance3D

## Give the forest sight-only geometry without affecting movement or placement.
func _ready() -> void:
  var trunks := StaticBody3D.new()
  trunks.collision_layer = 1 << 6 # Sight Blockers
  trunks.collision_mask = 0
  trunks.input_ray_pickable = false
  var trunk := CylinderShape3D.new()
  trunk.radius = 0.95
  trunk.height = 8.0

  # The forest stores upright, uniformly scaled 3x4 transforms without custom
  # data or colors. Read the buffer directly: the headless renderer returns
  # identity for get_instance_transform() even for populated MultiMeshes.
  var transforms := multimesh.buffer
  for i in range(0, transforms.size(), 12):
    var base := Vector3(transforms[i + 3], transforms[i + 7], transforms[i + 11])
    var size := transforms[i + 5]
    var collision := CollisionShape3D.new()
    collision.shape = trunk
    collision.scale = Vector3.ONE * size
    collision.position = base + Vector3.UP * trunk.height * size * 0.5
    trunks.add_child(collision)
  add_child(trunks)
