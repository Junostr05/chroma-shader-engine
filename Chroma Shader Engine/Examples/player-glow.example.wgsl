// Draws the cover where the player puts it, lights the play button, follows the tilt, and answers fingers.
fn chroma(uv: vec2f) -> vec4f {
    let aspect = vec2f(frame.resolution.x / frame.resolution.y, 1.0);
    let p = chromaPoint(uv);
    let drift = frame.tiltSmooth * 0.08;
    var col = mix(frame.color2.rgb * 0.5, frame.color0.rgb * 0.45, clamp(uv.y + drift.y, 0.0, 1.0));
    col += frame.color1.rgb * 0.15 * exp(-length(p - drift * 6.0) * 1.5);

    // The cover, in the player's cover square, with a halo that follows the beat.
    let cs = chromaElementState(CHROMA_ELEMENT_COVER);
    let d = chromaElementSdf(uv, CHROMA_ELEMENT_COVER, 0.07);
    col += frame.color0.rgb * 0.55 * exp(-max(d, 0.0) * 7.0) * (0.3 + 0.7 * cs.z) * (1.0 + frame.beat);
    let cover = chromaCover(chromaElementUv(uv, CHROMA_ELEMENT_COVER)).rgb;
    col = mix(col, cover, 1.0 - smoothstep(-chromaPixel(), chromaPixel(), d));

    // A glow behind the play button, brighter while it is pressed.
    let dp = chromaElementSdf(uv, CHROMA_ELEMENT_PLAY, 0.2);
    let ps = chromaElementState(CHROMA_ELEMENT_PLAY);
    col += frame.accent.rgb * exp(-max(dp, 0.0) * 9.0) * ps.x * (0.3 + 0.9 * ps.y);

    // The progress track, lit up to where the song is.
    let dg = chromaElementSdf(uv, CHROMA_ELEMENT_PROGRESS, 0.05);
    let pr = chromaElementState(CHROMA_ELEMENT_PROGRESS);
    let rect = chromaElement(CHROMA_ELEMENT_PROGRESS);
    let done = step(uv.x, rect.x + rect.z * pr.z);
    col += frame.accent.rgb * exp(-max(dg, 0.0) * 25.0) * ps.x * (0.15 + 0.5 * done);

    // A ring from the last tap, and a soft light under every finger.
    let r = length((uv - frame.tap.xy) * aspect);
    col += vec3f(0.55) * exp(-abs(r - frame.tap.z * 0.7) * 60.0) * exp(-frame.tap.z * 2.5);
    for (var i = 0; i < 4; i++) {
        let t = frame.touches[i];
        if (t.z > 0.5 && t.z < 2.5) { col += vec3f(0.5) * exp(-length((uv - t.xy) * aspect) * 22.0); }
    }
    col *= mix(0.7, 1.0, chromaSafeArea(uv));
    return vec4f(col, 1.0);
}