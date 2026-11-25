// The tempo and the beat count in seven-segment digits, over the spectrum.
fn chroma(uv: vec2f) -> vec4f {
    let p = chromaPoint(uv);
    var col = frame.color2.rgb * 0.3 + 0.12 * vec3f(frame.bass, frame.mid, frame.treble);
    col = mix(col, params.ink, step(uv.y, chromaSpectrum(uv.x) * 0.25) * 0.35);

    let cell = 0.5;
    let q = (p - vec2f(-0.5 * 3.0 * CHROMA_DIGIT_WIDTH * cell, 0.0)) / cell;
    col = mix(col, params.ink, chromaFill(chromaNumber(q, frame.bpm, 3) * cell, chromaPixel()));

    let small = 0.2;
    let q2 = (p - vec2f(-0.5 * 4.0 * CHROMA_DIGIT_WIDTH * small, -0.5)) / small;
    col = mix(col, vec3f(0.85), chromaFill(chromaNumber(q2, frame.beatCount, 4) * small, chromaPixel()));
    return vec4f(col + vec3f(0.2 * frame.beat), 1.0);
}