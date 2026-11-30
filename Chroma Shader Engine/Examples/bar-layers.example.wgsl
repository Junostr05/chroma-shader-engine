// All three layers: bars of sound behind the glass, a wash on the lit tab and the capsule, and a spark in front for
// every change of tab and every touch.

// Slot 0: x the tab changes seen, y when the last one came.
fn chromaUpdate(slot: u32, old: vec4f) -> vec4f {
    if (slot == 0u && frame.barTab.w > old.x) { return vec4f(frame.barTab.w, frame.time, 0.0, 0.0); }
    return old;
}

fn behind(uv: vec2f) -> vec4f {
    let column = floor(uv.x * 36.0);
    let level = chromaSpectrum(column / 36.0);
    let top = 0.08 + level * 0.8;
    let inside = step(uv.y, top) * step(0.18, fract(uv.x * 36.0));
    let a = inside * (0.25 + 0.55 * (uv.y / top)) * frame.barShown;
    let colour = mix(frame.color1.rgb, frame.color0.rgb, uv.y);
    return vec4f(colour * a, a);
}

fn glass(uv: vec2f) -> vec4f {
    // A soft light inside the selection bubble, and the track's progress along the capsule's bottom.
    let bubble = chromaBarCoverage(uv, CHROMA_BAR_BUBBLE);
    let r = chromaBarRect(CHROMA_BAR_CAPSULE);
    let p = chromaBarPoint(uv);
    let line = chromaBarCoverage(uv, CHROMA_BAR_CAPSULE) * step(p.y, r.y + 2.0) * step(p.x, r.x + r.z * frame.progress);
    let a = clamp(bubble * (0.12 + 0.2 * frame.beat) + line * 0.9, 0.0, 1.0);
    return vec4f(frame.color0.rgb * a, a);
}

fn front(uv: vec2f) -> vec4f {
    let p = chromaBarPoint(uv);
    // A ring from the lit tab when the tab changes.
    let lit = chromaBarRect(CHROMA_BAR_LIT);
    let since = frame.time - chromaState(0u).y;
    var glow = 0.0;
    if (chromaState(0u).x > 0.0) {
        let d = abs(length(p - (lit.xy + lit.zw * 0.5)) - since * 220.0);
        glow = exp(-d / 3.0) * exp(-since * 4.0);
    }
    // And light under every finger.
    for (var i = 0; i < 4; i++) {
        let touch = frame.touches[i];
        if (touch.z > 0.0 && touch.z < 3.0) { glow += exp(-length(p - chromaBarPoint(touch.xy)) / 18.0) * 0.6; }
    }
    let a = clamp(glow, 0.0, 1.0);
    return vec4f(frame.color0.rgb * a, a * 0.5);
}
