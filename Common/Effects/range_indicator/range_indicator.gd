extends MeshInstance3D

const TurretSight := preload("res://Entities/Buildings/Templates/shooting_building/turret_sight.gd")
const SAMPLES := 256
const LIFT := Vector3.UP * 0.05

var _last_coverage := Transform3D.IDENTITY


func _ready() -> void:
  position.y = LIFT.y
  set_physics_process(false)


func enable_turret_sight() -> void:
  set_physics_process(true)


func _physics_process(_delta: float) -> void:
  # Only Scenario geometry blocks sight. A stationary Turret can reuse its
  # coverage across hovers until its range (the indicator scale) changes.
  if not is_visible_in_tree() or global_transform == _last_coverage:
    return
  _last_coverage = global_transform
  var space := get_world_3d().direct_space_state
  var ray := TurretSight.query(global_position - LIFT, Vector3.ZERO)
  var to_local_basis := global_basis.inverse()
  var vertices := PackedVector3Array([Vector3.ZERO])
  var indices := PackedInt32Array()
  for i in SAMPLES:
    var angle := TAU * i / SAMPLES
    var edge := Vector3(cos(angle), 0.0, sin(angle))
    ray.to = ray.from + global_basis * edge
    var hit := space.intersect_ray(ray)
    if not hit.is_empty():
      edge = to_local_basis * (hit.position - ray.from)
    vertices.append(edge)
    indices.append(0)
    indices.append(i + 1)
    indices.append((i + 1) % SAMPLES + 1)

  var arrays := []
  arrays.resize(Mesh.ARRAY_MAX)
  arrays[Mesh.ARRAY_VERTEX] = vertices
  arrays[Mesh.ARRAY_INDEX] = indices
  var coverage := ArrayMesh.new()
  coverage.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
  mesh = coverage
