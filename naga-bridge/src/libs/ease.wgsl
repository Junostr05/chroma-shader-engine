// lib ease@1: easing curves on t in 0..1.

fn chromaEaseInQuad(t: f32) -> f32 { let x = clamp(t, 0.0, 1.0); return x * x; }
fn chromaEaseOutQuad(t: f32) -> f32 { let x = clamp(t, 0.0, 1.0); return 1.0 - (1.0 - x) * (1.0 - x); }
fn chromaEaseInOutQuad(t: f32) -> f32 {
    let x = clamp(t, 0.0, 1.0);
    return select(1.0 - pow(-2.0 * x + 2.0, 2.0) * 0.5, 2.0 * x * x, x < 0.5);
}
fn chromaEaseInCubic(t: f32) -> f32 { let x = clamp(t, 0.0, 1.0); return x * x * x; }
fn chromaEaseOutCubic(t: f32) -> f32 { let x = 1.0 - clamp(t, 0.0, 1.0); return 1.0 - x * x * x; }
fn chromaEaseInOutCubic(t: f32) -> f32 {
    let x = clamp(t, 0.0, 1.0);
    let y = -2.0 * x + 2.0;
    return select(1.0 - y * y * y * 0.5, 4.0 * x * x * x, x < 0.5);
}
fn chromaEaseInOutSine(t: f32) -> f32 { return -(cos(CHROMA_PI * clamp(t, 0.0, 1.0)) - 1.0) * 0.5; }
fn chromaEaseOutExpo(t: f32) -> f32 {
    let x = clamp(t, 0.0, 1.0);
    return select(1.0 - pow(2.0, -10.0 * x), 1.0, x >= 1.0);
}
fn chromaEaseOutBack(t: f32) -> f32 {
    let x = clamp(t, 0.0, 1.0) - 1.0;
    let c1 = 1.70158;
    return 1.0 + (c1 + 1.0) * x * x * x + c1 * x * x;
}
fn chromaEaseOutElastic(t: f32) -> f32 {
    let x = clamp(t, 0.0, 1.0);
    if (x <= 0.0) { return 0.0; }
    if (x >= 1.0) { return 1.0; }
    return pow(2.0, -10.0 * x) * sin((x * 10.0 - 0.75) * (CHROMA_TAU / 3.0)) + 1.0;
}
fn chromaEaseOutBounce(t: f32) -> f32 {
    var x = clamp(t, 0.0, 1.0);
    let n1 = 7.5625;
    let d1 = 2.75;
    if (x < 1.0 / d1) { return n1 * x * x; }
    if (x < 2.0 / d1) { x -= 1.5 / d1; return n1 * x * x + 0.75; }
    if (x < 2.5 / d1) { x -= 2.25 / d1; return n1 * x * x + 0.9375; }
    x -= 2.625 / d1;
    return n1 * x * x + 0.984375;
}

// low < high. 0 below low, 1 above high, with zero first and second derivative at both ends.
fn chromaSmootherstep(low: f32, high: f32, x: f32) -> f32 {
    let t = clamp((x - low) / max(high - low, 1.0e-9), 0.0, 1.0);
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

// 1 at the start of every `period` seconds, falling to 0 over `width` seconds.
fn chromaPulse(time: f32, period: f32, width: f32) -> f32 {
    let p = max(period, 1.0e-6);
    let phase = (time - floor(time / p) * p);
    return 1.0 - chromaSmootherstep(0.0, max(width, 1.0e-6), phase);
}
