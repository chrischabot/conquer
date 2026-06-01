shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Per-cell material weights (R=base, G=rough/marsh, B=cliff/rock, A=accent),
// generated CPU-side by MapView from the MapData terrain classes + elevation.
uniform sampler2D splatmap : filter_linear, repeat_disable;
uniform vec2 map_size = vec2(128.0, 128.0);
uniform float tex_scale = 0.18;
uniform vec3 tint = vec3(1.0, 1.0, 1.0);
uniform float macro_strength = 0.12;

uniform sampler2D mat1_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D mat1_normal : hint_normal,   filter_linear_mipmap, repeat_enable;
uniform sampler2D mat1_rough  : hint_roughness_gray, filter_linear_mipmap, repeat_enable;
uniform sampler2D mat2_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D mat2_normal : hint_normal,   filter_linear_mipmap, repeat_enable;
uniform sampler2D mat2_rough  : hint_roughness_gray, filter_linear_mipmap, repeat_enable;
uniform sampler2D mat3_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D mat3_normal : hint_normal,   filter_linear_mipmap, repeat_enable;
uniform sampler2D mat3_rough  : hint_roughness_gray, filter_linear_mipmap, repeat_enable;
uniform sampler2D mat4_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D mat4_normal : hint_normal,   filter_linear_mipmap, repeat_enable;
uniform sampler2D mat4_rough  : hint_roughness_gray, filter_linear_mipmap, repeat_enable;

varying vec3 v_world;


void vertex() {
    v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}


void fragment() {
    vec2 suv = clamp(v_world.xz / map_size, vec2(0.001), vec2(0.999));
    vec4 w = texture(splatmap, suv);
    float total = max(w.r + w.g + w.b + w.a, 0.001);
    w /= total;

    vec2 uv = v_world.xz * tex_scale;

    vec3 albedo = texture(mat1_albedo, uv).rgb * w.r
                + texture(mat2_albedo, uv).rgb * w.g
                + texture(mat3_albedo, uv).rgb * w.b
                + texture(mat4_albedo, uv).rgb * w.a;

    float rough = texture(mat1_rough, uv).r * w.r
                + texture(mat2_rough, uv).r * w.g
                + texture(mat3_rough, uv).r * w.b
                + texture(mat4_rough, uv).r * w.a;

    vec3 nm = texture(mat1_normal, uv).xyz * w.r
            + texture(mat2_normal, uv).xyz * w.g
            + texture(mat3_normal, uv).xyz * w.b
            + texture(mat4_normal, uv).xyz * w.a;

    float macro = sin(v_world.x * 0.043 + v_world.z * 0.029)
                * sin(v_world.x * 0.011 - v_world.z * 0.047);
    float macro_f = 1.0 + macro * macro_strength;

    ALBEDO = albedo * 0.86 * tint * macro_f;
    ROUGHNESS = rough;
    NORMAL_MAP = nm;
}