// The cover with its colours, the title, the lyrics with the sung words lit, and the clock.
fn lyricAt(p: vec2f, row: i32, centre: vec2f, wanted: f32) -> vec2f {
    let aspect = frame.lyricLines[row].z;
    if (aspect <= 0.0) { return vec2f(0.0); }
    let room = frame.resolution.x / min(frame.resolution.x, frame.resolution.y) * 1.8;
    let height = min(wanted, room / aspect);
    let local = (p - centre) / height + vec2f(aspect * 0.5, 0.5);
    let wi = chromaLyricWordAt(row, local.x);
    var sung = 0.0;
    if (wi >= 0) { sung = chromaLyricSung(row, wi); }
    return vec2f(chromaLyric(local, row) * frame.lyricsReady, sung);
}

fn chroma(uv: vec2f) -> vec4f {
    let p = chromaPoint(uv);
    var col = mix(frame.color2.rgb * 0.7, frame.color0.rgb * 0.55, clamp(uv.y, 0.0, 1.0));
    col += frame.color1.rgb * 0.18 * exp(-length(p - vec2f(0.0, 0.3)) * 1.6) * (1.0 + frame.beat);

    // The cover, a rounded square with a soft shadow.
    let centre = vec2f(0.0, 0.3);
    let half = 0.56 * (0.97 + 0.03 * frame.bass);
    let d = chromaSdRoundBox(p - centre, vec2f(half), 0.07);
    col = mix(col, vec3f(0.0), 0.35 * exp(-max(d, 0.0) * 9.0) * (1.0 - chromaFill(d, chromaPixel())));
    let cover = chromaCover((p - centre) / (2.0 * half) + vec2f(0.5)).rgb;
    col = mix(col, cover, chromaFill(d, chromaPixel()));

    // The lyrics: the line before, the current line (sung words lit), the next two.
    let l0 = lyricAt(p, 0, vec2f(0.0, -0.56), 0.075);
    let l1 = lyricAt(p, 1, vec2f(0.0, -0.76), 0.11);
    let l2 = lyricAt(p, 2, vec2f(0.0, -0.96), 0.075);
    let l3 = lyricAt(p, 3, vec2f(0.0, -1.12), 0.06);
    col = mix(col, vec3f(1.0), l0.x * 0.35);
    col = mix(col, mix(frame.color0.rgb * 0.5 + vec3f(0.35), vec3f(1.0), l1.y) , l1.x * mix(0.55, 1.0, l1.y));
    col = mix(col, vec3f(1.0), l2.x * 0.45);
    col = mix(col, vec3f(1.0), l3.x * 0.25);

    // Without lyrics the artist stands there instead.
    let artistAspect = frame.textAspect.y;
    if (artistAspect > 0.0 && frame.lyricsReady < 0.5) {
        let h = min(0.1, 1.6 / artistAspect);
        let local = (p - vec2f(0.0, -0.76)) / h + vec2f(artistAspect * 0.5, 0.5);
        col = mix(col, vec3f(1.0), chromaText(local, 1) * 0.8 * (1.0 - frame.lyricsReady));
    }

    // The title and the clock.
    let ts = chromaLabelSize(labels.title);
    let title = chromaLabel(uv, labels.title, vec4f(0.5 - 0.5 * ts.x, 0.9, ts));
    col = col * (1.0 - title.a) + title.rgb;
    let cs = chromaLabelSize(labels.clock);
    let clock = chromaLabel(uv, labels.clock, vec4f(0.5 - 0.5 * cs.x, 0.03, cs));
    col = col * (1.0 - clock.a * 0.7) + clock.rgb * 0.7;

    // Progress along the bottom.
    col = mix(col, vec3f(1.0), step(uv.y, 0.006) * step(uv.x, frame.progress) * 0.8);
    return vec4f(col, 1.0);
}