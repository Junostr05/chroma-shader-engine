
// ---- tab bar shaders (contract 1, "kind": "bar") --------------------------------

const CHROMA_BAR_CAPSULE: i32 = 0;
const CHROMA_BAR_COVER: i32 = 1;
const CHROMA_BAR_TITLE: i32 = 2;
const CHROMA_BAR_ARTIST: i32 = 3;
const CHROMA_BAR_PROGRESS: i32 = 4;
const CHROMA_BAR_PLAY: i32 = 5;
const CHROMA_BAR_PREVIOUS: i32 = 6;
const CHROMA_BAR_NEXT: i32 = 7;
const CHROMA_BAR_LIKE: i32 = 8;
const CHROMA_BAR_LYRICS: i32 = 9;
const CHROMA_BAR_QUEUE: i32 = 10;
const CHROMA_BAR_DEVICES: i32 = 11;
const CHROMA_BAR_SHUFFLE: i32 = 12;
const CHROMA_BAR_REPEAT: i32 = 13;
const CHROMA_BAR_INFO: i32 = 14;
const CHROMA_BAR_ISLAND: i32 = 16;
const CHROMA_BAR_ISLANDS: i32 = 6;
const CHROMA_BAR_TAB: i32 = 22;
const CHROMA_BAR_TABS: i32 = 6;
const CHROMA_BAR_LIT: i32 = 28;
const CHROMA_BAR_BUBBLE: i32 = 29;
const CHROMA_BAR_LENS: i32 = 30;
const CHROMA_BAR_LAYER_BEHIND: i32 = 0;
const CHROMA_BAR_LAYER_GLASS: i32 = 1;
const CHROMA_BAR_LAYER_FRONT: i32 = 2;

fn chromaBarPoint(uv: vec2f) -> vec2f {
    return uv * frame.barCanvas.xy;
}

fn chromaBarUv(p: vec2f) -> vec2f {
    return p / max(frame.barCanvas.xy, vec2f(1.0e-6));
}

// One drawn pixel in points.
fn chromaBarPixel() -> f32 {
    return 1.0 / max(frame.barCanvas.w, 1.0e-6);
}

fn chromaBarRect(id: i32) -> vec4f {
    return frame.elementRects[clamp(id, 0, 31)] * vec4f(frame.barCanvas.xy, frame.barCanvas.xy);
}

fn chromaBarRadius(id: i32) -> f32 {
    let k = clamp(id, 0, 31);
    let v = frame.barRadii[k / 4];
    switch k % 4 {
        case 0: { return v.x; }
        case 1: { return v.y; }
        case 2: { return v.z; }
        default: { return v.w; }
    }
}

// Signed distance in points to the element's rounded rect with its own radius; 10000 when missing.
fn chromaBarSdf(uv: vec2f, id: i32) -> f32 {
    let r = chromaBarRect(id);
    if (r.z <= 0.0 || r.w <= 0.0) { return 10000.0; }
    let half = r.zw * 0.5;
    let radius = min(chromaBarRadius(id), min(half.x, half.y));
    let q = abs(chromaBarPoint(uv) - (r.xy + half)) - (half - vec2f(radius));
    return length(max(q, vec2f(0.0))) + min(max(q.x, q.y), 0.0) - radius;
}

fn chromaBarCoverage(uv: vec2f, id: i32) -> f32 {
    return clamp(0.5 - chromaBarSdf(uv, id) / chromaBarPixel(), 0.0, 1.0);
}

// The element id of tab i (or island i), -1 past the ones shown.
fn chromaBarTab(i: i32) -> i32 {
    if (i < 0 || i >= min(i32(frame.barInfo.x), CHROMA_BAR_TABS)) { return -1; }
    return CHROMA_BAR_TAB + i;
}

fn chromaBarIsland(i: i32) -> i32 {
    if (i < 0 || i >= min(i32(frame.barInfo.y), CHROMA_BAR_ISLANDS)) { return -1; }
    return CHROMA_BAR_ISLAND + i;
}
