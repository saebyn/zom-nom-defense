extends GutTest

const GROUND_SHADER := preload("res://Assets/Shaders/ground.gdshader")


func test_ground_shader_exposes_palette_and_pattern_controls() -> void:
  var uniforms: Array[StringName] = []
  for uniform in GROUND_SHADER.get_shader_uniform_list():
    uniforms.append(uniform.name)
  for control in [&"base_color", &"contrast", &"patch_frequency", &"detail_frequency", &"detail_weight"]:
    assert_has(uniforms, control)


func test_scenario_ground_materials_share_the_shader_with_distinct_palettes() -> void:
  var colors: Array[Color] = []
  for preset in ["DesertFloor", "ForestFloor", "grass"]:
    var material := load("res://Assets/Materials/%s.tres" % preset) as ShaderMaterial
    assert_not_null(material, preset)
    if not material:
      continue
    assert_same(material.shader, GROUND_SHADER, preset)
    var color: Variant = material.get_shader_parameter("base_color")
    assert_typeof(color, TYPE_COLOR, preset)
    if color is Color:
      assert_does_not_have(colors, color, preset)
      colors.append(color)
