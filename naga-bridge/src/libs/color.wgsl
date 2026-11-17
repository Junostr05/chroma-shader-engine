// lib color@1: every colour here is sRGB-encoded 0..1 like the contract's own, except chromaToLinear's result.

fn chromaToLinear(c: vec3f) -> vec3f {
    let lo = c / 12.92;
    let hi = pow((max(c, vec3f(0.0)) + vec3f(0.055)) / 1.055, vec3f(2.4));
    return select(hi, lo, c <= vec3f(0.04045));
}

fn chromaToSrgb(c: vec3f) -> vec3f {
    let lo = c * 12.92;
    let hi = 1.055 * pow(max(c, vec3f(0.0)), vec3f(1.0 / 2.4)) - vec3f(0.055);
    return select(hi, lo, c <= vec3f(0.0031308));
}

// sRGB -> Oklab (L, a, b).
fn chromaOklab(srgb: vec3f) -> vec3f {
    let c = chromaToLinear(srgb);
    let l = 0.4122214708 * c.x + 0.5363325363 * c.y + 0.0514459929 * c.z;
    let m = 0.2119034982 * c.x + 0.6806995451 * c.y + 0.1073969566 * c.z;
    let s = 0.0883024619 * c.x + 0.2817188376 * c.y + 0.6299787005 * c.z;
    let l_ = pow(max(l, 0.0), 1.0 / 3.0);
    let m_ = pow(max(m, 0.0), 1.0 / 3.0);
    let s_ = pow(max(s, 0.0), 1.0 / 3.0);
    return vec3f(
        0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_,
        1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_,
        0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_);
}

// Oklab -> sRGB, clamped to 0..1.
fn chromaFromOklab(lab: vec3f) -> vec3f {
    let l_ = lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z;
    let m_ = lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z;
    let s_ = lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z;
    let l = l_ * l_ * l_;
    let m = m_ * m_ * m_;
    let s = s_ * s_ * s_;
    let c = vec3f(
        4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
        -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
        -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s);
    return clamp(chromaToSrgb(clamp(c, vec3f(0.0), vec3f(1.0))), vec3f(0.0), vec3f(1.0));
}

// Mixes two sRGB colours in Oklab, which keeps the lightness steady.
fn chromaMixOklab(a: vec3f, b: vec3f, t: f32) -> vec3f {
    return chromaFromOklab(mix(chromaOklab(a), chromaOklab(b), t));
}

// h 0..1 round the wheel, s and v 0..1.
fn chromaHsv(h: f32, s: f32, v: f32) -> vec3f {
    let k = vec3f(1.0, 2.0 / 3.0, 1.0 / 3.0);
    let p = abs(fract(vec3f(h) + k) * 6.0 - vec3f(3.0));
    return v * mix(vec3f(1.0), clamp(p - vec3f(1.0), vec3f(0.0), vec3f(1.0)), s);
}

// -> (h, s, v), each 0..1.
fn chromaRgbToHsv(c: vec3f) -> vec3f {
    let mx = max(c.x, max(c.y, c.z));
    let mn = min(c.x, min(c.y, c.z));
    let d = mx - mn;
    var h = 0.0;
    if (d > 1.0e-6) {
        if (mx == c.x) { h = ((c.y - c.z) / d) % 6.0; }
        else if (mx == c.y) { h = (c.z - c.x) / d + 2.0; }
        else { h = (c.x - c.y) / d + 4.0; }
        h = fract(h / 6.0);
    }
    var s = 0.0;
    if (mx > 0.0) { s = d / mx; }
    return vec3f(h, s, mx);
}

// Inigo Quilez's cosine palette: a + b * cos(tau * (c * t + d)).
fn chromaPalette(t: f32, a: vec3f, b: vec3f, c: vec3f, d: vec3f) -> vec3f {
    return a + b * cos(CHROMA_TAU * (c * t + d));
}

// Relative luminance of an sRGB colour, 0..1.
fn chromaLuminance(c: vec3f) -> f32 {
    return dot(chromaToLinear(c), vec3f(0.2126, 0.7152, 0.0722));
}
