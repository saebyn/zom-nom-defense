shader_type spatial;
render_mode unshaded;

uniform vec4 blueprint_color : source_color = vec4(0.24, 0.64, 1.0, 0.65);
uniform vec4 built_color : source_color = vec4(1.0, 0.67, 0.20, 0.65);
uniform float fill_height;

varying float world_height;

void vertex() {
  world_height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

void fragment() {
  vec4 color = world_height < fill_height ? built_color : blueprint_color;
  ALBEDO = color.rgb;
  ALPHA = color.a;
}
