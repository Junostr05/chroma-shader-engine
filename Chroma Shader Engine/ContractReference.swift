import Foundation

/// A compact reference of the Chroma shader contract, for agents that write shaders here.
enum ContractReference {
    static let text = #"""
    # Chroma shader contract (version 1) — reference

    A shader is two files: `shader.wgsl` (WGSL) and `manifest.json`. It defines exactly
        fn chroma(uv: vec2f) -> vec4f
    called once per pixel. `uv` is the pixel centre in the drawn area, (0,0) bottom left, (1,1) top right. Return display
    (sRGB-encoded) colour; rgb is clamped to 0..1, alpha is ignored, NaN becomes 0. Everything else is ordinary WGSL:
    helper functions, struct, alias, const, `var<private>` (module-scope variables must be var<private>).

    ## Coordinates
    - `chromaPoint(uv) -> vec2f`: centred on `frame.focus` (where the cover sits), 1 = half the shorter side, y up, square units.
    - `chromaPixel() -> f32`: one pixel in chromaPoint units (anti-aliased edges).
    - `frame.focusRadius`: how far the cover reaches from the focus, in chromaPoint units.

    ## frame.<name> (read only)
    resolution vec2f px · focus vec2f uv · focusRadius f32 · time f32 s · deltaTime f32 (0..0.1) · frameIndex u32 ·
    motion f32 (a clock that runs 0.35..1.25x real time with loudness) · level, bass (<150 Hz), mid (150 Hz–2 kHz),
    treble (2–12 kHz) f32 0..1 · beat f32 (1 on a beat, fading ×e^-5t) · beatCount f32 · bpm f32 (0 while unknown, else 50..182) ·
    energy f32 (loudness over a few seconds) · brightness f32 (spectral centroid) · position f32 s into the track · duration ·
    progress 0..1 · playing 0..1 · sinceTrackChange s · trackSeed 0..1 (stable per track) ·
    color0 vec4f (cover's most vivid colour) · color1 (a second colour far round the wheel) · color2 (overall shade, dimmed) ·
    accent vec4f · key array<vec4f,3> (12 pitch classes, read with chromaKey(i)) · paramSlots (read params.<id>).

    ## Textures and helpers
    chromaSpectrum(x) 0..1 (x 0..1, 30 Hz–16 kHz log, 128 bands) · chromaWave(x) −1..1 (256 points) ·
    chromaCover(uv) vec4f (square cover; grey while none) · chromaPrevious(uv) vec4f (what this shader returned last frame;
    needs "previous"; 16-bit float) · chromaKey(i) · chromaParam(i) · chromaHash(p) 0..1 · chromaNoise(p) 0..1 ·
    CHROMA_PI, CHROMA_TAU · textureSampleLevel(chromaCoverTexture, chromaSampler, uv_flipped_y, 0.0) for your own sampling
    (textureSample and textureSampleBias are rejected; use textureSampleLevel with 0.0).

    ## manifest.json
    { "contract": 1, "name": "…" (1–40 chars), "description"?: "…", "fps"?: 30|60|120, "scale"?: 0.25–1 (default 0.6),
      "uses"?: [...], "libs"?: [...], "params"?: [...], "texts"?: [...], "needsLyrics"?: bool }
    Unknown fields are rejected. At most 16384 bytes counted as Postgres prints jsonb (layout does not count).

    ### uses (list only what is read; this app also turns on what the source reads)
    "previous" (chromaPrevious) · "state" (define fn chromaUpdate(slot: u32, old: vec4f) -> vec4f; read with chromaState(slot),
    16 vec4f slots; each slot runs on its own, so shared decisions must be computed identically by every slot from last frame's
    state) · "lyrics" (frame.lyricIndex/lyricCount/lyricLines/lyricWords, chromaLyric(p,row), chromaLyricWord, chromaLyricSung,
    chromaLyricWordAt, rows 0..3 = line before, current, next, after) · "text" (chromaText(p,row) title/artist/album rows,
    frame.textAspect) · "texts" + a "texts" list (chromaLabel(uv, labels.<id>, rect), chromaLabelSize, chromaLabelChars,
    chromaLabelTyped) · "layout" (chromaElement(id), chromaElementState(id), chromaElementSdf(uv,id,radius), chromaInside,
    chromaElementUv, CHROMA_ELEMENT_COVER/PLAY/PROGRESS/…) · "touch" (frame.touches, tap, touchCount, newTaps, tapElement …) ·
    "device" (frame.safeArea, isTablet, aspectRatio, pixelsPerPoint, landscape, chromaSafeArea(uv)) · "tilt" (frame.tilt) ·
    "smooth" (tiltSmooth, levelSmooth, bassSmooth) · "clip" · "params32" (32 param slots instead of 16).

    ### libs (WGSL libraries; each once, optionally pinned, e.g. "noise@1")
    hash: chromaHash11/21/22/33, chromaPcg, chromaHashUnit, chromaHashBits ·
    noise: chromaPerlin, chromaSimplex (−1..1), chromaNoise3, chromaFbm(p, octaves), chromaVoronoi, chromaGradient2 ·
    sdf: chromaSdCircle/Box/RoundBox/Segment/Ring/Triangle/Hexagon/Star, chromaRotate, chromaOpUnion/Subtract/Intersect/SmoothUnion/Outline,
    chromaFill(d, edge), chromaRectSdf(uv, rect, radius) ·
    color: chromaToLinear, chromaToSrgb, chromaOklab, chromaFromOklab, chromaMixOklab(a,b,t), chromaHsv, chromaRgbToHsv, chromaPalette, chromaLuminance ·
    ease: chromaEaseInQuad … chromaEaseOutBounce, chromaSmootherstep(low, high, x), chromaPulse(time, period, width) ·
    digits: chromaDigit(p, digit), chromaNumber(p, value, digits) (seven-segment signed distances), CHROMA_DIGIT_WIDTH/STROKE.

    ### params (become `params.<id>`; float/toggle/choice take 1 slot, color 3; 16 slots in all)
    { "id": "speed" (lowercase letter then letters/digits, ≤32), "label": "Speed", "type": "float", "min": 0, "max": 2, "default": 1, "step": 0.05 }
    { "id": "tint", "type": "color", "default": "#2f5bff" }  →  params.tint is vec3f, sRGB 0..1
    { "id": "mirror", "type": "toggle", "default": true }    →  params.mirror is f32 0 or 1 (use `> 0.5`)
    { "id": "shape", "type": "choice", "options": ["Ring","Star","Bars"], "default": "Ring" }  →  params.shape is i32 (use switch)
    Optional "group". A param id must not be a WGSL keyword. float: min < max, default inside.

    ## Rules
    - ≤128 KB of source. No @vertex/@fragment/@compute/@group/@binding/@builtin/@location/…, no override, no enable/requires.
    - Names starting `chroma`/`Chroma` + uppercase/digit/_ or `CHROMA_`, and `frame`, `params`, are reserved at module scope.
    - WGSL is strict: smoothstep needs low < high; max(v, 0.0) needs vec forms for vectors; loop variables are `var`.
    - Array indices and texture coordinates must stay in range.

    ## Performance
    The app lowers a shader's frame rate until its GPU time is under 40 % of the frame interval (6.7 ms at 60 fps), draws it
    once at 0.7 scale past 40 ms, and sets it aside when the GPU faults. A phone's GPU is often several times slower than this Mac's.
    Use get_status for GPU time and measure_cost_map to find the expensive part of the picture.

    ## Working here
    read_shader → edit_shader / write_shader → check the "check" line (compile errors come with file, line and column) →
    capture_preview to see it. Every change is saved as a version; revert_shader goes back (or to a given version).
    """#
}
