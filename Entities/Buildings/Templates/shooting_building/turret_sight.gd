extends RefCounted

## Approximate body center of a standard Enemy, used for the Turret's sight plane.
const HEIGHT := Vector3.UP * 0.94
const BLOCKERS := (1 << 4) | (1 << 6) # Ground (including house walls) and Sight Blockers.


static func query(origin: Vector3, center: Vector3) -> PhysicsRayQueryParameters3D:
  var ray := PhysicsRayQueryParameters3D.create(origin + HEIGHT, center, BLOCKERS)
  ray.hit_from_inside = true
  return ray
