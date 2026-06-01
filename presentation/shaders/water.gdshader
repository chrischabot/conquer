shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

// Animated water surface (Part 22 polish): gentle vertex swell plus moving
// ripple highlights. Presentation-only.
uniform vec4 deep_color : source_color = vec4(0.07, 0.21, 0.34, 0.80);
uniform vec4 ripple_color : source_color = vec4(0.16, 0.36, 0.46, 0.80);
uniform float wave_height = 0.05;

varying vec3 v_world;


void vertex() {
    v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    VERTEX.y += sin(TIME * 1.2 + v_world.x * 0.7) * wave_height
              + cos(TIME * 1.6 + v_world.z * 0.6) * wave_height;
}


void fragment() {
    float ripple = sin(v_world.x * 1.3 + TIME * 0.9) * cos(v_world.z * 1.1 - TIME * 0.7)
                 + 0.5 * sin(v_world.x * 0.43 - TIME * 0.5) * cos(v_world.z * 0.37 + TIME * 0.4);
    float band = smoothstep(0.35, 1.3, ripple);
    vec3 col = mix(deep_color.rgb, ripple_color.rgb, band * 0.5);
    ALBEDO = col;
    ALPHA = deep_color.a;
    ROUGHNESS = 0.12;
    METALLIC = 0.25;
    SPECULAR = 0.65;
}