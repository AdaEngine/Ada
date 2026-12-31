import package::mesh_visibility::{surface, meshOrientation, isVisibleFace, isVisibleFade, baseColorAlpha};
@if(ADA_MORPH) import package::mesh_morph::morphPosition;

// ADA_DEPTH_NORMAL: the half-resolution prepass of dynamic global illumination, which also writes the interpolated
// world normal of the surface, octahedral-encoded, to a second target.

// Shader Graph materials (ADA_SHADER_GRAPH) receive the generated graph source at this marker line.
// ADA_GRAPH_SOURCE_MARKER

struct ShadowInput {
    @location(0) position: vec3f,
    @if(ADA_DEPTH_NORMAL) @location(1) normal: vec3f,
    @location(2) uv0: vec2f,
    @location(3) vertexColor: vec4f,
    @location(5) model0: vec4f,
    @location(6) model1: vec4f,
    @location(7) model2: vec4f,
    @location(8) model3: vec4f,
    @location(9) color: vec4f,
    @location(12) flags: vec4f,
    @location(13) joints: vec4f,
    @location(14) weights: vec4f,
    @location(15) uv1: vec2f,
    @if(ADA_MORPH) @builtin(vertex_index) vertexIndex: u32,
}

struct ShadowVertex {
    @builtin(position) position: vec4f,
    @location(0) uv0: vec2f,
    @location(1) uv1: vec2f,
    @location(2) alpha: f32,
    @location(3) tileBounds: vec4f,
    @location(4) fade: f32,
    @location(5) @interpolate(flat) orientation: f32,
    @if(ADA_DEPTH_NORMAL) @location(6) worldNormal: vec3f,
    @if(ADA_DEPTH_NORMAL) @location(7) viewDepth: f32,
}

struct ShadowOutput {
    @location(0) depth: vec4f,
    @if(ADA_DEPTH_NORMAL) @location(1) normal: vec4f,
}

struct ShadowView {
    viewProjection: mat4x4f,
    tileBounds: vec4f,
}

struct SkinningUniform {
    matrices: array<mat4x4f>,
}

@group(0) @binding(2) var<uniform> shadowView: ShadowView;
@group(0) @binding(14) var<storage, read> skinning: SkinningUniform;

fn skinTransform(input: ShadowInput) -> mat4x4f {
    let jointBase = i32(max(0.0, -input.flags.y));
    return skinning.matrices[jointBase + i32(input.joints.x)] * input.weights.x
        + skinning.matrices[jointBase + i32(input.joints.y)] * input.weights.y
        + skinning.matrices[jointBase + i32(input.joints.z)] * input.weights.z
        + skinning.matrices[jointBase + i32(input.joints.w)] * input.weights.w;
}

@vertex
fn directional_shadow_3d_vertex(input: ShadowInput) -> ShadowVertex {
    var localPosition = input.position;
    @if(ADA_MORPH) localPosition = morphPosition(localPosition, input.vertexIndex, false);
    var model = mat4x4f(input.model0, input.model1, input.model2, input.model3);
    if input.joints.x >= 0.0 {
        model = model * skinTransform(input);
    }
    let position = shadowView.viewProjection * (model * vec4f(localPosition, 1.0));
    // Field by field, so that the optional normal of the depth-normal variant does not change the constructor.
    var out: ShadowVertex;
    out.position = position;
    out.uv0 = input.uv0;
    out.uv1 = input.uv1;
    out.alpha = input.color.a * input.vertexColor.a;
    out.tileBounds = shadowView.tileBounds;
    out.fade = input.flags.w;
    out.orientation = meshOrientation(model);
    @if(ADA_DEPTH_NORMAL) {
        // The rest pose's normal for morphed meshes: the morph module of the main pass binds the same slots.
        let basis = mat3x3f(model[0].xyz, model[1].xyz, model[2].xyz);
        let determinantValue = determinant(basis);
        var normalMatrix = mat3x3f(vec3f(1.0, 0.0, 0.0), vec3f(0.0, 1.0, 0.0), vec3f(0.0, 0.0, 1.0));
        if abs(determinantValue) > 0.000001 {
            normalMatrix = mat3x3f(cross(basis[1], basis[2]), cross(basis[2], basis[0]), cross(basis[0], basis[1]))
                * (1.0 / determinantValue);
        }
        out.worldNormal = normalMatrix * input.normal;
        // The clip w of a perspective projection is the depth along the view direction.
        out.viewDepth = position.w;
    }
    return out;
}

@if(ADA_DEPTH_NORMAL)
fn encodeNormal(normal: vec3f) -> vec2f {
    let projected = normal.xy / (abs(normal.x) + abs(normal.y) + abs(normal.z));
    if normal.z >= 0.0 {
        return projected;
    }
    return (vec2f(1.0) - abs(projected.yx)) * select(vec2f(-1.0), vec2f(1.0), projected >= vec2f(0.0));
}

@fragment
fn directional_shadow_3d_fragment(input: ShadowVertex, @builtin(front_facing) frontFacing: bool) -> ShadowOutput {
    let pixel = input.position.xy;
    if any(pixel < input.tileBounds.xy) || any(pixel >= input.tileBounds.zw)
        || !isVisibleFade(pixel, input.fade) || !isVisibleFace(frontFacing, input.orientation) {
        discard;
    }
    let mode = surface.surfaceProperties.w;
    if mode > 0.5 && mode < 1.5 {
        var alpha = 0.0;
        @if(ADA_SHADER_GRAPH) {
            let graph = ada_graph_evaluate(input.uv0);
            alpha = graph.color.a * graph.alpha * input.alpha;
        }
        @if(!ADA_SHADER_GRAPH) {
            alpha = baseColorAlpha(input.uv0, input.uv1) * input.alpha;
        }
        if alpha < surface.surfaceProperties.z {
            discard;
        }
    }
    var out: ShadowOutput;
    out.depth = vec4f(input.position.z);
    @if(ADA_CONTACT_DEPTH && !ADA_SHADER_GRAPH) {
        // Only standard opaque coverage can reject later fragments. Masked UVs can differ
        // in the material pass, e.g. after parallax. Keep that depth for shadow rays only.
        if mode < 0.5 {
            out.depth.x = -input.position.z;
        }
    }
    @if(ADA_DEPTH_NORMAL) {
        // The back of a two-sided surface faces the other way.
        let front = select(frontFacing, !frontFacing, input.orientation < 0.0);
        let normal = normalize(input.worldNormal) * select(-1.0, 1.0, front);
        out.normal = vec4f(encodeNormal(normal), input.viewDepth, 0.0);
    }
    return out;
}
