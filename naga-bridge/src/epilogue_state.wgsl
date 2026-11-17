
// The state pass: one pixel per slot, run before the main pass.
@fragment
fn chroma_state_fs(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    params = chromaLoadParams();
    let slot = u32(pos.x);
    let old = textureLoad(chromaStateTexture, vec2i(i32(slot), 0), 0);
    let v = chromaUpdate(slot, old);
    let bad = (v != v) | (abs(v) > vec4f(3.0e38));
    return select(v, vec4f(0.0), bad);
}
