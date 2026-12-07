shader_type spatial;

uniform vec4 background_color : source_color =
    vec4(0.08, 0.30, 0.18, 1.0);

uniform sampler2D sign_graphics :
    source_color, filter_linear_mipmap, repeat_disable;

uniform float roughness : hint_range(0.0, 1.0) = 0.35;

void fragment() {
    vec4 graphics = texture(sign_graphics, UV);

    ALBEDO = mix(
        background_color.rgb,
        graphics.rgb,
        graphics.a
    );

    ROUGHNESS = roughness;
    METALLIC = 0.0;
}