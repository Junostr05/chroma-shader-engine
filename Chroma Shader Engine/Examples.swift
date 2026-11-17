import Foundation

struct ShaderExample: Identifiable {
    var name: String
    var manifest: String
    var source: String
    var id: String { name }
}

/// Built-in shaders, to try the engine with until shaders are loaded from a folder.
enum Examples {
    static let all: [ShaderExample] = [breath, ripples, counters, nowPlaying, playerGlow, DitherSmoke.example]

    static let breath = ShaderExample(
        name: "Breath",
        manifest: #"""
{ "contract": 1, "name": "Breath", "fps": 60, "scale": 0.5, "uses": ["previous"],
  "params": [
    { "id": "sharpness", "label": "Sharpness", "type": "float", "min": 0.5, "max": 3, "default": 1, "step": 0.05 },
    { "id": "tint", "label": "Tint", "type": "color", "default": "#2f5bff" },
    { "id": "trails", "label": "Trails", "type": "toggle", "default": true },
    { "id": "shape", "label": "Shape", "type": "choice", "options": ["Ring", "Star", "Bars"], "default": "Ring" }
  ] }
"""#,
        source: #"""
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
"""#)

    static let ripples = ShaderExample(
        name: "Ripples (state, libs)",
        manifest: #"""
{ "contract": 1, "name": "Ripples", "uses": ["state"], "libs": ["noise", "sdf", "color", "ease"],
  "params": [
    { "id": "speed", "label": "Speed", "type": "float", "min": 0.5, "max": 3, "default": 1.5, "step": 0.05 },
    { "id": "hue", "label": "Hue", "type": "float", "min": 0, "max": 1, "default": 0.6, "step": 0.01 }
  ] }
"""#,
        source: #"""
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
"""#)

    static let counters = ShaderExample(
        name: "Counters (digits)",
        manifest: #"""
{ "contract": 1, "name": "Counters", "libs": ["digits", "sdf"],
  "params": [ { "id": "ink", "label": "Ink", "type": "color", "default": "#7cf6c8" } ] }
"""#,
        source: #"""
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
"""#)

    static let nowPlaying = ShaderExample(
        name: "Now Playing (cover, lyrics, texts)",
        manifest: #"""
{ "contract": 1, "name": "Now Playing", "uses": ["text", "lyrics", "texts"], "libs": ["color", "sdf"],
  "texts": [
    { "id": "title", "template": "{title}", "font": "system-rounded", "size": 26, "weight": "bold", "maxWidth": 300 },
    { "id": "clock", "template": "{elapsed} / {duration}   {bpm} BPM   {key}", "font": "system-mono", "size": 12 }
  ] }
"""#,
        source: #"""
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
"""#)

    static let playerGlow = ShaderExample(
        name: "Player (layout, touch, device)",
        manifest: #"""
{ "contract": 1, "name": "Player Glow", "uses": ["layout", "touch", "device", "tilt", "smooth"] }
"""#,
        source: #"""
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
"""#)
}
