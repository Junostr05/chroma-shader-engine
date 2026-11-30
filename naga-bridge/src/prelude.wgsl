// Chroma contract prelude (contract 1). Prepended to every shader.
// Owned by the engine: user code may not redeclare anything below.

const CHROMA_PI: f32 = 3.14159265358979;
const CHROMA_TAU: f32 = 6.28318530717959;

struct ChromaFrame {
    resolution: vec2f,
    focus: vec2f,
    focusRadius: f32,
    time: f32,
    deltaTime: f32,
    frameIndex: u32,
    motion: f32,
    level: f32,
    bass: f32,
    mid: f32,
    treble: f32,
    beat: f32,
    beatCount: f32,
    bpm: f32,
    energy: f32,
    brightness: f32,
    position: f32,
    duration: f32,
    progress: f32,
    playing: f32,
    sinceTrackChange: f32,
    trackSeed: f32,
    tilt: vec2f,
    clipReady: f32,
    textReady: f32,
    textAspect: vec4f,
    color0: vec4f,
    color1: vec4f,
    color2: vec4f,
    accent: vec4f,
    key: array<vec4f, 3>,
    paramSlots: array<vec4f, 8>,
    //<lyrics-fields>
    lyricsReady: f32,
    lyricsTiming: f32,
    lyricIndex: f32,
    lyricCount: f32,
    lyricLines: array<vec4f, 4>,
    lyricWords: array<vec4f, 96>,
    //</lyrics-fields>
    safeArea: vec4f,
    isTablet: f32,
    aspectRatio: f32,
    pixelsPerPoint: f32,
    landscape: f32,
    touches: array<vec4f, 4>,
    touchTimes: array<vec4f, 4>,
    tap: vec4f,
    touchCount: f32,
    touchDown: f32,
    sinceTouch: f32,
    pinch: f32,
    tapCount: f32,
    downCount: f32,
    upCount: f32,
    newTaps: f32,
    newDowns: f32,
    newUps: f32,
    tapElement: i32,
    downElement: i32,
    touchElements: vec4i,
    elementRects: array<vec4f, 32>,
    elementStates: array<vec4f, 32>,
    tiltSmooth: vec2f,
    levelSmooth: f32,
    bassSmooth: f32,
    labelRects: array<vec4f, 8>,
    labelSizes: array<vec4f, 8>,
    labelChars: array<vec4f, 2>,
    discReady: f32,
    discReal: f32,
    logoReady: f32,
    logoAspect: f32,
    logoReal: f32,
    photoReady: f32,
    beatPhase: f32,
    beatConfidence: f32,
}

@group(0) @binding(0) var<uniform> frame: ChromaFrame;
@group(0) @binding(1) var chromaSampler: sampler;
@group(0) @binding(2) var chromaCoverTexture: texture_2d<f32>;
@group(0) @binding(3) var chromaClipTexture: texture_2d<f32>;
@group(0) @binding(4) var chromaTextTexture: texture_2d<f32>;
// 256 x 2, r32float: row 0 = 128 spectrum bands, row 1 = 256 oscilloscope samples (textureLoad only).
@group(0) @binding(5) var chromaSoundTexture: texture_2d<f32>;
@group(0) @binding(6) var chromaPreviousTexture: texture_2d<f32>;
// 2048 x 256 rgba8 holding the lyrics rows is binding 7 (only with "lyrics", see prelude_lyrics.wgsl).
// 16 x 1, rgba32float: the shader's memory (see chromaState).
@group(0) @binding(8) var chromaStateTexture: texture_2d<f32>;

// The manifest's texts, drawn by the app into one atlas (rgba8, white, premultiplied) and, per text, the x where
// each character ends (r32float, one row per text).
@group(0) @binding(9) var chromaLabelsTexture: texture_2d<f32>;
@group(0) @binding(10) var chromaLabelMetaTexture: texture_2d<f32>;

// The playing album's CD from above, 512 x 512: its print (premultiplied) and what it is made of (r bare metal,
// g roughness, b clear plastic).
@group(0) @binding(11) var chromaDiscTexture: texture_2d<f32>;
@group(0) @binding(12) var chromaDiscMaterialTexture: texture_2d<f32>;
// The artist's mark in a 1024 x 128 box (white, premultiplied; as wide as its aspect needs), and the artist's photo
// (512 x 512 with mipmaps).
@group(0) @binding(13) var chromaLogoTexture: texture_2d<f32>;
@group(0) @binding(14) var chromaPhotoTexture: texture_2d<f32>;

const CHROMA_STATE_SLOTS: u32 = 16u;

