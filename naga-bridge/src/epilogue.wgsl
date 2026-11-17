// Chroma contract epilogue: the entry points the contract owns.

struct ChromaVsOut {
    @builtin(position) position: vec4f,
}

@vertex
fn chroma_vs(@builtin(vertex_index) vi: u32) -> ChromaVsOut {
    // One oversized triangle covering the viewport.
    let x = f32((vi << 1u) & 2u);
    let y = f32(vi & 2u);
    var out: ChromaVsOut;
    out.position = vec4f(x * 2.0 - 1.0, y * 2.0 - 1.0, 0.0, 1.0);
    return out;
}

@fragment
fn chroma_fs(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    params = chromaLoadParams();
    let uv = vec2f(pos.x / frame.resolution.x, 1.0 - pos.y / frame.resolution.y);
    let c = chroma(uv);
    let bad = c.rgb != c.rgb;
    let rgb = select(clamp(c.rgb, vec3f(0.0), vec3f(1.0)), vec3f(0.0), bad);
    return vec4f(rgb, 1.0);
}
