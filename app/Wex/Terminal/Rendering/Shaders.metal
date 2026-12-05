// Draws a terminal frame as instanced quads: solid rectangles and glyphs from the atlas.
#include <metal_stdlib>
using namespace metal;

// Must match QuadInstance.swift.
struct Quad {
    float2 origin;
    float2 size;
    float4 color;
    float4 atlas;
    uint kind;
};

// Must match TerminalRenderer.draw.
struct Uniforms {
    float2 viewport;
    // Pixels added to every quad (smooth scrolling).
    float2 shift;
};

struct Fragment {
    float4 position [[position]];
    float4 color;
    float2 uv;
    uint kind [[flat]];
};

vertex Fragment quad_vertex(uint vertexID [[vertex_id]],
                            uint instanceID [[instance_id]],
                            device const Quad *quads [[buffer(0)]],
                            constant Uniforms &uniforms [[buffer(1)]]) {
    Quad quad = quads[instanceID];
    float2 corner = float2(vertexID & 1, vertexID >> 1);
    float2 pixel = quad.origin + corner * quad.size + uniforms.shift;
    Fragment out;
    out.position = float4(pixel.x / uniforms.viewport.x * 2.0 - 1.0,
                          1.0 - pixel.y / uniforms.viewport.y * 2.0, 0.0, 1.0);
    out.color = quad.color;
    out.uv = quad.atlas.xy + corner * quad.atlas.zw;
    out.kind = quad.kind;
    return out;
}

// Output is premultiplied alpha (blend: one, one minus source alpha).
fragment float4 quad_fragment(Fragment in [[stage_in]], texture2d<float> atlas [[texture(0)]]) {
    constexpr sampler pixels(coord::pixel, filter::nearest);
    if (in.kind == 0) {
        return float4(in.color.rgb * in.color.a, in.color.a);
    }
    float4 texel = atlas.sample(pixels, in.uv);
    if (in.kind == 2) {
        return texel * in.color.a;
    }
    float alpha = texel.a * in.color.a;
    return float4(in.color.rgb * alpha, alpha);
}