// The shader's memory, slot 0..15: this frame's values in chroma, last frame's inside chromaUpdate.
fn chromaState(slot: u32) -> vec4f {
    return textureLoad(chromaStateTexture, vec2i(i32(min(slot, 15u)), 0), 0);
}

// ---- coordinates -------------------------------------------------------

fn chromaPoint(uv: vec2f) -> vec2f {
    let shorter = min(frame.resolution.x, frame.resolution.y);
    return (uv - frame.focus) * frame.resolution * (2.0 / shorter);
}

fn chromaPixel() -> f32 {
    return 2.0 / min(frame.resolution.x, frame.resolution.y);
}

// ---- parameters --------------------------------------------------------

fn chromaParam(i: i32) -> f32 {
    let k = clamp(i, 0, 31);
    let v = frame.paramSlots[k / 4];
    switch k % 4 {
        case 0: { return v.x; }
        case 1: { return v.y; }
        case 2: { return v.z; }
        default: { return v.w; }
    }
}

fn chromaKey(i: i32) -> f32 {
    let k = ((i % 12) + 12) % 12;
    let v = frame.key[k / 4];
    switch k % 4 {
        case 0: { return v.x; }
        case 1: { return v.y; }
        case 2: { return v.z; }
        default: { return v.w; }
    }
}

// ---- sound -------------------------------------------------------------

fn chromaSpectrum(x: f32) -> f32 {
    let f = clamp(x, 0.0, 1.0) * 127.0;
    let i0 = i32(floor(f));
    let i1 = min(i0 + 1, 127);
    let a = textureLoad(chromaSoundTexture, vec2i(i0, 0), 0).r;
    let b = textureLoad(chromaSoundTexture, vec2i(i1, 0), 0).r;
    return mix(a, b, f - floor(f));
}

fn chromaWave(x: f32) -> f32 {
    let f = clamp(x, 0.0, 1.0) * 255.0;
    let i0 = i32(floor(f));
    let i1 = min(i0 + 1, 255);
    let a = textureLoad(chromaSoundTexture, vec2i(i0, 1), 0).r;
    let b = textureLoad(chromaSoundTexture, vec2i(i1, 1), 0).r;
    return mix(a, b, f - floor(f));
}

// ---- images ------------------------------------------------------------

fn chromaCover(uv: vec2f) -> vec4f {
    return textureSampleLevel(chromaCoverTexture, chromaSampler, vec2f(uv.x, 1.0 - uv.y), 0.0);
}

// The cover blurred: the sharp cover at blur 0, the whole cover as one colour at 1 (its mipmap levels 0..8).
fn chromaCoverBlur(uv: vec2f, blur: f32) -> vec4f {
    return textureSampleLevel(chromaCoverTexture, chromaSampler, vec2f(uv.x, 1.0 - uv.y), clamp(blur, 0.0, 1.0) * 8.0);
}

fn chromaPhoto(uv: vec2f) -> vec4f {
    return textureSampleLevel(chromaPhotoTexture, chromaSampler, vec2f(uv.x, 1.0 - uv.y), 0.0);
}

// The photo out of focus (its mipmap levels 0..9).
fn chromaPhotoBlur(uv: vec2f, blur: f32) -> vec4f {
    return textureSampleLevel(chromaPhotoTexture, chromaSampler, vec2f(uv.x, 1.0 - uv.y), clamp(blur, 0.0, 1.0) * 9.0);
}

// The disc's print and material over the disc's square (0 outside it).
fn chromaDisc(uv: vec2f) -> vec4f {
    if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) { return vec4f(0.0); }
    return textureSampleLevel(chromaDiscTexture, chromaSampler, vec2f(uv.x, 1.0 - uv.y), 0.0);
}

fn chromaDiscMaterial(uv: vec2f) -> vec3f {
    if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) { return vec3f(0.0); }
    return textureSampleLevel(chromaDiscMaterialTexture, chromaSampler, vec2f(uv.x, 1.0 - uv.y), 0.0).rgb;
}

// The artist's mark at p in its own box: x from 0 to frame.logoAspect, y from 0 (bottom) to 1 (top). Premultiplied.
fn chromaLogo(p: vec2f) -> vec4f {
    let aspect = frame.logoAspect;
    if (aspect <= 0.0 || p.x < 0.0 || p.y < 0.0 || p.x > aspect || p.y > 1.0) { return vec4f(0.0); }
    return textureSampleLevel(chromaLogoTexture, chromaSampler, vec2f(p.x * 128.0 / 1024.0, 1.0 - p.y), 0.0);
}

