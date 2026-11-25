// Each beat sends out a ring. The rings live in state slots 0...7 (x born, y strength, z colour, w alive);
// slot 15 remembers how many beats were already seen.
fn spawnSlot() -> i32 {
    if (frame.beatCount <= chromaState(15u).x) { return -1; }
    var best = 0;
    var oldest = 1.0e9;
    for (var i = 0; i < 8; i++) {
        let s = chromaState(u32(i));
        if (s.w == 0.0) { return i; }
        if (s.x < oldest) { oldest = s.x; best = i; }
    }
    return best;
}

fn chromaUpdate(slot: u32, old: vec4f) -> vec4f {
    if (slot == 15u) { return vec4f(frame.beatCount, 0.0, 0.0, 0.0); }
    if (i32(slot) == spawnSlot()) { return vec4f(frame.time, 0.5 + frame.level, chromaHash11(frame.time), 1.0); }
    if (slot < 8u && old.w > 0.5 && frame.time - old.x > 3.0) { return vec4f(0.0); }
    return old;
}

fn chroma(uv: vec2f) -> vec4f {
    let p = chromaPoint(uv);
    let t = frame.time * 0.1 * params.speed;
    let n = chromaFbm(p * 1.5 + vec2f(t, -t), 4);
    var col = chromaMixOklab(frame.color2.rgb * 0.5, chromaHsv(params.hue, 0.6, 0.35), 0.5 + 0.5 * n);
    for (var i = 0; i < 8; i++) {
        let s = chromaState(u32(i));
        if (s.w > 0.5) {
            let age = (frame.time - s.x) * params.speed;
            let k = clamp(age / 2.5, 0.0, 1.0);
            let radius = chromaEaseOutExpo(k) * frame.focusRadius * 1.6;
            let d = chromaSdRing(p, radius, 0.02 + 0.05 * (1.0 - k));
            let a = chromaFill(d, chromaPixel() * 6.0) * (1.0 - k) * s.y;
            let tint = chromaPalette(s.z, vec3f(0.6), vec3f(0.4), vec3f(1.0), vec3f(0.0, 0.33, 0.67));
            col = chromaMixOklab(col, tint, clamp(a, 0.0, 1.0));
        }
    }
    return vec4f(col, 1.0);
}