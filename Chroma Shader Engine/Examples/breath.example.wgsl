// A shape that breathes with the bass, tinted by the colour param, with optional trails.
fn chroma(uv: vec2f) -> vec4f {
    let p = chromaPoint(uv);
    let r = length(p);
    let a = atan2(p.y, p.x);
    var d = abs(r - frame.focusRadius * (0.8 + 0.3 * frame.bass));
    switch params.shape {
        case 1: { d = abs(r - frame.focusRadius * (0.6 + 0.3 * frame.bass) * (0.8 + 0.2 * cos(a * 5.0 + frame.motion))); }
        case 2: { d = abs(p.y - (chromaSpectrum(uv.x) - 0.5) * 1.2); }
        default: {}
    }
    let glow = exp(-d * 18.0 * params.sharpness);
    let colour = mix(frame.color2.rgb * 0.2, params.tint, glow) + vec3f(0.25 * frame.beat * glow);
    var trail = vec3f(0.0);
    if (params.trails > 0.5) { trail = chromaPrevious(uv).rgb * 0.85 * frame.playing; }
    return vec4f(colour + trail, 1.0);
}