// The mark as large as fits rect (x, y bottom left, width, height in uv), centred, never stretched.
fn chromaLogoFit(uv: vec2f, rect: vec4f) -> vec4f {
    let aspect = max(frame.logoAspect, 0.0001);
    let box = rect.zw * frame.resolution;
    let s = max(min(box.x / aspect, box.y), 0.0001);
    let size = vec2f(aspect * s, s);
    let local = (uv - rect.xy) * frame.resolution - (box - size) * 0.5;
    return chromaLogo(local / s);
}

fn chromaClip(uv: vec2f) -> vec4f {
    return textureSampleLevel(chromaClipTexture, chromaSampler, vec2f(uv.x, 1.0 - uv.y), 0.0);
}

fn chromaArtwork(uv: vec2f) -> vec4f {
    let cover = chromaCover(uv);
    let d = vec2f(textureDimensions(chromaClipTexture));
    let side = min(d.x, d.y);
    let c = (vec2f(0.5) + (uv - vec2f(0.5)) * side / d);
    let clip = textureSampleLevel(chromaClipTexture, chromaSampler, vec2f(c.x, 1.0 - c.y), 0.0);
    return mix(cover, clip, frame.clipReady);
}

fn chromaPrevious(uv: vec2f) -> vec4f {
    return textureSampleLevel(chromaPreviousTexture, chromaSampler, vec2f(uv.x, 1.0 - uv.y), 0.0);
}

// ---- hash and noise ----------------------------------------------------

fn chromaHash(p: vec2f) -> f32 {
    var q = fract(vec3f(p.x, p.y, p.x) * 0.1031);
    q += dot(q, q.yzx + vec3f(33.33));
    return fract((q.x + q.y) * q.z);
}

