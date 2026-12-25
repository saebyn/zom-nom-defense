extends SceneTree

## Run after importing the project:
## godot --headless --path . --script Utilities/generate_survivor_portraits.gd
## Bake the imported Survivor mesh in its idle pose. A small orthographic CPU
## rasterizer keeps this usable under the headless dummy rendering driver.
const MODEL := preload("res://Assets/Models/survivor1.glb")
const SKINS := "res://Assets/Textures/"
const OUTPUT := "res://Assets/Portraits/"
const SIZE := 384
const LIGHT := Vector3(0.35, 0.45, 0.82)


func _initialize() -> void:
  _generate.call_deferred()


func _generate() -> void:
  var model := MODEL.instantiate()
  root.add_child(model)
  var source := model.find_child("Mesh", true, false) as MeshInstance3D
  var mesh := source.mesh if source else null
  if not mesh or mesh.get_surface_count() != 1 or mesh.surface_get_primitive_type(0) != Mesh.PRIMITIVE_TRIANGLES:
    model.free()
    push_error("Expected a single triangulated Survivor mesh")
    quit(1)
    return

  var arrays := mesh.surface_get_arrays(0)
  var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
  if indices.is_empty() or not arrays[Mesh.ARRAY_TEX_UV] or not arrays[Mesh.ARRAY_NORMAL]:
    model.free()
    push_error("Survivor mesh requires indices, UVs and normals")
    quit(1)
    return
  var posed := _apply_idle(model, source, arrays)
  model.free()
  if not posed:
    push_error("Cannot pose the Survivor mesh with survivor_idle")
    quit(1)
    return
  var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
  var bounds := AABB(vertices[0], Vector3.ZERO)
  for vertex in vertices:
    bounds = bounds.expand(vertex)
  var points := _project(vertices, bounds)
  var generated := 0
  for file in DirAccess.get_files_at(SKINS):
    if not file.begins_with("survivor") or file.get_extension() != "material":
      continue
    var skin := load(SKINS + file) as StandardMaterial3D
    if not skin:
      push_error("Cannot load Survivor skin " + file)
      quit(1)
      return
    var texture := skin.albedo_texture.get_image() if skin.albedo_texture else null
    if not texture or (texture.is_compressed() and texture.decompress() != OK):
      push_error("Cannot read " + skin.resource_path)
      quit(1)
      return

    var image := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
    var depth := PackedFloat32Array()
    depth.resize(SIZE * SIZE)
    depth.fill(-INF)
    for i in range(0, indices.size(), 3):
      _triangle(points, arrays, indices[i], indices[i + 1], indices[i + 2], texture, skin.albedo_color, image, depth)
    if image.get_pixel(SIZE / 2, SIZE / 2).a < 0.9:
      push_error("Missing face for " + skin.resource_path)
      quit(1)
      return
    image.resize(128, 128, Image.INTERPOLATE_LANCZOS)
    image.fix_alpha_edges()
    var path := OUTPUT + skin.resource_path.get_file().get_basename() + ".png"
    if image.save_png(path) != OK:
      push_error("Could not write " + path)
      quit(1)
      return
    generated += 1
    print("Generated ", path)
  if generated == 0:
    push_error("No Survivor materials found in " + SKINS)
  quit(1 if generated == 0 else 0)


## Sample a fixed point in the same idle animation used by the Survivor scene.
## Headless Godot has no renderer-side skeleton, so apply the skin on the CPU.
func _apply_idle(model: Node, source: MeshInstance3D, arrays: Array) -> bool:
  var player := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
  var skeleton := source.get_node_or_null(source.skeleton) as Skeleton3D
  var skin := source.skin
  if not player or not player.has_animation(&"survivor_idle") or not skeleton or not skin:
    return false
  player.play(&"survivor_idle")
  player.advance(0.35)

  var transforms: Array[Transform3D] = []
  for bind in skin.get_bind_count():
    var bone := skin.get_bind_bone(bind)
    if not skin.get_bind_name(bind).is_empty():
      bone = skeleton.find_bone(skin.get_bind_name(bind))
    if bone < 0 or bone >= skeleton.get_bone_count():
      return false
    transforms.append(skeleton.get_bone_global_pose(bone) * skin.get_bind_pose(bind))

  var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
  var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
  var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
  var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
  var influences := bones.size() / vertices.size()
  if influences not in [4, 8] or weights.size() != bones.size():
    return false
  for i in vertices.size():
    var position := Vector3.ZERO
    var normal := Vector3.ZERO
    for slot in influences:
      var index := i * influences + slot
      var weight := weights[index]
      if weight == 0:
        continue
      var pose := transforms[bones[index]]
      position += (pose * vertices[i]) * weight
      normal += (pose.basis * normals[i]) * weight
    vertices[i] = position
    normals[i] = normal.normalized()
  return true


func _project(vertices: PackedVector3Array, bounds: AABB) -> PackedVector3Array:
  # Center the face relative to the imported geometry, including its offset.
  var target := bounds.get_center() + Vector3.UP * bounds.size.y * 0.295
  var view := Basis.looking_at(Vector3(-0.28, -0.09, -1.0)).inverse()
  var scale := SIZE / (bounds.size.y * 0.47)
  var points := PackedVector3Array()
  for vertex in vertices:
    var p := view * (vertex - target)
    points.append(Vector3(SIZE * 0.5 + p.x * scale, SIZE * 0.5 - p.y * scale, p.z))
  return points


func _triangle(points: PackedVector3Array, arrays: Array, i: int, j: int, k: int,
    texture: Image, tint: Color, image: Image, depth: PackedFloat32Array) -> void:
  var a := Vector2(points[i].x, points[i].y)
  var b := Vector2(points[j].x, points[j].y)
  var c := Vector2(points[k].x, points[k].y)
  var area := (b - a).cross(c - a)
  if is_zero_approx(area):
    return
  var lo := a.min(b).min(c).floor().max(Vector2.ZERO)
  var hi := a.max(b).max(c).ceil().min(Vector2.ONE * SIZE)
  var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
  var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
  var depths := Vector3(points[i].z, points[j].z, points[k].z)
  for y in range(int(lo.y), int(hi.y)):
    for x in range(int(lo.x), int(hi.x)):
      var p := Vector2(x + 0.5, y + 0.5)
      var u := (b - p).cross(c - p) / area
      var v := (c - p).cross(a - p) / area
      var w := 1.0 - u - v
      if minf(u, minf(v, w)) < -0.00001:
        continue
      var z := depths.dot(Vector3(u, v, w))
      var pixel := y * SIZE + x
      if z <= depth[pixel]:
        continue
      depth[pixel] = z
      var uv := uvs[i] * u + uvs[j] * v + uvs[k] * w
      var normal := (normals[i] * u + normals[j] * v + normals[k] * w).normalized()
      var texel := Vector2i(uv * Vector2(texture.get_size())).max(Vector2i.ZERO)
      var color := texture.get_pixelv(texel.min(texture.get_size() - Vector2i.ONE)) * tint
      var shade := 0.68 + 0.4 * maxf(0, normal.dot(LIGHT))
      image.set_pixel(x, y, Color(color.r * shade, color.g * shade, color.b * shade, color.a))
