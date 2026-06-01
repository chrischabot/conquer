shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back;

// One texel per map cell. r = visibility factor:
//   ~0.03 unexplored shroud, ~0.63 explored-but-fogged, 1.0 currently visible.
uniform sampler2D fogmap : filter_linear, repeat_disable;
uniform vec2 map_size = vec2(128.0, 128.0);

varying vec3 v_world;


void vertex() {
    v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}


void fragment() {
    vec2 uv = v_world.xz / map_size;
    // Beyond the map edge: fully shrouded.
    if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) {
        ALBEDO = vec3(0.0);
        ALPHA = 0.97;
    } else {
        // Soft shroud edge: a small cross blur over neighbouring cells.
        vec2 texel = 1.0 / map_size;
        vec2 cuv = clamp(uv, vec2(0.001), vec2(0.999));
        float visibility = texture(fogmap, cuv).r * 0.4
            + texture(fogmap, clamp(cuv + vec2(texel.x, 0.0), vec2(0.001), vec2(0.999))).r * 0.15
            + texture(fogmap, clamp(cuv - vec2(texel.x, 0.0), vec2(0.001), vec2(0.999))).r * 0.15
            + texture(fogmap, clamp(cuv + vec2(0.0, texel.y), vec2(0.001), vec2(0.999))).r * 0.15
            + texture(fogmap, clamp(cuv - vec2(0.0, texel.y), vec2(0.001), vec2(0.999))).r * 0.15;
        ALBEDO = vec3(0.0);
        ALPHA = clamp(1.0 - visibility, 0.0, 0.97);
    }
}
