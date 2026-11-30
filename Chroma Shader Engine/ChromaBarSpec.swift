// Generated from docs/contract/tab-bar-shaders.md: the documentation as the user handed it over (Parts A, B and C).
import Foundation

nonisolated enum ChromaBarSpec {
    static let text = #"""
##The function

```
fn chroma(uv: vec2f) -> vec4f
```

Called once per pixel. `uv` is the pixel's centre in the unit square of the drawn area, (0, 0) bottom left, (1, 1) top right. Return display (sRGB-encoded) values, the way Shadertoy's are: `rgb` is clamped to 0..1, alpha is ignored, NaN becomes 0. The signature must be exactly this.
Everything else is ordinary WGSL: helper functions, `struct`, `alias`, `const`, `var<private>`.
##Coordinates
uv0..1 across the drawn area, y up. Not square: the area is usually portrait
chromaPoint(uv)vec2fcentred on `frame.focus` (where the cover sits), 1 = half the shorter side, y up, square units
chromaPixel()f32one pixel in `chromaPoint` units, for anti-aliased edges
frame.focusRadiushow far the cover reaches from the focus, in `chromaPoint` units
##Inputs: frame.<name>
frame.resolutionvec2f · pxsize of the drawn area in pixels
frame.focusvec2f · uvwhere the cover is (0.5, 0.5 when there is none)
frame.focusRadiusf32 · chromaPoint unitsthe cover's reach (0.7 when there is none)
frame.timef32 · sseconds drawn; runs across shader switches, stops while not drawing36.7
frame.deltaTimef32 · s, 0..0.1time since the previous frame
frame.frameIndexu32 · 0..frames since this shader loaded or the size changed; `previous` is 0 at frame 0
frame.motionf32 · sa clock that runs faster the louder the song (0.35 to 1.25 × real time)
frame.levelf32 · 0..1loudness0.59
frame.bassf32 · 0..1under 150 Hz0.72
frame.midf32 · 0..1150 Hz–2 kHz0.37
frame.treblef32 · 0..12–12 kHz0.35
frame.beatf32 · 0..11 on a detected beat, fading out (×e^−5t)1.00
frame.beatCountf32 · 0..beats so far72.0
frame.bpmf32 · 0 or about 50..182tempo; 0 while unknown118
frame.energyf32 · 0..1loudness over the last few seconds0.53
frame.brightnessf32 · 0..1where the sound's weight sits from low to high (spectral centroid)0.42
frame.positionf32 · sseconds into the track
frame.durationf32 · sthe track's length, 0 when unknown
frame.progressf32 · 0..1`position / duration`, 0 when unknown
frame.playingf32 · 0..11 playing, 0 paused, eased over ~0.3 s1.00
frame.sinceTrackChangef32 · ssince this track came on (or the visualizer opened)
frame.trackSeedf32 · 0..1stable per track, for per-song variation
frame.tiltvec2f · −1..1phone tilt from how it is held: x > 0 the right side went down, y > 0 the top went down (away). 0 unless `"tilt"` is in `uses`
frame.clipReadyf32 · 0..1the clip texture holds the animated artwork; eased ~0.4 s. 0 unless `"clip"` is in `uses`
frame.textReadyf32 · 0 or 1the text texture holds this track's rows. 0 unless `"text"` is in `uses`
frame.textAspectvec4f · 0..8width ÷ height of the title (x), artist (y) and album (z) rows; w is 0
frame.color0vec4f · sRGB 0..1the cover's most vivid colour (alpha 1)
frame.color1vec4f · sRGB 0..1a second colour, far round the colour wheel from it
frame.color2vec4f · sRGB 0..1the cover's overall shade, dimmed
frame.accentvec4f · sRGB 0..1the app's accent colour (it may follow now playing)
frame.keyarray<vec4f, 3> · 0..1strengths of the 12 pitch classes; read with `chromaKey`
frame.paramSlotsarray<vec4f, 4>the manifest's params; read as `params.<id>` or `chromaParam`
frame.lyricsReadyf32 · 0..1the lyrics rows and times hold this track's lines; eased ~0.4 s. 0 unless `"lyrics"` is in `uses`, for a track without timed lyrics, and while the host shows lyrics of its own over the shader
frame.lyricsTimingf32 · 0, 1, 22 every word timed by the lyrics' source, 1 only the lines timed and the words' times estimated from them, 0 while not ready
frame.lyricIndexf32 · −1..the current line's index in the track: the last line that has started, −1 before the first
frame.lyricCountf32 · 0..lines in the track
frame.lyricLinesarray<vec4f, 4>one per lyrics row (0 the line before the current one, 1 the current line, 2 the next, 3 the one after it): x start and y end in s on `position`'s clock, z the row's width over its height (0 for an empty row), w its word count (0..24)
frame.lyricWordsarray<vec4f, 96>row r's word i at `r * 24 + i` (read with `chromaLyricWord`): x and y where the word's glyphs start and end in the row's units, z and w when it is sung, in s on `position`'s clock
frame.safeAreavec4f · uv, 0..1the screen's safe-area insets over the drawn area: x top, y right, z bottom, w left (the status bar or Dynamic Island, the home indicator). Only with `"device"` in `uses`
frame.isTabletf32 · 0 or 11 on an iPad. Only with `"device"`
frame.aspectRatiof32the drawn area's width over its height: about 0.46 on an iPhone held upright, 0.69 to 0.75 on an iPad, above 1 in landscape. Only with `"device"`
frame.pixelsPerPointf32pixels drawn per screen point, the screen's scale times `scale` (an iPhone at scale 0.6: 1.8), for sizes in points. Only with `"device"`
frame.landscapef32 · 0 or 11 while the interface is landscape. Only with `"device"`
frame.touchesarray<vec4f, 4> · uvper finger slot: x, y in uv (may lie outside 0..1), phase (0 none, 1 down and still this frame, 2 moved this frame, 3 released), id (1, 2, … new per finger; 0 none). Only with `"touch"`
frame.touchTimesarray<vec4f, 4> · s, uv/sper slot: seconds since down, seconds since up (0 while down), velocity x, y in uv a second (kept from the release after it)
frame.tapvec4fthe last tap: x, y in uv, seconds since it (10000 before any), taps in its streak (1, 2 a double tap, …)
frame.touchCountf32 · 0..4fingers down now
frame.touchDownf32 · 0..1eased toward 1 over 0.12 s while any finger is down
frame.sinceTouchf32 · ssince a finger last went down, moved or went up; 10000 before any
frame.pinchf32the first two fingers' distance over theirs when the second went down; 1 with fewer
frame.tapCountf32taps
frame.downCountf32fingers down and fingers up since the shader loaded (counting up
frame.upCountf32never reset by a resize)
frame.newTapsf32the same events since the last frame drawn: above 0 on exactly one frame per event, so `if (frame.newTaps > 0.0)` in `chromaUpdate`handles each tap once
frame.newDownsf32the same events since the last frame drawn: above 0 on exactly one frame per event, so `if (frame.newTaps > 0.0)` in `chromaUpdate`handles each tap once
frame.newUpsf32the same events since the last frame drawn: above 0 on exactly one frame per event, so `if (frame.newTaps > 0.0)` in `chromaUpdate`handles each tap once
frame.tapElement**i32**the element (`CHROMA_ELEMENT_*`) the last tap went down on, and the one under the finger that went down last; −1 for empty space, and always −1 without `"layout"` too
frame.downElement**i32**the element (`CHROMA_ELEMENT_*`) the last tap went down on, and the one under the finger that went down last; −1 for empty space, and always −1 without `"layout"` too
frame.touchElements**vec4i**per finger slot: the element it went down on, −1 none (or an empty slot, or without `"layout"`)
frame.elementRectsarray<vec4f, 32> · uvthe player's elements by id (`CHROMA_ELEMENT_*`): x, y of the bottom left corner, width, height; zeros for one this player hasn't. Only with `"layout"`
frame.elementStatesarray<vec4f, 32>per element: visible 0..1, pressed 0..1 (eased), on 0..1, seconds since it was last pressed (10000 never)
frame.tiltSmoothvec2f · −1..1`tilt` eased over 0.35 s, for slow parallax. Only with `"smooth"` and `"tilt"`
frame.levelSmoothf32 · 0..1`level` and `bass` eased over 0.3 s both ways
frame.bassSmoothf32 · 0..1without the snap of the attack. Only with `"smooth"`
frame.labelRectsarray<vec4f, 8> · 0..1per manifest text: where it is in the labels texture (x, y, width, height, top left origin). Read with `chromaLabel`. Only with `"texts"`
frame.labelSizesarray<vec4f, 8> · uvper manifest text: width, height in uv at its manifest size, width over height, 1 once drawn (0 before)
frame.labelCharsarray<vec4f, 2>per manifest text (slot s at `[s / 4][s % 4]`): the characters it shows, "…" counting as one. Read with `chromaLabelChars`
frame.discReadyf32 · 0..1the disc textures hold this track's CD; eased ~0.4 s. Only with `"disc"`
frame.discRealf32 · 0 or 11 when the print is the album's own CD art, 0 when the app drew the disc from the cover
frame.logoReadyf32 · 0..1the logo texture holds the first artist's mark; eased ~0.4 s. Only with `"logo"`
frame.logoAspectf32 · 0..the mark's width over its height, 0 without one: `chromaLogo`'s box is this wide and 1 high
frame.logoRealf32 · 0 or 11 when the mark is the artist's logo, 0 when it is their name drawn as white text
frame.photoReadyf32 · 0..1the photo texture holds the first artist's photo; eased ~0.4 s. Only with `"photo"`
frame.beatPhasef32 · 0..1where the song is in its beat: 0 on the beat, rising to 1 just before the next; 0 while unknown. Only with `"phase"`0.14
frame.beatConfidencef32 · 0..1how firmly `beatPhase` holds the song's beat: near 1 on a steady beat, low on loose or beatless music, 0 while `bpm` is 01.00
Colours ease over ~0.6 s when the cover changes.
##Textures and helpers
chromaSpectrum(x: f32)f320..1 spectrum at x 0..1 (30 Hz → 16 kHz, log scale), linear between its 128 bands
chromaWave(x: f32)f32−1..1 oscilloscope at x 0..1 (256 points, ~11 ms, held still on a steady note)
chromaCover(uv)vec4fthe cover (square, 256 px) at uv, y up; grey (40, 40, 46) while there is none
chromaCoverBlur(uv, blur: f32)vec4fthe cover blurred: `blur` 0 is `chromaCover`, 1 the whole cover as one colour. With `"mips"`
chromaClip(uv)vec4fthe animated artwork's current frame stretched over uv; black until `clipReady`
chromaArtwork(uv)vec4fthe square artwork: the cover, crossing to the clip's centre square as `clipReady` rises
chromaText(p: vec2f, row: i32)f320..1 coverage of a text row (0 title, 1 artist, 2 album) at `p` in the row's own box: x from 0 to `frame.textAspect[row]`, y from 0 (row bottom) to 1 (row top). 0 outside. Text is white-on-nothing; colour it yourself
chromaLyric(p: vec2f, row: i32)f320..1 coverage of a lyrics row (0 the line before, 1 the current line, 2 the next, 3 the one after) at `p`in the row's own box: x from 0 to `frame.lyricLines[row].z`, y from 0 (row bottom) to 1 (row top). 0 outside. White-on-nothing like `chromaText`
chromaLyricWord(row: i32, i: i32)vec4fword i (0..23) of a lyrics row: x from, x to (row units), start, end (s)
chromaLyricSung(row: i32, i: i32)f320..1 how much of word i of a row has been sung, by `position`
chromaLyricWordAt(row: i32, x: f32)i32the word of a row under x (row units), the space after a word counting as its; −1 off the words
CHROMA_LYRIC_WORDS24, the words a row holds
chromaPrevious(uv)vec4fwhat this shader returned at uv last frame, for trails and feedback; 0 at frame 0 and without `"previous"`
chromaKey(i: i32)f32pitch class i (0 C, 1 C♯ … 11 B), wrapping (`chromaKey(r + 7)` is the fifth)
chromaParam(i: i32)f32param slot i (0..15, clamped; 0..31 with `"params32"`)
chromaSafeArea(uv)f321 inside the screen's safe area, 0 under the system's bars (`frame.safeArea`). Only with `"device"`
chromaElement(id: i32)vec4felement id's rect in uv (x, y bottom left, width, height). With `"layout"`
chromaElementState(id: i32)vec4felement id's visible, pressed, on, seconds since pressed. With `"layout"`
chromaElementSdf(uv, id: i32, radius: f32)f32signed distance from uv to element id's box with corners rounded by radius, both in `chromaPoint`units (square), negative inside; 10000 for a missing element. With `"layout"`
chromaInside(uv, id: i32)f321 inside element id's rect, else 0. With `"layout"`
chromaElementUv(uv, id: i32)vec2fuv in element id's rect, 0..1 from its bottom left. With `"layout"`
CHROMA_ELEMENT_*element ids (table below), 32
CHROMA_ELEMENTSelement ids (table below), 32
chromaState(slot: u32)vec4fthe shader's memory, slot 0..15 (`CHROMA_STATE_SLOTS`). With `"state"`
chromaLabel(uv, slot: i32, rect: vec4f)vec4fthe manifest's text `slot` (or `labels.<id>`) stretched over rect (x, y bottom left, width, height in uv): premultiplied white, 0 outside. With `"texts"`
chromaLabelSize(slot: i32)vec2fthat text's width and height in uv at its manifest size. With `"texts"`
chromaDisc(uv)vec4fthe album's CD from above, uv over the disc's square: its print, premultiplied; 0 outside the disc, in its hole and outside the square. With `"disc"`
chromaDiscMaterial(uv)vec3fwhat the disc is made of there: x bare metal, y roughness, z clear plastic, each 0..1; 0 outside the disc. With `"disc"`
chromaLogo(p: vec2f)vec4fthe artist's logo (or name) at `p` in the mark's own box: x from 0 to `frame.logoAspect`, y from 0 (bottom) to 1 (top). Premultiplied; 0 outside. With `"logo"`
chromaLogoFit(uv, rect: vec4f)vec4fthe mark as large as fits in rect (x, y bottom left, width, height in uv), centred, never stretched. With `"logo"`
chromaPhoto(uv)vec4fthe artist's photo (square, 512 px) at uv, y up; grey (40, 40, 46) while there is none. With `"photo"`
chromaPhotoBlur(uv, blur: f32)vec4fthe photo blurred, as `chromaCoverBlur` blurs the cover. With `"photo"`
chromaHash(p: vec2f)f320..1 hash
chromaNoise(p: vec2f)f320..1 smooth value noise
CHROMA_PIπ, 2π
CHROMA_TAUπ, 2π
The textures and the sampler are globals too, for sampling yourself: `chromaCoverTexture`, `chromaClipTexture`, `chromaTextTexture`, `chromaSoundTexture`, `chromaPreviousTexture`, `chromaLyricsTexture` and, with their uses, `chromaDiscTexture`, `chromaDiscMaterialTexture`, `chromaLogoTexture`, `chromaPhotoTexture` (all `texture_2d<f32>`, top row first, so flip y: `vec2f(uv.x, 1.0 - uv.y)`) and `chromaSampler` (linear, clamp to edge, linear between mip levels). Only the cover with `"mips"` and the photo have mipmaps; every other texture has one level, whatever level is asked for: use `textureSampleLevel(t, chromaSampler, coord, 0.0)` or `textureLoad`. `textureDimensions(chromaClipTexture)` gives the clip's size (it is often not square).
##Lyrics
With `"lyrics"` in `uses` a shader gets the current line of the song's lyrics, the line before it and the two after it, each as a row of text and the times its words are sung. When a line starts, every row moves up by one on the same frame (the current line becomes row 0, the next row 1, and so on), so a shader that eases rows from where they were to where they are, by `position - lyricLines[1].x`, animates the change. Between lines (an instrumental break) the current line stays the last one started and `position` is past its end. The words' times are on `position`'s clock, which is the lyrics view's, so a word lights on the shader as it does in the app. A word of several timed syllables is one word, from its first syllable's start to its last one's end. Words can be laid out by the shader itself (one at a time, stacked, on a path): `chromaLyric(vec2f(word.x + local.x, local.y), row)` draws word `word` anywhere.
Everything lyrics (the `lyric…` fields, `chromaLyricsTexture` and the helpers) exists only in the module of a shader with `"lyrics"` in `uses`; using one without it is an error that says so. A shader without it is the same module apps from before lyrics compile, so they keep running it; a lyrics shader is only offered to apps that say they support it (B10).
The player keeps its title and controls below the cover: draw lyrics inside the cover's square (`focus`, `focusRadius`), or let the shader stand in for the cover.
An iPhone turned sideways shows the player too, with the cover beside its controls (Side by side) or over a strip along the bottom (Cinema). The controls can hide, and the cover then moves to the middle, fills the screen or goes; `focus` and `focusRadius` follow the cover over about 0.55 s, and with no cover they are (0.5, 0.5) and 0.7.
##Params
Each manifest param becomes a field of the global `params`:

```
"params": [
  { "id": "speed", "label": "Speed", "type": "float", "min": 0, "max": 2, "default": 1, "step": 0.05 },
  { "id": "tint", "label": "Tint", "type": "color", "default": "#2f5bff" },
  { "id": "mirror", "label": "Mirror", "type": "toggle", "default": true }
]
```


```
let t = frame.time * params.speed;     // f32
let c = params.tint;                   // vec3f, sRGB 0..1
if (params.mirror > 0.5) { ... }       // toggle: 0 or 1
```

A `choice` picks one of a list; the shader gets the option's index as an **i32**, 0 for the first:

```
{ "id": "phosphor", "label": "Phosphor", "type": "choice", "options": ["Green", "Amber", "White"], "default": "Amber" }
```


```
switch params.phosphor {
    case 1: { tint = vec3f(1.0, 0.7, 0.2); }
    case 2: { tint = vec3f(0.9); }
    default: { tint = vec3f(0.2, 1.0, 0.4); }
}
```

The app shows it as a menu of the options, the editor as buttons or a list. `default` is an index or an option's label (stored as the index). A shader with a choice param runs only on apps that know choices: the stored manifest lists `"choice"` in `uses` by itself (B10), so don't write it.
`float`, `toggle` and `choice` take one slot, `color` three, 16 in all, in manifest order. `chromaParam(i)`reads slot i directly. With `"params32"` in `uses` there are 32 slots; such a shader runs only on apps that know `params32` (B10), so list it only when 16 aren't enough.
A param may name a `group`: the editor and the app list params under their group's heading, in the order the groups first appear, after the params without one. Groups change nothing in the shader.

```
{ "id": "haze", "label": "Haze", "type": "float", "min": 0, "max": 1, "default": 0.3, "group": "Background" }
```

##Touch
A shader listing `"touch"` needs the latest Chroma: older apps don't list it.
With `"touch"` in `uses` a shader sees the fingers on the player: up to four at once in `touches` and `touchTimes`, the last tap in `tap`, and `touchCount`, `touchDown`, `sinceTouch`, `pinch`. Touches are watched, never taken: a tap on a button still presses the button, so a shader can light up where it was pressed. Positions are in the drawn area's uv and may lie outside 0..1 (a finger below the drawn area). A finger keeps its slot from down to up; after it lifts the slot stays with phase 3 for 1 s (its `touchTimes.y` counting), then empties. A tap is a touch that lifted within 0.3 s and 10 points of where it went down; taps within 0.35 s and 30 points of the one before count up `tap.w`.
To act on a tap or a press exactly once, use the counters: `newTaps`, `newDowns` and `newUps` are above 0 on the one frame that follows the event (the state pass and the main pass of that frame both see it), and `tapCount`, `downCount`, `upCount` count them all since the shader loaded. With `"layout"` too, `tapElement`, `downElement` and `touchElements[i]` say which element a finger went down on (the smallest one under it, so play rather than the controls' box), −1 for empty space: a tap on play can pause the music and leave your bubbles alone.

```
// Slot 0: x counts taps on empty space, y the time of the last one.
fn chromaUpdate(slot: u32, old: vec4f) -> vec4f {
    if (slot == 0u && frame.newTaps > 0.0 && frame.tapElement < 0) { return vec4f(old.x + 1.0, frame.time, 0.0, 0.0); }
    return old;
}
```


```
// A ring spreading from each tap.
fn chroma(uv: vec2f) -> vec4f {
    let aspect = vec2f(frame.resolution.x / frame.resolution.y, 1.0);
    let r = length((uv - frame.tap.xy) * aspect);
    let ring = exp(-abs(r - frame.tap.z * 0.8) * 80.0) * exp(-frame.tap.z * 2.0);
    return vec4f(frame.color2.rgb * 0.3 + frame.color0.rgb * ring, 1.0);
}
```

##Layout
A shader listing `"layout"` needs the latest Chroma: older apps don't list it.
With `"layout"` in `uses` a shader knows where the player put its elements, in the drawn area's uv: a glow behind the play button, a halo round the cover, the scrubber drawn by the shader itself. Each element has a rect and a state; one this player doesn't have (or hides) has a zero rect and visible 0. An iPhone turned sideways has no queue button and can hide all its controls (everything but the cover and the lyrics card); Cinema has no shuffle, repeat or like.
CHROMA_ELEMENT_COVERthe cover's square (where it would be: a shader draws it); on: 1 while the cover is shown large (playing)
CHROMA_ELEMENT_TITLEthe title; on: 0
CHROMA_ELEMENT_ARTISTthe artist; on: 0
CHROMA_ELEMENT_CONTEXTthe header saying what it plays from; on: 0
CHROMA_ELEMENT_CLOSEthe close (collapse) button; on: 0
CHROMA_ELEMENT_MOREthe more (⋯) button; on: 0
CHROMA_ELEMENT_PROGRESSthe progress track; on: the progress shown 0..1, following a drag
CHROMA_ELEMENT_KNOBthe progress knob; on: 1 while dragged
CHROMA_ELEMENT_ELAPSEDthe elapsed time label; on: 0
CHROMA_ELEMENT_REMAININGthe remaining time label; on: 0
CHROMA_ELEMENT_PLAYplay / pause; on: 1 while playing
CHROMA_ELEMENT_PREVIOUSprevious; on: 0
CHROMA_ELEMENT_NEXTnext; on: 0
CHROMA_ELEMENT_SHUFFLEshuffle; on: 1 on (smart shuffle too)
CHROMA_ELEMENT_REPEATrepeat; on: 0.5 repeating the list, 1 repeating the track
CHROMA_ELEMENT_LIKElike / add; on: 1 when saved
CHROMA_ELEMENT_LYRICSthe lyrics button; on: 1 while lyrics are shown
CHROMA_ELEMENT_QUEUEthe queue button; on: 0
CHROMA_ELEMENT_DEVICESthe devices (Connect) button; on: 1 while playing on another device
CHROMA_ELEMENT_SHAREshare; on: 0
CHROMA_ELEMENT_CONTROLSthe box round previous, play / pause and next (and shuffle, repeat on their row); on: 0
CHROMA_ELEMENT_LYRICS_CARDthe lyrics card under the controls, as scrolled; on: 0
ids 22–31free for later elements, zeros until then
**The cover's rect follows play and pause.** While paused the app shows the cover shrunk to 0.84 of its size (0.92 with Reduce Motion) about its centre, and `elementRects[CHROMA_ELEMENT_COVER]` is that smaller square; while playing it is the full one. The rect is the cover's target, not its animation: it changes in one frame when playback starts or pauses, while the cover on screen springs between the two over about 0.55 s (with a little overshoot). `on`follows the same switch, eased. `focus` and `focusRadius` come from the cover's band, not the cover, so they don't change on pause. For a size that doesn't jump, use the playing size: the paused rect grown by 1 / 0.84 about its centre when `on` is 0, or keep the largest side seen in a state slot (`max(old.x, rect.z)`), which a pause never lowers.
`chromaElementSdf(uv, id, radius)` is the element's rounded box as a distance; the `sdf` library's `chromaRectSdf(uv, rect, radius)` does the same for any rect in uv (a label's, part of an element, your own).
`elementStates[id]`: x visible 0..1 (the element's alpha on screen; 0 hidden), y pressed 0..1 (eased up over 0.05 s while a finger is on it, down over 0.25 s), z on (table, eased over 0.15 s but the progress), w seconds since it was last pressed (10000 never).

```
// A soft glow round the play button, brighter while pressed.
fn chroma(uv: vec2f) -> vec4f {
    let d = chromaElementSdf(uv, CHROMA_ELEMENT_PLAY, 0.1);
    let s = chromaElementState(CHROMA_ELEMENT_PLAY);
    let glow = exp(-max(d, 0.0) * 10.0) * s.x * (0.5 + 0.5 * s.y);
    return vec4f(frame.color2.rgb * 0.3 + frame.accent.rgb * glow, 1.0);
}
```

##State
A shader listing `"state"` needs the latest Chroma: older apps don't list it.
With `"state"` in `uses` a shader keeps 16 `vec4f` of memory from frame to frame, instead of keeping values in pixels of the previous frame. It defines

```
fn chromaUpdate(slot: u32, old: vec4f) -> vec4f
```

which the app runs once a frame for each slot 0..15 before drawing: `old` is the slot's value from the last frame (zeros when the shader loads), the return value is its new one. `chroma` reads the new values with `chromaState(slot)`; inside `chromaUpdate`, `chromaState` reads last frame's values of any slot. Everything in `frame` and `params` is there as in `chroma`. Values are 32-bit floats; NaN and infinity become 0.
**Each slot's `chromaUpdate` runs on its own**, in parallel with the others: slot 3 can't see what slot 2 decides this frame, only what every slot held last frame. A decision several slots share (which slot a new bubble takes, whether a tap hit something) must therefore be worked out by each of them from the same inputs, last frame's state and this frame's `frame`, with the same code, so they all reach the same answer. Put it in a function every slot calls:

```
// The slot a new tap takes this frame: the first empty one of 0..7 (w 0), else the oldest; -1 without a new tap.
fn spawnSlot() -> i32 {
    if (frame.newTaps <= 0.0) { return -1; }
    var best = 0;
    for (var i = 0; i < 8; i++) {
        let s = chromaState(u32(i));
        if (s.w == 0.0) { return i; }
        if (s.z < chromaState(u32(best)).z) { best = i; }
    }
    return best;
}

fn chromaUpdate(slot: u32, old: vec4f) -> vec4f {
    if (i32(slot) == spawnSlot()) { return vec4f(frame.tap.xy, frame.time, 1.0); }  // x, y, born, alive
    return old;
}
```

A decision that needs this frame's result of another slot takes a frame: slot 0 writes it, the others read it with `chromaState(0u)` next frame.
**The state pass doesn't see the main pass's `var<private>` values.** It runs before the main pass, as its own draw: a module-scope `var<private>` that `chroma` (or a function it calls) sets is back at its initial value (zero) inside `chromaUpdate`, with no error. Touch maths that sets, say, `var<private> aspect` in `chroma` and uses it in `chromaUpdate` then quietly works with 0. Work such values out in a function both call; `params` is the exception, read in each pass before your code runs.

```
// Wrong: `scale` is 0.0 in chromaUpdate.
var<private> scale: vec2f;
fn chroma(uv: vec2f) -> vec4f { scale = vec2f(frame.resolution.x / frame.resolution.y, 1.0); ... }

// Right: each pass computes it.
fn aspectScale() -> vec2f { return vec2f(frame.resolution.x / frame.resolution.y, 1.0); }
fn chromaUpdate(slot: u32, old: vec4f) -> vec4f {
    let d = length((frame.tap.xy - old.xy) * aspectScale());
    ...
}
```


```
// Slot 0: an angle that speeds up with the bass and never jumps. Slot 1: beats counted.
fn chromaUpdate(slot: u32, old: vec4f) -> vec4f {
    if (slot == 0u) { return vec4f(old.x + frame.deltaTime * (0.3 + 3.0 * frame.bass), 0.0, 0.0, 0.0); }
    if (slot == 1u && frame.beat > 0.99) { return old + vec4f(1.0, 0.0, 0.0, 0.0); }
    return old;
}

fn chroma(uv: vec2f) -> vec4f {
    let p = chromaPoint(uv);
    let arms = abs(sin(atan2(p.y, p.x) * 3.0 + chromaState(0u).x));
    return vec4f(mix(frame.color2.rgb, frame.color0.rgb, arms * exp(-length(p))), 1.0);
}
```

##Smooth
A shader listing `"smooth"` needs the latest Chroma: older apps don't list it.
With `"smooth"`: `tiltSmooth` (needs `"tilt"` too), `levelSmooth` and `bassSmooth`, eased versions for things that should drift rather than jump.
##Texts
A shader listing `"texts"` needs the latest Chroma: older apps don't list it.
With `"texts"` in `uses` and a `texts` list in the manifest, the app draws up to 8 lines of text for the shader, in a font and weight of its choosing, and keeps them up to date: a template of literal text and placeholders.

```
"uses": ["texts"],
"texts": [
  { "id": "title", "template": "{title}", "font": "Fraunces", "size": 34, "weight": "bold", "maxWidth": 320 },
  { "id": "clock", "template": "> {elapsed} / {duration}", "font": "system-mono", "size": 14 }
]
```

idrequiredas a param's id; `labels.<id>` is its slot in WGSL
templaterequired1–200 characters, one line, no control characters or bidi overrides and isolates (U+202A–202E, U+2066–2069). Placeholders below; `{{` and `}}`for braces
fontoptional`system` (default), `system-rounded`, `system-serif`, `system-mono`, or a family of the Workshop's font pack (`Geist`, `Fraunces`, `JetBrains Mono`, …, the same list lyrics shaders pick from). Always 1–64 letters, digits, spaces and `. _ & + -`, starting with a letter or digit
sizeoptionalpoints, 6–160 (17)
weightoptional100–900 or `ultralight`, `thin`, `light`, `regular`(default), `medium`, `semibold`, `bold`, `heavy`, `black`
maxWidthoptionalpoints, 10–2000: longer text is cut with "…"
{title}the track's (artists joined with ", ")
{artist}the track's (artists joined with ", ")
{album}the track's (artists joined with ", ")
{context}what it plays from (the player's header)
{elapsed}`m:ss` (`h:mm:ss` from an hour); remaining with a leading "-"
{remaining}`m:ss` (`h:mm:ss` from an hour); remaining with a leading "-"
{duration}`m:ss` (`h:mm:ss` from an hour); remaining with a leading "-"
{progress}0–100, whole percent
{bpm}the tempo rounded, empty while unknown
{key}the strongest pitch class now, as `C`, `C♯` … `B`
{lyricLine}the current and the next lyrics line, empty without timed lyrics
{nextLyricLine}the current and the next lyrics line, empty without timed lyrics
{time}the phone's clock and date in its own format
{date}the phone's clock and date in its own format
Draw one with `chromaLabel(uv, labels.<id>, rect)`, which stretches it over rect; `chromaLabelSize(slot)` is its natural size in uv. Text is white with its coverage, premultiplied: colour it by multiplying.
`chromaLabelChars(slot)` is how many characters it shows now (an accented letter or an emoji is one, the "…" of a cut text too), and `chromaLabelCharX(slot, i)` where character i ends, 0..1 across the text's width, measured in its font, so effects that go character by character fit proportional type. `chromaLabelTyped(uv, slot, rect, shown)` is `chromaLabel` showing only the first `shown` characters, the next one fading in by the fraction: a typewriter.

```
let size = chromaLabelSize(labels.title);
let typed = chromaLabelTyped(uv, labels.title, vec4f(0.1, 0.5, size), frame.sinceTrackChange * 20.0);
```

The name `labels` is the contract's in a shader with texts: don't declare your own.

```
fn chroma(uv: vec2f) -> vec4f {
    let size = chromaLabelSize(labels.title);
    let text = chromaLabel(uv, labels.title, vec4f(0.5 - 0.5 * size.x, 0.2, size));
    return vec4f(mix(frame.color2.rgb * 0.3, frame.color0.rgb, text.a), 1.0);
}
```

##Libraries
Libraries need no new app: a shader with `libs` runs wherever shaders run.
A manifest's `libs` puts the contract's WGSL libraries before the shader, so it doesn't carry its own copies. They are compiled with the shader, cost nothing when unused, don't count toward the size limit, and work on every app that runs shaders. A name is stored pinned to its version (`"noise"`becomes `"noise@1"`); a later version of a library is a new name, so a published shader always assembles to what it was tested with.
hash`chromaHash11(f32)`, `chromaHash21(vec2f) -> f32`, `chromaHash22(vec2f) -> vec2f`, `chromaHash33(vec3f) -> vec3f`, 0..1 from the input's exact value: fractional seeds work, equal inputs give equal outputs, inputs a hair apart unrelated ones; for one value per cell floor first, `chromaHash21(floor(uv * 8.0))`. `chromaPcg(u32) -> u32` mixes a u32, `chromaHashUnit(u32) -> f32` is 0..1 from one (a counter, an id), `chromaHashBits(f32) -> u32` a float's bits with −0 as 0
noise`chromaPerlin(vec2f)`, `chromaSimplex(vec2f)` −1..1, `chromaNoise3(vec3f)` −1..1, `chromaFbm(p, octaves)` −1..1, `chromaVoronoi(vec2f) -> vec4f` (nearest distance, second distance, the cell's hash), `chromaGradient2(cell) -> vec2f` (the unit gradient Perlin and simplex use at a whole-number lattice cell)
hash`chromaPerlin(vec2f)`, `chromaSimplex(vec2f)` −1..1, `chromaNoise3(vec3f)` −1..1, `chromaFbm(p, octaves)` −1..1, `chromaVoronoi(vec2f) -> vec4f` (nearest distance, second distance, the cell's hash), `chromaGradient2(cell) -> vec2f` (the unit gradient Perlin and simplex use at a whole-number lattice cell)
sdf`chromaSdCircle`, `chromaSdBox`, `chromaSdRoundBox`, `chromaSdSegment`, `chromaSdRing`, `chromaSdTriangle`, `chromaSdHexagon`, `chromaSdStar`, `chromaRotate`, `chromaOpUnion`, `chromaOpSubtract`, `chromaOpIntersect`, `chromaOpSmoothUnion`, `chromaOpOutline`, `chromaFill(d, edge)`; `chromaRectSdf(uv, rect, radius)`: a rect given in uv (x, y bottom left, width, height) as a rounded box, in chromaPoint's units so it is round on any screen
color`chromaToLinear`, `chromaToSrgb`, `chromaOklab`, `chromaFromOklab`, `chromaMixOklab(a, b, t)`, `chromaHsv`, `chromaRgbToHsv`, `chromaPalette(t, a, b, c, d)`, `chromaLuminance`
ease`chromaEaseInQuad`, `…OutQuad`, `…InOutQuad`, `…InCubic`, `…OutCubic`, `…InOutCubic`, `…InOutSine`, `…OutExpo`, `…OutBack`, `…OutElastic`, `…OutBounce`, `chromaSmootherstep(low, high, x)`, `chromaPulse(time, period, width)`
digits`chromaDigit(p, digit) -> f32`, `chromaNumber(p, value, digits) -> f32`: seven-segment digits as a signed distance, both in units of the cell's height (a cell `CHROMA_DIGIT_WIDTH` = 0.6 wide, 1 tall, so strokes are as thick across as up; `digit` 10 a minus, 11 a point; `chromaNumber` spans x 0..digits × 0.6). The stroke is `CHROMA_DIGIT_STROKE` (0.085 of the height, a regular text weight); `chromaDigitStroke(p, digit, stroke)` and `chromaNumberStroke(p, value, digits, stroke)` take another (0.14 bold). Fill with `clamp(0.5 - d * cellPixels, 0.0, 1.0)`. Beside a label, a cell 0.64 × `chromaLabelSize(slot).y` tall matches its digits

```
// manifest: "libs": ["noise", "color"]
fn chroma(uv: vec2f) -> vec4f {
    let n = chromaFbm(chromaPoint(uv) * 2.0 + frame.time * 0.1, 5);
    return vec4f(chromaMixOklab(frame.color2.rgb, frame.color0.rgb, 0.5 + 0.5 * n), 1.0);
}
```

##Device
With `"device"` in `uses` a shader learns what it is drawn on (`safeArea`, `isTablet`, `aspectRatio`, `pixelsPerPoint`, `landscape`), so a layout can change for an iPad or landscape without guessing from `resolution`. The web editor's preview can be switched to an iPhone or an iPad, upright or in landscape, and fills them in for that device. On an iPhone in landscape it also has the player's Layout (Side by side or Cinema) and a Controls hidden switch, with where the cover goes then (Centred, Fill screen, No artwork). With the controls hidden every element but the cover has a zero rect and visible 0. A shader with `"device"` runs only on apps that know it (B10).
##Disc
A shader listing `"disc"` needs the latest Chroma: older apps don't list it.
With `"disc"` in `uses` a shader gets the playing album's CD seen from above, as two square textures that lie over each other: its print (`chromaDisc`) and what the print is made of (`chromaDiscMaterial`). It can spin the disc, light its metal and let the background show through its plastic. There is always a disc once the cover is in: the album's own CD art when chroma.pw has it (`discReal` 1), otherwise one the app draws from the cover (`discReal` 0), so a shader needs no path of its own for an album without art. `discReady` eases to 1 when the playing track's disc is in.
Both are read with uv over the disc's square: (0.5, 0.5) is the middle of the hole and the disc reaches the square's edges. The print is premultiplied: nothing outside the disc and in the hole, about half there where the plastic is clear (the hub, the rim), so `background * (1.0 - print.a) + print.rgb` puts it on anything. The material says how much of a pixel is bare metal (x), how rough its surface is (y: 0 a mirror, 1 matt) and how much is clear plastic (z); what is left inside the disc, `1.0 - x - z`, is printed ink. Light the metal and the plastic, leave the ink as it is.

```
// The CD spinning where the cover sits, a sheen sweeping over its bare metal.
fn chroma(uv: vec2f) -> vec4f {
    let p = chromaPoint(uv) / frame.focusRadius;                  // the disc's radius is 1
    let turn = frame.time * 0.5;
    let q = vec2f(p.x * cos(turn) - p.y * sin(turn), p.x * sin(turn) + p.y * cos(turn)) * 0.5 + 0.5;
    let print = chromaDisc(q);
    let made = chromaDiscMaterial(q);
    let back = frame.color2.rgb * 0.4;
    let sheen = pow(abs(cos(atan2(p.y, p.x) - 0.6)), mix(48.0, 4.0, made.y)) * made.x;
    return vec4f(mix(back, back * (1.0 - print.a) + print.rgb + sheen * 0.6, frame.discReady), 1.0);
}
```

##Logo
A shader listing `"logo"` needs the latest Chroma: older apps don't list it.
With `"logo"` in `uses` a shader gets the logo of the track's first artist. An artist without a logo gets their name drawn there as white text instead, so there is always a mark and the shader has one path; `logoReal` says which it is (1 a logo, 0 the name). `logoReady` eases to 1 when the playing track's mark is in.
A logo has no size of its own and must not be stretched, so it is read the way a text row is, in its own box: `chromaLogo(p)` with `p.x` from 0 to `frame.logoAspect` and `p.y` from 0 to 1. The box is in square units, so it can be scaled, turned or bent in `chromaPoint`'s space without the screen's shape squeezing it. `chromaLogoFit(uv, rect)` is the usual case done for you: the mark as large as fits a rect given in uv, centred in it (with `"layout"`, `chromaLogoFit(uv, chromaElement(CHROMA_ELEMENT_ARTIST))` puts it where the artist's name is).
The result is premultiplied, like a label's. The name is white, and so are most one-colour logos: multiply to colour them. A logo with colours or a backdrop of its own comes as it is, so tint only what is safe to:

```
fn chroma(uv: vec2f) -> vec4f {
    let mark = chromaLogoFit(uv, vec4f(0.1, 0.72, 0.8, 0.18)) * frame.logoReady;
    let tint = mix(frame.color0.rgb, vec3f(1.0), frame.logoReal);        // the name in the cover's colour
    return vec4f(frame.color2.rgb * 0.3 * (1.0 - mark.a) + mark.rgb * tint, 1.0);
}
```

##Photo
A shader listing `"photo"` needs the latest Chroma: older apps don't list it.
With `"photo"` in `uses` a shader gets a photo of the track's first artist: square, read with `chromaPhoto(uv)` like the cover, and with mipmaps, so `chromaPhotoBlur(uv, blur)` gives it out of focus (Mips below says how `blur` runs). `photoReady` eases to 1 when the playing artist's photo is in. Not every artist has one, and it can take a moment to come: until then the texture is the cover's grey, so cross from the cover, `mix(chromaCover(uv), chromaPhoto(uv), frame.photoReady)`.
##Mips
A shader listing `"mips"` needs the latest Chroma: older apps don't list it.
With `"mips"` in `uses` the cover texture has mipmaps and `chromaCoverBlur(uv, blur)` reads them: `blur` 0 is the sharp cover, 1 the whole cover as one colour, and every eighth between halves the detail left (the photo, a size larger, does so every ninth). It costs one texture read whatever the blur, where a blur of your own costs one per tap. At a strong blur the cover's few remaining pixels show as soft squares; a few reads at small offsets round the point smooth them.
For a level of your own, `textureSampleLevel(chromaCoverTexture, chromaSampler, vec2f(uv.x, 1.0 - uv.y), level)`: level 0 is the cover's 256 px, 8 its last, and the sampler mixes the two levels a fraction lies between. Without `"mips"` the cover has the one level, and every level reads it.
##Beat phase
A shader listing `"phase"` needs the latest Chroma: older apps don't list it.
With `"phase"` in `uses` a shader gets the song's beat as a clock: `beatPhase` is 0 on the beat and rises to 1 just before the next one. Where `beat` flashes once a beat has been heard, `beatPhase` knows when the next one comes, so motion can arrive on the beat instead of setting off at it: `exp(-6.0 * frame.beatPhase)` is a pulse, `sin(CHROMA_TAU * frame.beatPhase)` a swing, `frame.beatPhase * frame.beatPhase` a wind-up.
It is found by listening to the song, as `bpm` is, a few seconds after a track starts, and it counts the beat `bpm` reports (which can be half or double the one you would tap). `beatConfidence` says how firmly it holds: near 1 on a steady beat, low on loose or beatless music, 0 while `bpm` is 0, when `beatPhase` is 0 too. Blend with it rather than trust the phase blindly:

```
let pulse = mix(frame.beat, exp(-6.0 * frame.beatPhase), frame.beatConfidence);
```

The phase runs evenly between corrections and bends gently to stay on the beat; when the song's beat moves (a new section, a seek) it jumps to the new one. To count beats on it, keep the last phase with `"state"`: a beat passed when the phase fell.

```
// Slot 0: x last frame's phase, y the beats counted.
fn chromaUpdate(slot: u32, old: vec4f) -> vec4f {
    if (slot == 0u) { return vec4f(frame.beatPhase, old.y + select(0.0, 1.0, frame.beatPhase < old.x - 0.5), 0.0, 0.0); }
    return old;
}
```

##Manifest
contractrequired`1`
namerequired1–40 characters
descriptionoptionalup to 200 characters
fpsoptional`30`, `60` (default) or `120`: the most frames a second worth drawing
scaleoptional0.25–1, default 0.6: the drawn area's side as a share of the screen's pixels
usesoptionalany of `"clip"`, `"tilt"`, `"previous"`, `"text"`, `"lyrics"`, `"device"`, `"params32"`, `"touch"`, `"layout"`, `"state"`, `"smooth"`, `"texts"`, `"disc"`, `"logo"`, `"photo"`, `"mips"`, `"phase"`(and `"choice"`, which the stored manifest gets by itself for a choice param). The app decodes the animated artwork, reads motion, keeps the previous frame, renders the text, loads and lays out the lyrics, or fetches the disc, the logo and the photo only when listed, so list only what is read. `"device"` gives the device fields, `"params32"` 32 param slots instead of 16; the others from `"touch"` on have their sections above. Every use after `"text"` runs only on apps that know it (B10)
needsLyricsoptional`true`: the shader is about the lyrics, so shuffle and automatic picks pass it over for a song without timed lyrics (it can still be picked by hand). Ignored by apps before it
libsoptionallibrary names, each once, optionally `@version`(Libraries above). Stored pinned
textsoptionalup to 8 texts (Texts above); needs `"texts"` in `uses`, and `"texts"` needs it
paramsoptionalas above. `id`: a lowercase letter then letters and digits, ≤ 32, unique, not a WGSL keyword. `label`1–32 characters. Optional `group` 1–32 characters. `float`: `min` < `max`, `default` within, optional `step` > 0. `toggle`: `default` true/false. `color`: `default` `"#rrggbb"`. `choice`: `options`2–16 distinct labels of 1–24 characters without control characters or bidi overrides and isolates, `default` an index or one of them. Nothing else
Unknown fields are rejected.
##Rules

* At most 128 KB (UTF-8) of the shader's own source; libraries don't count.
* At most 16384 bytes (`MANIFEST_BYTES`) of manifest, both as written and as `validateManifest`returns it, measured as Postgres prints jsonb (`jsonbBytes`: `": "` and `", "` separators, numbers in plain decimal), which is what the database's check measures.
* The contract owns the entry points and resources: no `@vertex`, `@fragment`, `@compute`, `@group`, `@binding`, `@builtin`, `@location`, `@interpolate`, `@invariant`, `@workgroup_size`, `@id`, `@blend_src`; no `override`; no `enable`, `requires` or `diagnostic` directives (`@diagnostic(...)`on a function is fine); module-scope variables are `var<private>` only.
* Reserved at module scope: `frame`, `params`, and names starting `chroma` or `Chroma` followed by an uppercase letter, digit or `_`, or `CHROMA_` (`chromatic` is fine). Locals may shadow anything.
* WGSL's reserved words can't name anything, anywhere: `from`, `active`, `layout`, `filter`, `target`, `type`, `mod`, `self`, `new`, `match`, `set`, `get`, … (the full list is `WGSL_RESERVED` in `assemble.mjs`).
* Don't declare a WGSL built-in's name at module scope (`fn mix`, `const vec2f`): it would change the helpers too.
* `textureSample` and `textureSampleBias` are rejected: use `textureSampleLevel(..., 0.0)`, or a level of your own on a texture with mipmaps.
* Keep array indices and `textureLoad` coordinates in range. Out of range, a read gives 0 on the phone and may clamp to the edge in browsers; rely on neither.
* `dpdx`, `dpdy`, `fwidth` (and their variants) must sit in uniform control flow. Browsers enforce this; the server's naga does not, so the editor's own compile is the check that counts.
* WGSL is stricter than GLSL/MSL: `smoothstep(low, high, x)` needs `low < high` (write `1.0 - smoothstep(a, b, x)` for a falling edge); `max(v, 0.0)` needs `max(v, vec2f(0.0))`; loop variables are `var`.
* Cost: the app lowers a shader's frame rate until its GPU time stays under 40 % of the frame interval, draws it once at 0.7 of its `scale` when it averages over 40 ms of GPU a frame, and sets it aside when it faults the GPU or the GPU stops it for taking too long a frame. Loops are bounded by the compiler; an endless one hangs the GPU and gets the shader set aside. The editor's preview shows the GPU time a frame takes in this browser; a phone's GPU is often several times slower than a computer's. The app keeps the last GPU time, error and slowdown of each shader on its page.
* The previous frame is kept at 16-bit float, so slow fades reach 0. For values kept between frames use `"state"`, not pixels of the previous frame.

##When the GPU stops a shader
The app keeps, for each shader, the GPU time its frames took and why it last stopped, and shows them on the shader's page in the app in plain words (the editor's preview says the same of this browser's GPU):
Too slowit averaged over the app's budget, so the app drew it smaller, then set it asidethe cost map below; fewer loop steps, fewer texture reads, a lower `scale`
Timed outone frame ran so long the GPU stopped ita loop that runs far longer than meant, often on the first frame or for one input
Bad memory readthe GPU read outside what it was givenarray indices and `textureLoad` coordinates out of range
Out of memorythe phone was short of GPU memorya high `scale` on a large screen, or many apps open
Othera GPU error without a clearer causetry it again; report it if it repeats
With it come which pass stopped (the main pass or `chromaUpdate`), the last frames' GPU times, the scale and frame rate it ran at, the phone model and how warm it was. The phone can't say which line was at fault.
##Finding the slow part
The editor's **cost map** times the shader one region of the screen at a time and shades the preview by what each region costs, so an expensive effect in one place stands out. It needs a browser that can time the GPU (Chrome or Edge); the numbers are this computer's, and a phone is several times slower, but the shape holds.
##Example

```
// A ring that breathes with the bass, tinted by the cover.
fn chroma(uv: vec2f) -> vec4f {
    let p = chromaPoint(uv);
    let ring = abs(length(p) - frame.focusRadius * (0.8 + 0.3 * frame.bass));
    let glow = exp(-ring * 18.0 * params.sharpness);
    let colour = mix(frame.color2.rgb * 0.2, frame.color0.rgb, glow);
    return vec4f(colour + chromaPrevious(uv).rgb * 0.85 * frame.playing, 1.0);
}
```


```
{ "contract": 1, "name": "Breath", "fps": 60, "scale": 0.5, "uses": ["previous"],
  "params": [{ "id": "sharpness", "label": "Sharpness", "type": "float", "min": 0.5, "max": 3, "default": 1 }] }
```

##Part C: tab bar shaders
A tab bar shader draws in the redesign's own Liquid Glass tab bar: under its glass, on it, or over everything. It is contract 1 with `"kind": "bar"` in the manifest: the same prelude, helpers, bindings, libraries, params, state, naga options and MSL as Parts A and B, with the differences below. Plus only.
##C1. The functions

```
fn behind(uv: vec2f) -> vec4f   // under the glass: every glass piece bends and blurs it
fn glass(uv: vec2f) -> vec4f    // on the glass pieces, under the glyphs, the capsule's text and buttons
fn front(uv: vec2f) -> vec4f    // over everything, the glyphs and the page included
```

* Define one, two or all three; the manifest's `layers` lists exactly the ones defined. A bar shader doesn't define `chroma`: the contract generates it ("a tab bar shader writes behind, glass or front").
* Each returns **premultiplied** display (sRGB-encoded) values. Alpha is real coverage: `vec4f(0.0, 0.0, 0.0, 0.8)` darkens what is under it, `vec4f(glow, 0.0)` adds light, `vec4f(c * a, a)` lays colour `c` over it at `a`. Every channel is clamped to 0..1 and NaN becomes 0. Hosts composite with one, one-minus-source-alpha.
* All three run on the same frame with the same `frame`, `params` and state. `frame.barLayer` says which one is running (`CHROMA_BAR_LAYER_BEHIND` 0, `_GLASS` 1, `_FRONT` 2), for helpers the layers share.
* `chromaUpdate` (with `"state"`) runs once a frame, before the first layer; there `frame.barLayer`is the first listed layer's.

##C2. Coordinates

* The **canvas** is one rectangle for all three layers: the bar host's full width, from the bar's top (the highest piece of its Expanded and Contracted layouts, the capsule included when it shows) minus `overflow` points, down to the host's bottom (the screen's edge, under the home indicator). It changes only with the bar's layout, a track appearing or going, the size or the orientation, never during a contraction.
* `uv` is Part A's: 0..1 over the canvas, (0, 0) bottom left, y up. `frame.resolution` is a layer's pixels (the three are the same size).
* **Bar points**: the canvas's points, origin bottom left, y up. `chromaBarPoint(uv)` turns uv into them, `chromaBarUv(p)` back. `frame.barCanvas.xy` is the canvas in points, `.z` the overflow, `.w`pixels per point as drawn (the screen's scale times `scale`); `chromaBarPixel()` is one drawn pixel in points.
* `focus` is the capsule's centre in uv when the capsule shows, else the lit tab's, else the canvas's centre; `focusRadius` half the capsule's height in `chromaPoint` units (0.3 without a capsule). `chromaPoint` keeps its meaning (1 = half the canvas's shorter side, its height).

##C3. Elements
The bar's pieces are elements as in Part A's Layout: `elementRects[id]` (uv: x, y of the bottom left corner, width, height) and `elementStates[id]` (visible 0..1, pressed 0..1 eased, on 0..1, seconds since pressed), every frame from what is on screen, so they follow the contraction's springs, the press lens and the bubble. A bar shader always has them (`"layout"` is implied). Radii in points: `chromaBarRadius(id)`. A missing element has a zero rect, visible 0 and radius 0.
0CAPSULEthe mini player's glass; on 1 while the track plays
1COVERthe capsule's cover; on 0
2TITLEthe title; on 0
3ARTISTthe artist line (under the title or inline); on 0
4PROGRESSthe progress line; on the progress 0..1
5PLAYplay / pause; on 1 playing
6PREVIOUSprevious; on 0
7NEXTnext; on 0
8LIKElike; on 1 saved
9LYRICSlyrics; on 0
10QUEUEqueue; on 0
11DEVICESdevices; on 1 playing on another device
12SHUFFLEshuffle; on 1 on
13REPEATrepeat; on 0.5 the list, 1 the track
14INFOthe info button; on 0
15free
16–21ISLAND0 + iisland i in row order; on 1 while it holds the lit tab
22–27TAB0 + itab i shown, in row order across the islands; on 1 lit
28LITthe lit tab's box (a copy of its `TAB`); on 1
29BUBBLEthe selection bubble as it springs between tabs; visible while shown
30LENSthe press lens while a finger is on the tabs; visible its materialisation 0..1
31free
Only the capsule's parts the user set are there; a part the bar dropped for room is missing, and a glass piece that dematerialised has visible 0. `chromaBarTab(i)` and `chromaBarIsland(i)` give the ids, -1 past the ones shown; `frame.barInfo` counts them. Ids never change meaning: new elements take 15, 31, then a rect array in the bar block's reserved tail behind a new use. The player's `CHROMA_ELEMENT_*` names are not in a bar module.
Part A's element helpers work unchanged (`chromaElement`, `chromaElementState`, `chromaInside`, `chromaElementUv`, `chromaElementSdf` in `chromaPoint` units), and so do the touch fields that name elements.
##C4. Helpers
chromaBarPoint(uv)vec2fuv ↔ bar points
chromaBarUv(p)vec2fuv ↔ bar points
chromaBarPixel()f32one drawn pixel in points
chromaBarRect(id)vec4fthe element's rect in points: x, y of the bottom left, width, height
chromaBarRadius(id)f32its corner radius in points
chromaBarSdf(uv, id)f32signed distance in points to its rounded rect with its own radius, negative inside; 10000 when missing
chromaBarCoverage(uv, id)f320..1 inside it, anti-aliased over one drawn pixel
chromaBarTab(i: i32)i32the element id of tab i, island i; -1 past the ones shown
chromaBarIsland(i: i32)i32the element id of tab i, island i; -1 past the ones shown
CHROMA_BAR_*the ids above, `CHROMA_BAR_TABS` and `CHROMA_BAR_ISLANDS` (6 each), `CHROMA_BAR_LAYER_*`

```
// The pieces of glass as one shape: a glow under them that spills a little onto the page.
fn behind(uv: vec2f) -> vec4f {
    var d = chromaBarSdf(uv, CHROMA_BAR_CAPSULE);
    for (var i = 0; i < CHROMA_BAR_ISLANDS; i++) {
        let id = chromaBarIsland(i);
        if (id < 0) { break; }
        d = min(d, chromaBarSdf(uv, id));
    }
    let glow = select(exp(-d / 8.0), 1.0, d < 0.0) * (0.4 + 0.6 * frame.level);
    return vec4f(frame.color0.rgb * glow, 0.4 * glow);
}
```

##C5. Inputs: the bar block
In a bar module `ChromaFrame`'s bytes 304..1919, which hold the lyrics in a player's, hold the bar (a bar shader can't list `"lyrics"`). The frame stays 3584 bytes.
frame.304barLayer · i320 behind, 1 glass, 2 front: the function this draw runs
frame.308barContracted · f320 Expanded … 1 Contracted, as drawn (the capsule between its two layouts), clamped
frame.312barHandOff · f320 the capsule at rest … 1 the player fully open over it, following the open and close, scrubbed by a drag
frame.316barShown · f321 in place, 0 slid away under a page or the keyboard, on the slide's curve
frame.320barCanvas · vec4fthe canvas's width and height in points, the overflow in points, pixels per point as drawn
frame.336barRect · vec4fevery piece shown as one box, in points
frame.352barTab · vec4ffrom tab, to tab (row order, -1 none), seconds since the change (10000 never), changes so far
frame.368barPress · vec4fthe element last pressed (-1 none), seconds since, presses so far, 1 while held
frame.384barMorph · vec4fcontraction target 0 or 1, seconds since it changed (10000 never), changes so far, 0
frame.400barInfo · vec4ftabs shown, islands shown, the lit tab (row order, -1 none), 1 with a track
frame.416barTrack · vec4fseconds since play or pause (10000 never), play/pause flips so far, liked 0 or 1, 0
frame.432barRadii · array<vec4f, 8>element i's radius in points at [i / 4][i % 4]; read with `chromaBarRadius`
frame.560barReserved · array<vec4f, 85>zeros
Counters count from the shader's load and never reset (as `tapCount`), so `chromaUpdate` acts once per event by comparing one with what a state slot saw:

```
// Slot 0 keeps the tab changes seen: x the count, y when the last one came.
fn chromaUpdate(slot: u32, old: vec4f) -> vec4f {
    if (slot == 0u && frame.barTab.w > old.x) { return vec4f(frame.barTab.w, frame.time, 0.0, 0.0); }
    return old;
}
```

A tab change is counted when the bar picks a tab (a tap, a scrub's lift, Spotify switching it). At load `barTab` is (-1, the lit tab, 10000, 0): nothing has changed yet. A track change is Part A's `sinceTrackChange`.
A bar module declares the whole 3584-byte struct whatever its uses: the bar block in place of the lyrics fields, then the device, `paramSlotsMore`, touch/layout/smooth/texts and disc..phase fields as Part B has them (the texts and disc, logo and photo fields read 0). Only helpers and bindings follow `uses`.
##C6. Inputs from Parts A and B
levelas the player's, from the same tap
bassas the player's, from the same tap
midas the player's, from the same tap
trebleas the player's, from the same tap
beatas the player's, from the same tap
beatCountas the player's, from the same tap
bpmas the player's, from the same tap
energyas the player's, from the same tap
brightnessas the player's, from the same tap
keyas the player's, from the same tap
motionas the player's, from the same tap
positionas the player's
durationas the player's
progressas the player's
playingas the player's
sinceTrackChangeas the player's
trackSeedas the player's
color0..2from the capsule's cover
accentfrom the capsule's cover
chromaCoverfrom the capsule's cover
timeas the player's; `resolution` is one layer's
deltaTimeas the player's; `resolution` is one layer's
frameIndexas the player's; `resolution` is one layer's
resolutionas the player's; `resolution` is one layer's
paramsas the player's
"params32"as the player's
"tilt"as the player's. `"previous"` keeps frames **per layer**: `chromaPrevious` in `front` reads `front`'s last frame
"smooth"as the player's. `"previous"` keeps frames **per layer**: `chromaPrevious` in `front` reads `front`'s last frame
"state"as the player's. `"previous"` keeps frames **per layer**: `chromaPrevious` in `front` reads `front`'s last frame
"previous"as the player's. `"previous"` keeps frames **per layer**: `chromaPrevious` in `front` reads `front`'s last frame
"phase"as the player's. `"previous"` keeps frames **per layer**: `chromaPrevious` in `front` reads `front`'s last frame
"mips"as the player's. `"previous"` keeps frames **per layer**: `chromaPrevious` in `front` reads `front`'s last frame
"device"as the player's. `"previous"` keeps frames **per layer**: `chromaPrevious` in `front` reads `front`'s last frame
"touch"in canvas uv: every finger inside the canvas, over the page under the overflow too, only watched (C7)
"layout"always on; the manifest needn't list it (the stored one does)
libsas the player's
A bar manifest can't list `"clip"`, `"text"`, `"texts"`, `"lyrics"`, `"disc"`, `"logo"` or `"photo"` (refused with a sentence naming them): the bar has no room or reason for them, and the lyrics block holds the bar.
##C7. Touches
Part A's touch, with the canvas as the drawn area. The app only watches touches after the window delivered them, so **a shader never takes a touch**: taps reach the tabs, the capsule and the page under the overflow as if the shader weren't there. A finger's element (`touchElements`, `downElement`, `tapElement`) is the smallest element under it that a finger can press (the play button rather than the capsule; never `LIT`, `BUBBLE` or `LENS`).
##C8. Manifest
Part A's manifest, plus:
kindrequired`"bar"` (absent: a player shader)
layersrequired1 to 3 of `"behind"`, `"glass"`, `"front"`, each once, in any order; exactly the functions defined
overflowoptionalwhole points 0 to 120, default 24: how far above the bar's top the canvas reaches
idleoptional`0` (default), `10` or `30`: frames a second while paused or nothing plays, after a 1.6 s tail; 0 keeps the last frame
fpsoptional`30` or `60` (default 60); 120 is refused
scaleoptional0.25 to 1, default 0.5
`needsLyrics` and `texts` are refused. `layers`, `overflow`, `idle` and `"bar"` in uses are refused in a player manifest.
##C9. Limits and when a shader is set aside

* Source 128 KB and manifest 16 KB, as Part A.
* The GPU budget is the frame's time for all layers together. The engine lowers 60 to 30 fps when the mean passes 15 % of the frame interval, then draws at 0.7 of `scale` when it passes 6 ms, and sets the shader aside when it still averages over 8 ms, faults the GPU or is stopped for a long frame (the player's: 40 % and 40 ms). Set aside, the bar draws no shader and the Tab bar page says why under the pick.
* Heat: as the player's (slowed when fair, stopped when serious).

##C10. Behaviour
playingdraws at `fps`
paused, or no trackdraws on for 1.6 s (so `playing` eases down), then at `idle` (0: keeps its frame); a touch on the canvas wakes it for 3 s
Reduce Motiondraws until its first frame is ready, then keeps it; draws one frame on a track change
Low Power Modehidden, nothing drawn
the bar slid away (a page that hides it, the keyboard)stops drawing; the layers move with the pieces and fade on the slide's curve; `barShown` follows
the player opening from the capsuledraws on with `barHandOff` rising and the capsule's elements at visible 0; stops while the player is held open; resumes on the close's first frame
contractiondraws through it; the elements follow the springs; `barContracted` and `barMorph` say where it isinsert ⏎
Shrink when scrolling off`barContracted` stays 0
landscape (compact height)the bar's one-row layout; the canvas follows it
iPad, an unfolded Duo, Chroma's own tab bar offno shader
the app in the backgroundstopped
##C11. Versioning
Contract 1 still: `"contract": 1` with `"kind": "bar"`. The bar block grows only into `barReserved`; a field added later reads 0 on older apps, and a shader that needs it lists a new use (B10 keeps it from them). Element ids never change. Anything else is a new contract.
"""#
}
