// The pieces of glass as one shape: a glow under them that spills a little onto the page.
fn behind(uv: vec2f) -> vec4f {
    var d = chromaBarSdf(uv, CHROMA_BAR_CAPSULE);
    for (var i = 0; i < CHROMA_BAR_ISLANDS; i++) {
        let id = chromaBarIsland(i);
        if (id < 0) { break; }
        d = min(d, chromaBarSdf(uv, id));
    }
    let glow = select(exp(-d / params.reach), 1.0, d < 0.0) * (0.4 + 0.6 * frame.level) * params.strength;
    let colour = mix(frame.color0.rgb, frame.color1.rgb, 0.5 + 0.5 * sin(uv.x * 4.0 + frame.motion));
    return vec4f(colour * glow, 0.7 * glow);
}