fn chromaNoise(p: vec2f) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (vec2f(3.0) - 2.0 * f);
    let a = chromaHash(i);
    let b = chromaHash(i + vec2f(1.0, 0.0));
    let c = chromaHash(i + vec2f(0.0, 1.0));
    let d = chromaHash(i + vec2f(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// ---- text ----------------------------------------------------------------

// The title, artist and album rows are 64 px tall in a 512 x 192 texture, each as wide as its aspect needs.
fn chromaText(p: vec2f, row: i32) -> f32 {
    let r = clamp(row, 0, 2);
    var aspect = frame.textAspect.x;
    if (r == 1) { aspect = frame.textAspect.y; }
    if (r == 2) { aspect = frame.textAspect.z; }
    if (aspect <= 0.0 || p.x < 0.0 || p.y < 0.0 || p.x > aspect || p.y > 1.0) { return 0.0; }
    let uv = vec2f(p.x * 64.0 / 512.0, (f32(r) + 1.0 - p.y) * 64.0 / 192.0);
    return textureSampleLevel(chromaTextTexture, chromaSampler, uv, 0.0).a;
}

// ---- manifest texts ------------------------------------------------------

// The manifest's text `slot`, stretched over `rect` (x, y bottom left, width, height in uv): premultiplied white.
fn chromaLabel(uv: vec2f, slot: i32, rect: vec4f) -> vec4f {
    let s = clamp(slot, 0, 7);
    let lr = frame.labelRects[s];
    if (lr.z <= 0.0 || rect.z <= 0.0 || rect.w <= 0.0) { return vec4f(0.0); }
    let t = (uv - rect.xy) / rect.zw;
    if (t.x < 0.0 || t.x > 1.0 || t.y < 0.0 || t.y > 1.0) { return vec4f(0.0); }
    let a = vec2f(lr.x + t.x * lr.z, lr.y + (1.0 - t.y) * lr.w);
    return textureSampleLevel(chromaLabelsTexture, chromaSampler, a, 0.0);
}

// The text's natural width and height in uv, at its manifest size.
fn chromaLabelSize(slot: i32) -> vec2f {
    return frame.labelSizes[clamp(slot, 0, 7)].xy;
}

// How many characters the text shows now.
fn chromaLabelChars(slot: i32) -> i32 {
    let s = clamp(slot, 0, 7);
    let v = frame.labelChars[s / 4];
    var n = v.w;
    switch s % 4 {
        case 0: { n = v.x; }
        case 1: { n = v.y; }
        case 2: { n = v.z; }
        default: {}
    }
    return i32(n);
}

// Where character i ends, 0..1 across the text's width, measured in its font.
fn chromaLabelCharX(slot: i32, i: i32) -> f32 {
    return textureLoad(chromaLabelMetaTexture, vec2i(clamp(i, 0, 255), clamp(slot, 0, 7)), 0).r;
}

// chromaLabel showing only the first `shown` characters, the next one fading in by the fraction: a typewriter.
fn chromaLabelTyped(uv: vec2f, slot: i32, rect: vec4f, shown: f32) -> vec4f {
    let full = chromaLabel(uv, slot, rect);
    let n = chromaLabelChars(slot);
    let whole = i32(floor(max(shown, 0.0)));
    if (whole >= n) { return full; }
    let fade = max(shown, 0.0) - floor(max(shown, 0.0));
    var cut = 0.0;
    if (whole > 0) { cut = chromaLabelCharX(slot, whole - 1); }
    let next = chromaLabelCharX(slot, whole);
    let x = (uv.x - rect.x) / max(rect.z, 1.0e-6);
    var keep = 0.0;
    if (x < cut) { keep = 1.0; } else if (x < next) { keep = fade; }
    return full * keep;
}

// ---- the player's elements (needs "layout" for real rects) ---------------------

//<player-ids>
const CHROMA_ELEMENT_COVER: i32 = 0;
const CHROMA_ELEMENT_TITLE: i32 = 1;
const CHROMA_ELEMENT_ARTIST: i32 = 2;
const CHROMA_ELEMENT_CONTEXT: i32 = 3;
const CHROMA_ELEMENT_CLOSE: i32 = 4;
const CHROMA_ELEMENT_MORE: i32 = 5;
const CHROMA_ELEMENT_PROGRESS: i32 = 6;
const CHROMA_ELEMENT_KNOB: i32 = 7;
const CHROMA_ELEMENT_ELAPSED: i32 = 8;
const CHROMA_ELEMENT_REMAINING: i32 = 9;
const CHROMA_ELEMENT_PLAY: i32 = 10;
const CHROMA_ELEMENT_PREVIOUS: i32 = 11;
const CHROMA_ELEMENT_NEXT: i32 = 12;
const CHROMA_ELEMENT_SHUFFLE: i32 = 13;
const CHROMA_ELEMENT_REPEAT: i32 = 14;
const CHROMA_ELEMENT_LIKE: i32 = 15;
const CHROMA_ELEMENT_LYRICS: i32 = 16;
const CHROMA_ELEMENT_QUEUE: i32 = 17;
const CHROMA_ELEMENT_DEVICES: i32 = 18;
const CHROMA_ELEMENT_SHARE: i32 = 19;
const CHROMA_ELEMENT_CONTROLS: i32 = 20;
const CHROMA_ELEMENT_LYRICS_CARD: i32 = 21;
//</player-ids>
const CHROMA_ELEMENTS: i32 = 32;

// 1 inside the screen's safe area, 0 under the system's bars (needs "device").
fn chromaSafeArea(uv: vec2f) -> f32 {
    let s = frame.safeArea;
    let inside = uv.y <= 1.0 - s.x && uv.x <= 1.0 - s.y && uv.y >= s.z && uv.x >= s.w;
    return select(0.0, 1.0, inside);
}

// The element's rect in uv: x, y of the bottom left corner, width, height.
fn chromaElement(id: i32) -> vec4f {
    return frame.elementRects[clamp(id, 0, 31)];
}

// visible, pressed, on, seconds since it was last pressed.
fn chromaElementState(id: i32) -> vec4f {
    return frame.elementStates[clamp(id, 0, 31)];
}

fn chromaRoundedRectDistance(uv: vec2f, rect: vec4f, radius: f32) -> f32 {
    let scale = frame.resolution * (2.0 / min(frame.resolution.x, frame.resolution.y));
    let half = rect.zw * 0.5 * scale;
    let r = min(radius, min(half.x, half.y));
    let q = abs((uv - (rect.xy + rect.zw * 0.5)) * scale) - (half - vec2f(r));
    return length(max(q, vec2f(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

// Signed distance to the element's box with corners rounded by `radius`, in chromaPoint's units; 10000 if missing.
fn chromaElementSdf(uv: vec2f, id: i32, radius: f32) -> f32 {
    let r = chromaElement(id);
    if (r.z <= 0.0 || r.w <= 0.0) { return 10000.0; }
    return chromaRoundedRectDistance(uv, r, radius);
}

fn chromaInside(uv: vec2f, id: i32) -> f32 {
    let r = chromaElement(id);
    let inside = uv.x >= r.x && uv.y >= r.y && uv.x <= r.x + r.z && uv.y <= r.y + r.w && r.z > 0.0 && r.w > 0.0;
    return select(0.0, 1.0, inside);
}

// uv in the element's rect, 0..1 from its bottom left.
fn chromaElementUv(uv: vec2f, id: i32) -> vec2f {
    let r = chromaElement(id);
    return (uv - r.xy) / vec2f(max(r.z, 1.0e-6), max(r.w, 1.0e-6));
}
