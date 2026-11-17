// Lyrics (only in a shader with "lyrics" in uses): the current line, the one before it and the two after it.
// A 2048 x 256 rgba8 texture holds the four rows, 64 px tall each, as wide as the row's aspect needs.
@group(0) @binding(7) var chromaLyricsTexture: texture_2d<f32>;

const CHROMA_LYRIC_WORDS: i32 = 24;

// Coverage of a lyrics row (0 the line before, 1 the current line, 2 the next, 3 the one after) at p in the row's
// own box: x from 0 to frame.lyricLines[row].z, y from 0 (bottom) to 1 (top).
fn chromaLyric(p: vec2f, row: i32) -> f32 {
    let r = clamp(row, 0, 3);
    let aspect = frame.lyricLines[r].z;
    if (aspect <= 0.0 || p.x < 0.0 || p.y < 0.0 || p.x > aspect || p.y > 1.0) { return 0.0; }
    let uv = vec2f(p.x * 64.0 / 2048.0, (f32(r) + 1.0 - p.y) * 64.0 / 256.0);
    return textureSampleLevel(chromaLyricsTexture, chromaSampler, uv, 0.0).a;
}

// Word i (0..23) of a row: x from, x to (row units), start, end (seconds on position's clock).
fn chromaLyricWord(row: i32, i: i32) -> vec4f {
    return frame.lyricWords[clamp(row, 0, 3) * 24 + clamp(i, 0, 23)];
}

// 0..1 how much of word i of a row has been sung, by position.
fn chromaLyricSung(row: i32, i: i32) -> f32 {
    let w = chromaLyricWord(row, i);
    if (w.w <= w.z) { return select(0.0, 1.0, frame.position >= w.w); }
    return clamp((frame.position - w.z) / (w.w - w.z), 0.0, 1.0);
}

// The word of a row under x (row units), the space after a word counting as its; -1 off the words.
fn chromaLyricWordAt(row: i32, x: f32) -> i32 {
    let r = clamp(row, 0, 3);
    let n = min(i32(frame.lyricLines[r].w), 24);
    for (var i = 0; i < n; i++) {
        let w = chromaLyricWord(r, i);
        var end = w.y;
        if (i + 1 < n) { end = chromaLyricWord(r, i + 1).x; }
        if (x >= w.x && (x < end || (i + 1 == n && x <= end))) { return i; }
    }
    return -1;
}
