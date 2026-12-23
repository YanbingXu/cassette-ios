#include <metal_stdlib>
using namespace metal;

vertex float4 smokeVertex(uint vertexID [[vertex_id]]) {
    const float2 corners[] = {float2(-0.7, -0.6), float2(0.7, -0.6), float2(0, 0.7)};
    return float4(corners[vertexID], 0, 1);
}

fragment float4 smokeFragment() {
    return float4(0.95, 0.38, 0.1, 1);
}
