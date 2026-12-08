shader_type spatial;
render_mode unshaded, depth_draw_never;

instance uniform float damage_amount : hint_range(0.0, 1.0) = 0.0;
uniform sampler2D damage_noise : filter_linear_mipmap, repeat_enable;
uniform vec4 damage_color : source_color = vec4(0.07, 0.05, 0.04, 0.75);

void fragment() {
  if (damage_amount <= 0.0) {
    discard;
  }
  float noise = texture(damage_noise, UV).r;
  float threshold = mix(0.2, 0.8, damage_amount);
  float coverage = 1.0 - smoothstep(threshold - 0.05, threshold + 0.05, noise);
  ALBEDO = damage_color.rgb;
  ALPHA = damage_color.a * coverage * smoothstep(0.0, 0.2, damage_amount);
}
