# Shader types, starting with the tab bar shader

## Intent
Chroma has more kinds of shader than the player shader. The user will hand over one documentation per kind. In the app
they pick the kind with tabs, create a shader of that kind, and the app adapts to what that kind can do.
First new kind: the tab bar shader (`docs/contract/tab-bar-shaders.md`, Part C), which is the contract this follows.

## Goals
- "Player" and "Tab Bar" tabs; each lists its own shaders and examples, and "New Shader" creates that kind.
- A bar shader compiles by the rules of Part C, with errors at the right line, and runs in a preview of the real tab bar.
- Inspector, status, governor, recording, snapshots and agent access (MCP) follow the open shader's kind.
- A further kind later is a contained addition.

## Non-goals
- An exact copy of Apple's Liquid Glass. The Mac imitates its blur and edge bending.
- A bar preview on iPad (Part C: no bar shader there).
- Kinds whose documentation has not been given yet.

## Anti-goals
- Player shaders behaving differently than in 1.0.8.
- A preview that shows something a phone would not allow (a refused use, a fourth entry point) as fine.

## Approaches
1. **One engine that knows the kind (chosen).** A `ShaderKind` read from the manifest selects the compiler's prelude and
   entry points, the manifest rules, the preview scene, the inspector panels and the documentation. Sound, params, state,
   libraries, history, recording and MCP are shared. Cost: kind switches in several files.
2. **A separate renderer and screens per kind.** Nothing existing can break, but sound, params, recording and agents
   would be built twice, and again for each further kind.
3. **Kinds described as data (a plug-in format).** Flexible, but with one extra kind known it would be guesswork.

## Design

### Kind and library
- `"kind": "bar"` in the manifest makes a bar shader; no `kind` is a player shader; any other value is an error.
- The sidebar gets a segmented control "Player / Tab Bar". Switching it selects the shader last open in that tab.
- Shaders stay in the same folder; the manifest decides the tab. Import sorts itself the same way.

### Compiler (naga-bridge) and manifest
- The bar prelude puts the bar block at bytes 304..1919 of the 3584-byte frame instead of the lyrics fields, adds
  `CHROMA_BAR_*` and the helpers of C4, and leaves out the player's `CHROMA_ELEMENT_*` names.
- One fragment entry point per listed layer plus the state pass; premultiplied output, clamped, NaN to 0.
  Defining a layer not listed, or not defining a listed one, is an error; so is defining `chroma`.
- Manifest: `layers` (required), `overflow` 0..120 (24), `idle` 0/10/30, `fps` 30/60, `scale` default 0.5.
  Refused with a sentence: `clip`, `text`, `texts`, `lyrics`, `disc`, `logo`, `photo`, `needsLyrics`, fps 120.
  `layers`, `overflow`, `idle` are refused in a player manifest. Layout is always on.
- Both converters (naga, SPIRV-Cross) support it.

### Preview
An iPhone screen with a mock app page (covers and titles, scrollable) behind the bar. Everything is composited in Metal
so recording and snapshots show the whole screen, in this order:
page → `behind` → glass pieces (blur and edge bending of what is under them) → `glass` → glyphs and capsule text →
`front`.

Geometry at 393 pt width, measured from `docs/contract/tab-bar-reference.jpg` (@3x):
- side margins 21, bottom margin 21;
- capsule 351 × 48, 8 above the bar; cover a 39 circle, 4.5 from the left; title/artist from x 54 inside the capsule;
  devices, like, play centred about 96, 60 and 24 from its right end;
- island 0: 281 × 62 with two tabs (Home, Search), lit pill inset 4; island 1: a 62 circle (Library), 8 apart.
Other iPhone widths stretch island 0 and the capsule. The font is a serif like in the picture.

Interaction: clicking a tab moves the selection bubble with a spring; holding shows the press lens; the capsule's
buttons work; scrolling the page down contracts the bar. All elements, states, counters and touches of C3, C5 and C7
are fed from what is on screen.

**Estimated, because the picture shows only the expanded bar:** the contracted layout (lit tab as a circle on the left,
capsule inline between it and the library circle), the landscape one-row layout, the spring timings.

### Inspector
For a bar shader: capsule shown, which capsule buttons, Contracted, "Shrink on scroll", bar slid away, player opening
(slider for `barHandOff`), Reduce Motion, layer visibility (show/hide behind, glass, front). Parameters, sound, live
values and history are as now. Tilt stays; lyrics and iPad choices are hidden.

### Runtime
- Idle: after 1.6 s paused, draw at `idle` fps (0 keeps the last frame); a touch wakes it for 3 s. Reduce Motion: first
  frame kept, one frame per track change.
- Governor limits of C9 (15 % → 30 fps, 6 ms → 0.7 × scale, 8 ms → set aside), over all layers together.
- `previous` keeps one history per layer; state runs once before the first listed layer.

### Agents and documentation
- The Part C text ships as the built-in bar documentation. Settings → Documentation gets the same two tabs.
- `get_reference` takes a `kind`; `create_shader` takes a `kind`; `list_shaders` and `read_shader` show it. Server
  instructions say there are two kinds and to fetch the right reference first. Personal preferences apply to both.
- Checks, lint and examples follow the kind. The cost map and benchmark measure the layers together for a bar shader.

### Examples
"Bar Glow" (`behind`, from the documentation) and "Bar Layers" (all three, state and touch).

## Verification
- Compiler tests: each C8 and C1 rule, the frame size and bar block offsets, every WGSL example of Part C compiles.
- Player: the existing tests, and the bundled examples render as before.
- Bar: snapshots of both examples expanded and contracted compared with the reference picture; element rects read back
  from a debug shader; a recording with sound.

## Left to the builder
File split, the mock page's content, glass approximation parameters, spring constants, German strings.
